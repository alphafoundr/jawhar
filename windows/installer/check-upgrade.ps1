# Proves that the new installer upgrades the published 1.9.0.2 in place. windows.yml runs it between
# the build and the release, so an installer that fails here is never published.
#
# The app keeps its database in %APPDATA%\com.example\Jawhar\Jawhar (path_provider's
# CompanyName\ProductName folder, then the app's own subfolder). The folder above it is checked too.
param(
  [Parameter(Mandatory)] [string] $OldInstaller,
  [Parameter(Mandatory)] [string] $NewInstaller,
  [Parameter(Mandatory)] [string] $EvidenceDir
)
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force $EvidenceDir | Out-Null

$appDir = Join-Path $env:ProgramFiles 'Jawhar'
$oldExe = Join-Path $appDir 'quran_app.exe'
$newExe = Join-Path $appDir 'jawhar.exe'
$support = Join-Path $env:APPDATA 'com.example\Jawhar'
$appDb = Join-Path $support 'Jawhar\hifz_data.db'
$outerDb = Join-Path $support 'hifz_data.db'

function Assert([bool] $ok, [string] $what) {
  if (-not $ok) { throw "FAILED: $what" }
  Write-Output "PASS: $what"
}

function Install([string] $setup, [string] $log) {
  $p = Start-Process $setup -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', "/LOG=$EvidenceDir\$log" -Wait -PassThru
  Assert ($p.ExitCode -eq 0) "$(Split-Path $setup -Leaf) installs (exit code $($p.ExitCode), log $log)"
}

function Screenshot([string] $name) {
  Add-Type -AssemblyName System.Windows.Forms, System.Drawing
  $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
  $bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size)
  $bmp.Save((Join-Path $EvidenceDir $name))
  $g.Dispose(); $bmp.Dispose()
}

# Starts the app, requires it to stay up with a responding window, and closes it.
function Run-App([string] $exe, [int] $seconds, [string] $shot) {
  $name = Split-Path $exe -Leaf
  $p = Start-Process $exe -WorkingDirectory $appDir -PassThru
  Start-Sleep -Seconds $seconds
  $p.Refresh()
  Assert (-not $p.HasExited) "$name is still running after $seconds seconds"
  Assert ($p.MainWindowHandle -ne 0 -and $p.Responding) "$name has a responding window titled '$($p.MainWindowTitle)'"
  try { Screenshot $shot } catch { Write-Output "No screenshot: $_" }
  $null = $p.CloseMainWindow()
  if (-not $p.WaitForExit(15000)) { $p.Kill(); $p.WaitForExit() }
}

function Sql([string] $db, [string] $sql) {
  $code = 'import sqlite3,sys; c=sqlite3.connect(sys.argv[1]); r=c.execute(sys.argv[2]).fetchall(); c.commit(); print("|".join(str(v) for row in r for v in row))'
  $out = python -c $code $db $sql
  if ($LASTEXITCODE -ne 0) { throw "sqlite failed on $db" }
  return $out
}

function Hashes {
  Get-ChildItem $support -Recurse -File | Sort-Object FullName | ForEach-Object {
    "$((Get-FileHash $_.FullName -Algorithm SHA256).Hash) $($_.FullName.Substring($support.Length))"
  }
}

Write-Output '== 1. The published version, with data in it'
Install $OldInstaller 'install-old.log'
Assert (Test-Path $oldExe) 'the published version installed quran_app.exe'
Run-App $oldExe 45 'old-app.png'
Assert (Test-Path $appDb) "the published version created its database at $appDb"
$null = Sql $appDb "INSERT INTO profiles (id, name, createdAt, startDate, isActive) VALUES ('upgrade-check', 'Upgrade check', '2026-01-01T00:00:00.000', '2026-01-01T00:00:00.000', 1)"
$null = Sql $appDb "INSERT INTO page_progress (pageNumber, profileId, status, reviewCount) VALUES (582, 'upgrade-check', 2, 7)"
$null = Sql $outerDb "CREATE TABLE marker (v TEXT)"
$null = Sql $outerDb "INSERT INTO marker VALUES ('keep me')"
$oldSchema = [int](Sql $appDb 'PRAGMA user_version')
$m = [regex]::Match((Get-Content -Raw lib/services/hifz_database_service.dart), '_dbVersion = (\d+);')
Assert $m.Success 'the app source names its database version'
$newSchema = [int]$m.Groups[1].Value

Write-Output '== 2. The new installer over it'
$before = Hashes
$before | Write-Output
Install $NewInstaller 'install-new.log'
$after = Hashes
Assert (($before -join "`n") -ceq ($after -join "`n")) "every file under $support is byte-identical after the upgrade ($(@($before).Count) files)"
Assert (-not (Test-Path $oldExe)) 'quran_app.exe is gone'
Assert (Test-Path $newExe) 'jawhar.exe is installed'
$entries = @(Get-ItemProperty 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*' | Where-Object { $_.PSObject.Properties['DisplayName'] -and $_.DisplayName -eq 'Jawhar' })
Assert ($entries.Count -eq 1) 'Windows lists Jawhar once under installed apps'
$link = Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\Jawhar\Jawhar.lnk'
$target = (New-Object -ComObject WScript.Shell).CreateShortcut($link).TargetPath
Assert ($target -eq $newExe) "the Start menu shortcut opens $target"

Write-Output '== 3. The new version starts and keeps the data'
Run-App $newExe 60 'new-app.png'
Assert ((Sql $appDb "SELECT status, reviewCount FROM page_progress WHERE profileId = 'upgrade-check' AND pageNumber = 582") -eq '2|7') 'the memorisation progress is still in the database'
Assert ((Sql $appDb 'PRAGMA integrity_check') -eq 'ok') 'the database passes its integrity check'
Assert ([int](Sql $appDb 'PRAGMA user_version') -eq $newSchema -and $newSchema -ge $oldSchema) "the database went from schema version $oldSchema to $newSchema"
$outerLine = Hashes | Where-Object { $_.EndsWith(' \hifz_data.db') }
Assert ($before -ccontains $outerLine) "$outerDb is byte-identical after the new version ran"

Write-Output '== 4. Quran content through the proxy address inside the installed app'
$binary = [Text.Encoding]::GetEncoding(28591).GetString([IO.File]::ReadAllBytes((Join-Path $appDir 'data\app.so')))
$m = [regex]::Match($binary, 'https://[A-Za-z0-9.-]+/api/proxy\?url=')
Assert $m.Success "the installed app fetches content through $($m.Value)"
Assert (-not $binary.Contains('vercel.app')) 'the installed app no longer contains a vercel.app address'
$proxy = $m.Value
function Through-Proxy([string] $url) { $proxy + [uri]::EscapeDataString($url) }

$cfg = @{}
Get-Content .env | Where-Object { $_ -match '^([A-Z_]+)=(.*)$' } | ForEach-Object { $null = $_ -match '^([A-Z_]+)=(.*)$'; $cfg[$Matches[1]] = $Matches[2].Trim().Trim('"', "'") }
$authUrl = if ($cfg['QURAN_API_AUTH_URL']) { $cfg['QURAN_API_AUTH_URL'] } else { 'https://oauth2.quran.foundation/oauth2/token' }
$basic = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("$($cfg['QURAN_API_CLIENT_ID']):$($cfg['QURAN_API_CLIENT_SECRET'])"))
$token = (Invoke-RestMethod -Method Post -Uri (Through-Proxy $authUrl) -Headers @{ Authorization = "Basic $basic" } -ContentType 'application/x-www-form-urlencoded' -Body 'grant_type=client_credentials&scope=content').access_token
Assert ([bool] $token) 'a content token comes back through the proxy'
$headers = @{ 'x-auth-token' = $token; 'x-client-id' = $cfg['QURAN_API_CLIENT_ID'] }
$api = 'https://apis.quran.foundation/content/api/v4'
$chapters = (Invoke-RestMethod -Uri (Through-Proxy "$api/chapters") -Headers $headers).chapters
Assert (@($chapters).Count -eq 114) 'the chapter list comes back with 114 surahs'
# Page 582 has more than ten verses, the API's default page size.
$verses = (Invoke-RestMethod -Uri (Through-Proxy "$api/verses/by_page/582?translations=85&per_page=50") -Headers $headers).verses
Assert (@($verses).Count -gt 10 -and $verses[-1].translations[0].text) "page 582 comes back with a translation for all $(@($verses).Count) verses"

Write-Output 'Upgrade check passed.'

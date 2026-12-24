import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:hifz_core/hifz_core.dart' show Riwaya;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:quran/quran.dart' as quran;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:jawhar/services/mp3quran_service.dart';
import 'package:jawhar/services/offline/mp3_slice.dart';
import 'package:jawhar/services/offline/offline_voice.dart';
import 'package:jawhar/services/warsh_text_service.dart';
import 'package:jawhar/utils/app_logger.dart';

/// Where a verse starts and ends inside a clip, in milliseconds.
/// [ayah] is in the numbering of the recitation, so Warsh numbers for Warsh.
typedef AyahMark = ({int ayah, int start, int end});

/// Part of a recitation on the device: the verses of one surah on one page, or
/// a whole short surah.
class AudioClip {
  final int moshafId;
  final int surah;
  final String fileName;
  final int bytes;
  final List<AyahMark> marks;
  DateTime usedAt;

  AudioClip({
    required this.moshafId,
    required this.surah,
    required this.fileName,
    required this.bytes,
    required this.marks,
    required this.usedAt,
  });

  int get firstAyah => marks.first.ayah;
  int get lastAyah => marks.last.ayah;

  bool holds(int moshafId, int surah, int first, int last) =>
      this.moshafId == moshafId &&
      this.surah == surah &&
      firstAyah <= first &&
      last <= lastAyah;

  Map<String, Object> toJson() => {
    'moshaf': moshafId,
    'surah': surah,
    'file': fileName,
    'bytes': bytes,
    'used': usedAt.millisecondsSinceEpoch,
    'marks': [
      for (final m in marks) [m.ayah, m.start, m.end],
    ],
  };

  factory AudioClip.fromJson(Map<String, dynamic> json) => AudioClip(
    moshafId: json['moshaf'] as int,
    surah: json['surah'] as int,
    fileName: json['file'] as String,
    bytes: json['bytes'] as int,
    usedAt: DateTime.fromMillisecondsSinceEpoch(json['used'] as int),
    marks: [
      for (final m in json['marks'] as List)
        (ayah: m[0] as int, start: m[1] as int, end: m[2] as int),
    ],
  );
}

enum OfflineAudioResult {
  /// Every page asked for is on the device.
  complete,

  /// There is no Wi-Fi, and the user has not allowed mobile data.
  waitingForWifi,

  /// Today's pages alone would pass the size limit.
  limitReached,

  /// Some pages failed. The next run tries them again.
  incomplete,

  /// A newer request replaced this one.
  replaced,
}

/// Keeps the audio of today's pages on the device.
///
/// The recitations are one file for each surah, up to 240 MB for Al-Baqarah.
/// Their bitrate is constant, so the bytes of a page are known from the verse
/// timings, and only those bytes are downloaded.
///
/// Nothing here throws to the caller: a failed download leaves the page to be
/// streamed, as before.
class OfflineAudioService extends ChangeNotifier {
  /// A day of 28 pages takes about 70 MB at 128 kbit/s. The limit leaves room
  /// for a few days, so yesterday's pages stay for review.
  static const int limitBytes = 200 * 1024 * 1024;

  /// A surah whose bitrate varies cannot be cut, so it is kept whole when it
  /// is no bigger than this.
  static const int _wholeSurahBytes = 20 * 1024 * 1024;

  static const _indexName = 'index.json';
  static const _mobileDataKey = 'offline_audio_mobile_data';

  final http.Client _client;
  final Mp3QuranService _timings;
  final Future<Directory> Function() _directory;
  final Future<List<ConnectivityResult>> Function() _connectivity;
  final int _limit;
  final DateTime Function() _now;

  OfflineAudioService({
    http.Client? client,
    Mp3QuranService? timings,
    Future<Directory> Function()? directory,
    Future<List<ConnectivityResult>> Function()? connectivity,
    @visibleForTesting int limit = limitBytes,
    @visibleForTesting DateTime Function()? now,
  }) : _client = client ?? http.Client(),
       _timings = timings ?? Mp3QuranService(),
       _directory = directory ?? _defaultDirectory,
       _connectivity = connectivity ?? Connectivity().checkConnectivity,
       _limit = limit,
       _now = now ?? DateTime.now;

  static Future<Directory> _defaultDirectory() async {
    // iOS backs up everything outside the cache folder, and Apple asks apps
    // not to put files there that can be downloaded again.
    final base = Platform.isIOS
        ? await getApplicationCacheDirectory()
        : await getApplicationSupportDirectory();
    return Directory(p.join(base.path, 'offline_audio'));
  }

  final List<AudioClip> _clips = [];
  final Map<Riwaya, int> _voices = {};
  Directory? _dir;
  Future<void>? _loading;
  int _run = 0;

  int get usedBytes => _clips.fold(0, (sum, c) => sum + c.bytes);

  // ── Reading ──

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    if (kIsWeb) return;
    try {
      final dir = await _directory();
      await dir.create(recursive: true);
      _dir = dir;
      final index = File(p.join(dir.path, _indexName));
      if (await index.exists()) {
        final json =
            jsonDecode(await index.readAsString()) as Map<String, dynamic>;
        for (final item in json['clips'] as List) {
          final clip = AudioClip.fromJson(item as Map<String, dynamic>);
          if (await _file(clip).exists()) _clips.add(clip);
        }
        (json['voices'] as Map<String, dynamic>).forEach(
          (name, id) => _voices[Riwaya.values.byName(name)] = id as int,
        );
      }
    } catch (e) {
      // A damaged index only means downloading again.
      _clips.clear();
      AppLogger.warn('OfflineAudio', 'Could not read the index: $e');
    }
    await _removeStrayFiles();
  }

  File _file(AudioClip clip) => File(p.join(_dir!.path, clip.fileName));

  Uri uriOf(AudioClip clip) => _file(clip).uri;

  /// The clip that holds verses [first] to [last] of a surah, or null.
  AudioClip? find(int moshafId, int surah, int first, [int? last]) {
    for (final clip in _clips) {
      if (clip.holds(moshafId, surah, first, last ?? first)) {
        return clip;
      }
    }
    return null;
  }

  /// The recitation last downloaded for a riwaya.
  int? voiceFor(Riwaya riwaya) => _voices[riwaya];

  // ── Settings ──

  Future<bool> get mobileDataAllowed async =>
      (await SharedPreferences.getInstance()).getBool(_mobileDataKey) ?? false;

  Future<void> allowMobileData(bool allowed) async {
    await (await SharedPreferences.getInstance()).setBool(
      _mobileDataKey,
      allowed,
    );
    notifyListeners();
  }

  /// Delete every downloaded recitation.
  Future<void> clear() async {
    await load();
    ++_run;
    for (final clip in [..._clips]) {
      await _delete(clip);
    }
    await _save();
    notifyListeners();
  }

  // ── Downloading ──

  /// Download the pages that are missing, first page first. A new call
  /// replaces a running one.
  Future<OfflineAudioResult> prepare({
    required OfflineVoice voice,
    required List<int> pages,
  }) async {
    if (kIsWeb) return OfflineAudioResult.incomplete;
    await load();
    if (_dir == null) return OfflineAudioResult.incomplete;
    final run = ++_run;
    if (voice.riwaya == Riwaya.warsh) await WarshTextService().preload();

    final parts = <_Part>[
      for (final page in pages) ..._partsOf(page, voice.riwaya),
    ];
    final today = <AudioClip>{};
    final missing = <_Part>[];
    for (final part in parts) {
      final clip = find(voice.moshafId, part.surah, part.first, part.last);
      if (clip == null) {
        missing.add(part);
      } else {
        clip.usedAt = _now();
        today.add(clip);
      }
    }
    _voices[voice.riwaya] = voice.moshafId;

    var result = OfflineAudioResult.complete;
    final surahs = <int, _Surah?>{};
    for (final part in missing) {
      if (run != _run) return OfflineAudioResult.replaced;
      if (!await mayDownload) {
        result = OfflineAudioResult.waitingForWifi;
        break;
      }
      // A whole surah downloaded for an earlier part may hold this one.
      if (find(voice.moshafId, part.surah, part.first, part.last) != null) {
        continue;
      }
      try {
        final surah = surahs.containsKey(part.surah)
            ? surahs[part.surah]
            : surahs[part.surah] = await _inspect(voice, part.surah);
        final plan = surah == null ? null : _plan(surah, part);
        if (plan == null) {
          result = OfflineAudioResult.incomplete;
          continue;
        }
        if (!await _makeRoom(plan.bytes, today)) {
          result = OfflineAudioResult.limitReached;
          break;
        }
        final clip = await _download(
          voice,
          part.surah,
          plan,
          () => run == _run,
        );
        if (clip == null) {
          result = OfflineAudioResult.incomplete;
          continue;
        }
        _clips.add(clip);
        today.add(clip);
        await _save();
        notifyListeners();
      } catch (e) {
        result = OfflineAudioResult.incomplete;
        AppLogger.warn('OfflineAudio', 'Surah ${part.surah} failed: $e');
      }
    }
    if (run != _run) return OfflineAudioResult.replaced;
    await _save();
    return result;
  }

  /// Fires when the device joins or leaves a network.
  Stream<void> get networkChanges => Connectivity().onConnectivityChanged;

  Future<bool> get isOffline async {
    try {
      final networks = await _connectivity();
      return networks.every((n) => n == ConnectivityResult.none);
    } catch (_) {
      return false; // Unknown. Streaming finds out.
    }
  }

  /// Whether the network and the user's setting allow a download now.
  Future<bool> get mayDownload async {
    final networks = await _connectivity();
    if (networks.contains(ConnectivityResult.wifi) ||
        networks.contains(ConnectivityResult.ethernet)) {
      return true;
    }
    return networks.contains(ConnectivityResult.mobile) &&
        await mobileDataAllowed;
  }

  static List<_Part> _partsOf(int page, Riwaya riwaya) {
    if (riwaya == Riwaya.hafs) {
      return [
        for (final s in quran.getPageData(page))
          _Part(s['surah'] as int, s['start'] as int, s['end'] as int),
      ];
    }
    final parts = <int, _Part>{};
    for (final v in WarshTextService().page(page)) {
      // The unnumbered basmala belongs to the first verse.
      final ayah = v.ayah == 0 ? 1 : v.ayah;
      final known = parts[v.surah];
      parts[v.surah] = _Part(v.surah, known?.first ?? ayah, ayah);
    }
    return parts.values.toList();
  }

  /// Read the timings and the layout of a surah's file, without its audio.
  Future<_Surah?> _inspect(OfflineVoice voice, int surah) async {
    final marks = <AyahMark>[];
    for (final t in await _timings.getAyatTiming(voice.moshafId, surah)) {
      final ayah = t['ayah'], start = t['start_time'], end = t['end_time'];
      if (ayah is! num || start is! num || end is! num || end <= start) {
        continue;
      }
      marks.add((ayah: ayah.toInt(), start: start.toInt(), end: end.toInt()));
    }
    if (marks.isEmpty) return null;
    marks.sort((a, b) => a.start.compareTo(b.start));

    final url = voice.surahUrl(surah);
    var head = await _range(url, 0, 16 * 1024);
    if (head == null) return null;
    // The tag before the audio holds a picture in many files.
    final tag = id3Length(head.bytes);
    final Uint8List audio;
    if (tag + 8 * 1024 <= head.bytes.length) {
      audio = Uint8List.sublistView(head.bytes, tag);
    } else {
      head = await _range(url, tag, tag + 8 * 1024);
      if (head == null) return null;
      audio = head.bytes;
    }
    final layout = Mp3Layout.read(audio, tag, head.fileBytes);
    // Timings made for another edition of the recording would cut verses in
    // the wrong place, so their end must agree with the length of the file.
    final fits =
        layout != null &&
        marks.last.end <= layout.durationMs + 2000 &&
        marks.last.end >= layout.durationMs - 30000;
    return _Surah(marks, fits ? layout : null, head.fileBytes);
  }

  static _Plan? _plan(_Surah surah, _Part part) {
    final layout = surah.layout;
    if (layout == null) {
      if (surah.fileBytes > _wholeSurahBytes) return null;
      final marks = surah.marks;
      if (marks.first.ayah > part.first || marks.last.ayah < part.last) {
        return null;
      }
      return _Plan(0, surah.fileBytes, marks, null);
    }
    final marks = [
      for (final m in surah.marks)
        if ((m.ayah >= part.first && m.ayah <= part.last) ||
            // The basmala that the source lists as verse 0.
            (m.ayah == 0 && part.first == 1))
          m,
    ];
    final numbered = marks.where((m) => m.ayah > 0);
    if (numbered.length != part.last - part.first + 1) return null;
    // A short lead-in, because the first frame needs the one before it.
    // Al-Fatihah starts at the start of the file: in Warsh its basmala has no
    // timing of its own.
    final from = layout.byteAt(
      part.surah == 1 && part.first == 1
          ? 0
          : (marks.first.start - 200).clamp(0, 1 << 31),
    );
    final to = layout.byteAt(marks.last.end);
    return to > from ? _Plan(from, to, marks, layout) : null;
  }

  Future<AudioClip?> _download(
    OfflineVoice voice,
    int surah,
    _Plan plan,
    bool Function() isCurrent,
  ) async {
    final part = await _range(voice.surahUrl(surah), plan.from, plan.to);
    if (part == null || !isCurrent()) return null;
    var bytes = part.bytes;
    if (bytes.length != plan.bytes) return null; // The connection broke.

    var startMs = 0.0;
    final layout = plan.layout;
    if (layout != null) {
      final skip = firstFrame(bytes);
      if (skip == null) return null;
      bytes = Uint8List.sublistView(bytes, skip);
      startMs = layout.msAt(plan.from + skip);
    }
    final marks = [
      for (final m in plan.marks)
        (
          ayah: m.ayah,
          start: (m.start - startMs).round().clamp(0, 1 << 31),
          end: (m.end - startMs).round(),
        ),
    ];
    final name =
        '${voice.moshafId}_${surah}_${marks.first.ayah}_${marks.last.ayah}.mp3';
    // Written under another name first: a half-written file is never played.
    final temporary = File(p.join(_dir!.path, '$name.part'));
    await temporary.writeAsBytes(bytes, flush: true);
    await temporary.rename(p.join(_dir!.path, name));
    return AudioClip(
      moshafId: voice.moshafId,
      surah: surah,
      fileName: name,
      bytes: bytes.length,
      marks: marks,
      usedAt: _now(),
    );
  }

  /// Bytes [from] up to [to] of a file. Null when the server does not answer
  /// with exactly a part, so that a whole surah is never read by accident.
  Future<({Uint8List bytes, int fileBytes})?> _range(
    String url,
    int from,
    int to,
  ) async {
    final request = http.Request('GET', Uri.parse(url))
      ..headers['Range'] = 'bytes=$from-${to - 1}';
    final response = await _client
        .send(request)
        .timeout(const Duration(seconds: 20));
    final total = RegExp(
      r'/(\d+)$',
    ).firstMatch(response.headers['content-range'] ?? '')?[1];
    if (response.statusCode != 206 || total == null) {
      await response.stream.listen((_) {}).cancel();
      return null;
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.stream.timeout(
      const Duration(seconds: 30),
    )) {
      bytes.add(chunk);
    }
    return (bytes: bytes.takeBytes(), fileBytes: int.parse(total));
  }

  // ── Clean-up ──

  /// Delete the clips used longest ago until [needed] bytes fit. The clips of
  /// today's pages stay.
  Future<bool> _makeRoom(int needed, Set<AudioClip> keep) async {
    final old = _clips.where((c) => !keep.contains(c)).toList()
      ..sort((a, b) => a.usedAt.compareTo(b.usedAt));
    while (usedBytes + needed > _limit) {
      if (old.isEmpty) return false;
      await _delete(old.removeAt(0));
    }
    return true;
  }

  Future<void> _delete(AudioClip clip) async {
    _clips.remove(clip);
    try {
      final file = _file(clip);
      if (await file.exists()) await file.delete();
    } on FileSystemException catch (e) {
      // Windows refuses while the file plays. The next start removes it.
      AppLogger.info('OfflineAudio', 'Could not delete ${clip.fileName}: $e');
    }
  }

  Future<void> _removeStrayFiles() async {
    final dir = _dir;
    if (dir == null) return;
    final known = {_indexName, for (final c in _clips) c.fileName};
    try {
      await for (final entry in dir.list()) {
        if (entry is File && !known.contains(p.basename(entry.path))) {
          await entry.delete();
        }
      }
    } on FileSystemException catch (e) {
      AppLogger.info('OfflineAudio', 'Clean-up skipped a file: $e');
    }
  }

  Future<void> _save() async {
    final dir = _dir;
    if (dir == null) return;
    try {
      final temporary = File(p.join(dir.path, '$_indexName.part'));
      await temporary.writeAsString(
        jsonEncode({
          'voices': {for (final v in _voices.entries) v.key.name: v.value},
          'clips': [for (final c in _clips) c.toJson()],
        }),
        flush: true,
      );
      await temporary.rename(p.join(dir.path, _indexName));
    } on FileSystemException catch (e) {
      AppLogger.warn('OfflineAudio', 'Could not save the index: $e');
    }
  }
}

class _Part {
  final int surah;
  final int first;
  final int last;
  const _Part(this.surah, this.first, this.last);
}

class _Surah {
  final List<AyahMark> marks;
  final Mp3Layout? layout;
  final int fileBytes;
  const _Surah(this.marks, this.layout, this.fileBytes);
}

class _Plan {
  final int from;
  final int to;
  final List<AyahMark> marks;
  final Mp3Layout? layout;
  const _Plan(this.from, this.to, this.marks, this.layout);
  int get bytes => to - from;
}

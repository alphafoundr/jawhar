# Test Sign in with Apple on an iPhone or iPad

This takes about five minutes. You need no technical knowledge.

App Review could not sign in with Apple in version 1.9.0 (build 28). Apple's own window said
"Sign Up Not Completed". We need one try on a real device to know whether it still happens.

## Before you start

- Use a real iPhone or iPad that is signed in to an Apple Account (Settings, your name at the top).
- Install the app called TestFlight from the App Store.
- Open the invitation email on that device and tap "View in TestFlight".
- In TestFlight, check that the Jawhar build number is **29 or higher**. An older build does not count.

## Part 1: sign in

1. In TestFlight, tap **Install**, then **Open**.
2. If you see the welcome pages, go through them until you see "Sign in with Apple" at the bottom.
   If the app opens directly, tap your profile, then **Account**.
3. Look at the clock and write down the time.
4. Tap **Sign in with Apple**.
5. In Apple's window, tap **Continue**. Keep "Share My Email" or choose "Hide My Email". Both are fine.
6. Confirm with Face ID, Touch ID or your passcode. Do not tap Cancel or the cross.

## What you should see

| You see | It means | What to do |
|---|---|---|
| Apple's window closes and Jawhar opens, or the Account page shows your name | It works | Do part 2 |
| "Sign Up Not Completed" in Apple's window | The fault is still there | Take a screenshot, then do part 3 |
| Jawhar says "Apple did not finish the sign-in" | The fault is still there, or Cancel was tapped | Take a screenshot, then do part 3 |
| Jawhar says "Could not connect" or "Sign-in failed" | Apple worked and the next step failed | Take a screenshot and stop |

## Part 2: only when it worked

1. Close Jawhar completely and open it again.
2. Tap your profile, then **Account**. You should still be signed in.

## Part 3: only when it failed

1. Turn Wi-Fi off, so the device uses mobile data, and try part 1 once more. An iPad without mobile
   data can use another Wi-Fi network.
2. Go back to Jawhar and continue without an account. Today should open with a page to memorise.

## What to send back

Send this privately to the person who asked you for the test. Do not post it on GitHub.

- The device model, and the iOS version (Settings, General, About).
- The build number from TestFlight.
- The time of each try, and what you saw.
- The screenshots.

## If it failed: the record that names the cause

Do this only when you are asked. It takes about fifteen more minutes and it is the evidence that
separates a fault at Apple from a fault in Jawhar.

1. On the device, open `https://developer.apple.com/bug-reporting/profiles-and-logs/` and install the
   logging profile for Accounts/AuthKit. Restart the device if it asks.
2. Repeat part 1 until the alert appears.
3. Straight away, press both volume buttons and the side (or top) button together for about one
   second, then release. The device records a report for about ten minutes.
4. Find it in Settings, Privacy & Security, Analytics & Improvements, Analytics Data. The name starts
   with `sysdiagnose_`. Share it privately. It contains personal information about the device.
5. Remove the logging profile in Settings, General, VPN & Device Management.

For the developer: search the report for `akd` at the time of the try. `-24000` with
`Invalid client` means Apple's server does not accept the App ID `com.alphafoundr.jawhar`. No change
in the app fixes that. Send the report to Apple through Feedback Assistant and Developer Support.

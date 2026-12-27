# Wipedown

[![Swift](https://img.shields.io/badge/Swift-F05138?logo=swift&logoColor=white)](https://www.swift.org)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white)](https://www.apple.com/macos/)

Locks the Mac keyboard and turns the screen black so both can be wiped clean.

## Install

Requires the Xcode command line tools.

```sh
./build.sh install
```

This builds the app, runs its self-test and copies it to `/Applications`,
replacing any earlier copy.

The first time a lock button is clicked, macOS asks for a permission. Turn on
Wipedown in System Settings > Privacy & Security > Accessibility, then click the
button again.

## Use

- Try for 10 seconds: a short lock for checking which keys are blocked.
- Lock for 5 minutes: the lock for cleaning.

The keyboard unlocks when any of these happens:

- The on-screen button is pressed and held for 2 seconds.
- The countdown ends.
- The display sleeps, the session locks or a display is connected or removed.
- The app quits or crashes. The block belongs to the process, so nothing stays
  behind on the system.

## Limits

- The Touch ID / power button still works: a press locks the screen, and a long
  hold forces the Mac to shut down.
- Blocking of the brightness, media and Globe keys has not been checked on
  hardware.
- Trackpad clicks stay active because the unlock button needs them.
- The app does not lock while another app has secure input on, such as a focused
  password field, because macOS then hides key presses from it.

## Code

| Location | Role |
| --- | --- |
| `main.swift` | Keyboard block, black cover, start window and self-test |
| `build.sh` | Build, signing, self-test and install |

`build.sh` signs with the first Apple Development certificate it finds, or the
one named in `SIGN_IDENTITY`. Without a certificate it signs ad hoc, and macOS
asks for the permission again after each build.

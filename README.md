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

Blocking keys needs a permission, and macOS requires the user to add it. When it
is missing, Wipedown opens the right settings page and shows these steps beside
it (macOS 27.3 and later):

1. Click + and pick Wipedown under Recently Requested, or from Applications.
2. Click Override System Protections, not Choose Apps.
3. Click OK on each of the five warnings, then Allow.
4. Confirm with Touch ID or the password.

The permission is System & App Protection Override in macOS 27.3, Device Control
and Data Access in 27.0 to 27.2 and Accessibility in earlier versions.

> [!IMPORTANT]
> This permission is much broader than what Wipedown does with it. It would let
> an app read your data, record what you type and control other apps.

- Why it is needed: stopping a key press before macOS acts on it requires an
  active event tap, and macOS has no narrower permission for that. Input
  Monitoring only allows watching keys.
- What Wipedown does with it: discards key events while the lock is on. It does
  not record them, write files or use the network. The code that handles events
  is `shouldBlock` and `KeyboardBlocker` in `main.swift`.
- How to remove it between cleanings: select Wipedown in the list and click the
  minus button.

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
| `icon.swift` | Draws the icon set that `AppIcon.icns` is made from |
| `build.sh` | Build, signing, self-test and install |

To change the icon, edit `icon.swift` and run:

```sh
swift icon.swift build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o AppIcon.icns
```

`build.sh` signs with the first Apple Development certificate it finds, or the
one named in `SIGN_IDENTITY`. Without a certificate it signs ad hoc, and macOS
asks for the permission again after each build.

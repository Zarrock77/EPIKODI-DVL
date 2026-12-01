# Mobile app: run and test

Part of the [mobile app documentation](README.md).

From `apps/mobile`:

```
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
flutter run            # needs an Android device or emulator on the same network as the daemon
```

Pairing needs a daemon and a desktop app that implement ADR 0004 (`POST /pairing` gives the code).

## Three ways to try the app

| Setup | Daemon started with | What to type in the app | Checked |
|---|---|---|---|
| **Real Android phone** on the same Wi-Fi as the PC (any brand; USB or wireless debugging on) | `MEDIAD_HOST=0.0.0.0` (the default `127.0.0.1` is not reachable from a phone) | nothing: the daemon appears in the list; or `<PC LAN ip>:8000` by hand | discovery and pairing on a Samsung Galaxy S8 |
| **Android Studio emulator** (no phone needed) | nothing special, the default `127.0.0.1` | `10.0.2.2:8000` by hand | yes, 2026-10-25: pairing, `device paired: ... from 127.0.0.1` in the daemon log |
| **Network that blocks multicast** (box with client isolation, school Wi-Fi) | `MEDIAD_HOST=0.0.0.0` | `<PC LAN ip>:8000` by hand | by the same code path, not tried on such a network |

`10.0.2.2` is how the Android emulator reaches the loopback of the PC it runs on, so the daemon
needs no network exposure for that test. Steps for the emulator, from the repository root:

```
# 1. the daemon, with a token you choose (from daemon/)
MEDIAD_LOCAL_TOKEN=my-token uv run python -m mediad
# 2. a pairing code (valid 120 s, single use)
curl -X POST -H "Authorization: Bearer my-token" http://127.0.0.1:8000/pairing
# 3. the emulator, with the GPU option that boots on Windows
emulator -avd <name> -gpu swiftshader_indirect
# 4. the app (from apps/mobile/): flutter run, then "Enter the address by hand",
#    type 10.0.2.2:8000, then the code from step 2
```

## Checking the QR code scan on a phone

The tests use a fake scanner; the camera needs a real phone. Steps:

1. Start the desktop app with a daemon reachable from the phone (`MEDIAD_HOST=0.0.0.0`): the
   "Pair a phone" window shows a QR code only then.
2. `flutter run` on the phone (same Wi-Fi), tap "Scan the QR code", refuse the camera: the message
   about the refused camera appears and "Type the code instead" goes back. Allow it in the phone
   settings and tap again.
3. Aim at the QR code: the pairing page opens with the PC's LAN address and the code filled in.
   Tap Pair: the sources appear and the desktop app lists the phone.
4. Aim at any other QR code (a web link): "not a DVL pairing QR code" is shown and announced by
   TalkBack.
5. Put the phone in airplane mode with Wi-Fi back on: scanning still works (bundled model).
6. Note the phone model and Android version in the pull request.

## Checking the reconnection at launch on a phone

1. Pair the phone, then close the app (swipe it away) and open it again: "Connecting to <name>…",
   then the sources, with no code.
2. Stop the desktop app, open the phone app: within 6 seconds the list shows "<name> not found" and
   "Reconnect to <name>". Start the desktop app again and tap it: the sources appear.
3. Revoke the phone on the TV, open the phone app: the pairing form says "no longer paired".
4. Pair again, tap "Forget this media center", reopen the app: it goes straight to the list.
5. After #357: change the PC's IP (another Wi-Fi or a DHCP lease) and check that step 1 still works.

With the desktop app instead of `curl`, the code is shown by its "Pair a phone" dialog; the desktop
app starts its own daemon, so the daemon of step 1 is not needed.

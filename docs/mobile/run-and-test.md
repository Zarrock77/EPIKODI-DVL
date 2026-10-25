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
| **Real Android phone** on the same Wi-Fi as the PC (any brand; USB or wireless debugging on) | `MEDIAD_HOST=<PC LAN ip>` (the default `127.0.0.1` is not reachable from a phone) | nothing: the daemon appears in the list; or `<PC LAN ip>:8000` by hand | discovery and pairing on a Samsung Galaxy S8 |
| **Android Studio emulator** (no phone needed) | nothing special, the default `127.0.0.1` | `10.0.2.2:8000` by hand | yes, 2026-10-25: pairing, `device paired: ... from 127.0.0.1` in the daemon log |
| **Network that blocks multicast** (box with client isolation, school Wi-Fi) | `MEDIAD_HOST=<PC LAN ip>` | `<PC LAN ip>:8000` by hand | by the same code path, not tried on such a network |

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

With the desktop app instead of `curl`, the code is shown by its "Pair a phone" dialog; the desktop
app starts its own daemon, so the daemon of step 1 is not needed.

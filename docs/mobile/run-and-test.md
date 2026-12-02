# Mobile app: run and test

Part of the [mobile app documentation](README.md). Commands run from `apps/mobile/` unless said
otherwise. Checked on Windows 11 with Flutter 3.47 and the Android SDK of Android Studio.

## Prerequisites

- Flutter (the version pinned as `FLUTTER_VERSION` in `.github/workflows/ci.yml`) and the Android
  SDK, for example through Android Studio; `flutter doctor` must show the Android toolchain.
- A daemon to talk to: either the desktop app, which starts its own daemon and shows the pairing
  code ("Pair a phone"), or the daemon alone (`daemon/`, see the [daemon docs](../daemon/README.md)).

```
flutter pub get
```

## Run on an emulator

No phone needed. The emulator sits behind a virtual network: **mDNS discovery does not work
there**, so the daemon is reached by its address typed by hand.

1. Create the virtual device once: in Android Studio, Device Manager, "Create virtual device",
   a phone (for example Pixel 8) with a recent system image (API 34 or later). From a terminal,
   `flutter emulators` lists the devices already created.
2. Start the daemon on the PC. The default `MEDIAD_HOST=127.0.0.1` is enough: `10.0.2.2` is how the
   Android emulator reaches the loopback of the PC it runs on, so the daemon needs no network
   exposure. From `daemon/`:

   ```
   MEDIAD_LOCAL_TOKEN=my-token uv run python -m mediad
   ```

3. Get a pairing code (valid 120 s, single use), from the desktop app's "Pair a phone" dialog or:

   ```
   curl -X POST -H "Authorization: Bearer my-token" http://127.0.0.1:8000/pairing
   ```

4. Start the emulator and the app:

   ```
   flutter emulators --launch <id>     # or: emulator -avd <name> -gpu swiftshader_indirect
   flutter run
   ```

   On Windows, `-gpu swiftshader_indirect` is the GPU option that boots when the default one does
   not.

5. In the app: the list stays on "Searching…" (expected, no mDNS). Tap **Enter the address by
   hand**, type `10.0.2.2:8000`, **Connect**, then the code of step 3 and **Pair**. The remote opens;
   Settings (the gear) lists the sources of the daemon. The daemon log shows
   `device paired: ... from 127.0.0.1`.

A daemon advertised on the emulator's list at `127.0.0.1:8000` is not usable: from the emulator
that address is the emulator itself (see [known limits](known-limits.md)).

## Run on a real phone

1. On the phone: enable the developer options and **USB debugging** (or wireless debugging), then
   plug it in; `flutter devices` must list it.
2. The phone and the PC must be on the **same Wi-Fi**. Start the daemon listening on the network:
   `MEDIAD_HOST=0.0.0.0` (the default `127.0.0.1` is not reachable from a phone). The desktop app
   started this way also works.
3. `flutter run` (add `--release` for a build without the debug overhead).
4. In the app, the media center appears in the list (mDNS): tap it, type the code, **Pair**. On a
   network that blocks multicast (box with client isolation, school Wi-Fi), type the PC's address
   by hand instead: `<PC LAN ip>:8000` (`ipconfig` on Windows).

| Setup | Daemon started with | What to type in the app | Checked |
|---|---|---|---|
| Real Android phone, same Wi-Fi | `MEDIAD_HOST=0.0.0.0` | nothing (discovery), or `<PC LAN ip>:8000` | discovery and pairing on a Samsung Galaxy S8 (before this structure) |
| Android Studio emulator | the default `127.0.0.1` | `10.0.2.2:8000` | pairing, 2026-10-25 (before this structure) |
| Network that blocks multicast | `MEDIAD_HOST=0.0.0.0` | `<PC LAN ip>:8000` | same code path, not tried on such a network |

The developer tools (the [latency benchmark](latency-benchmark.md)) are hidden: run with
`--dart-define=DVL_DEV_TOOLS=true` to show them in Settings.

## Tests

```
flutter analyze
flutter test
flutter build apk --debug
```

`flutter test` runs offline: no network, no daemon, no Android keystore. The screens get a
`DaemonConnector` whose Dio adapter is a `FakeDaemon` (`test/fakes.dart`) answering the daemon
routes, and fakes for the discovery and the token store.

| File | What it covers |
|---|---|
| `daemon_session_test.dart` | The session (base URL, token header, timeouts), the error mapping of ADR 0003 codes, `Retry-After`, pairing and the stored token |
| `discovery_screen_test.dart` | The list of daemons, discovery failure and retry, the address typed by hand and `parseAddress` |
| `pairing_screen_test.dart` | Pairing, stored and revoked tokens, every error message, Retry |
| `remote_shell_test.dart` | Status line, tabs and their empty states, Settings and its sources, going back to pairing on a refused token, the developer tools switch |
| `latency_screen_test.dart`, `latency_stats_test.dart` | The benchmark against a fake player, and its maths |
| `accessibility_test.dart` | Tap targets, labels and text contrast guidelines on every screen, every screen at 200 % text size, the colour pairs |

## CI

The `mobile` job of `.github/workflows/ci.yml` runs on every pull request that changes
`apps/mobile/` or `packages/api_client/`: `flutter pub get`, `flutter analyze`, `flutter test`,
then `flutter build apk --debug` (Ubuntu, Java 17). The `lint` job runs the pre-commit hooks,
including `dart format`. See the [CI pipeline](../ci/pipeline.md).

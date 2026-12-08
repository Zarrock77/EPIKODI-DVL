# Desktop app: pairing phones

Part of the [desktop app documentation](README.md).

## Pairing a phone (`lib/pairing_dialog.dart`)

`PairingDialog(client:)` calls `createPairingCode()` when it opens and shows the 6 digits (large,
spaced) and "Valid for N s", counting down every second. The code is single use and valid 120 s
(ADR 0004); when the countdown ends the dialog says "Expired" and offers "New code". A refusal (for
example the 401 message) is written in the dialog, with "New code" to ask again. Above the code,
"Daemon address: host:port" (from `baseUrl`) lets the person compare it with the address the phone
shows before typing the code. Close is focused at
start (or New code when there is one); Escape closes the dialog.

QR code: left of the digits, `PairingQr` draws the `pairing_uri` of the daemon answer
(`mediad://pair?...`, [ADR 0004](../adr/0004-pairing-and-authentication.md))
with the [`qr_flutter`](https://pub.dev/packages/qr_flutter) package (4.1.0, BSD-3-Clause, pure
Dart). It does the same job as the code and lives as long: "New code" renews both, and the QR code
disappears when the code expires. To be read by a phone camera from a sofa it is black modules on a
white square with a 4-module quiet zone, in every theme (the fixed QR colours of the ui-spec), 400
wide in a dialog 980 wide with a gap of 48 before the code (D4, ui-spec 6.11). The `QrCode` is encoded
once per code, not on every tick of the countdown. When `pairing_uri` is null (the daemon only listens
on loopback, the default `MEDIAD_HOST=127.0.0.1`, or mDNS is off as in a container), a sentence takes
its place: phones cannot reach the media center; quit the
app and start it again with `MEDIAD_HOST=0.0.0.0` (the daemon it starts inherits its environment, see
[configuration.md](configuration.md)), or restart a daemon started by hand with it. The installed
app needs nothing: its bundled daemon gets `0.0.0.0` ([daemon command](daemon-connection.md#the-daemon-command)). The 6 digits are
shown in every case.

Accessibility: the title is a header; the code is spoken digit by digit ("Pairing code: 1 2 3 4 5 6");
the countdown is not read every second (it would be noise): a fixed sentence says how long the code is
valid, and an announcement (`liveRegion`) says when it expired. The QR code is an image named "QR code
for the phone app. The pairing code that follows does the same job."; it takes no focus, so Tab,
Enter and Escape work as before. Buttons show the focus of the theme's ring on their edge ([default theme](default-theme.md#focus)).

The QR code is drawn with `QrPainter` in a fixed box, not with `QrImageView`, whose `LayoutBuilder`
breaks the intrinsic measuring of `AlertDialog`. Known limit: the reading by a phone camera on a real
screen has not been checked yet (issue #258).

## Where it is opened

The dialog is opened from the « Pair a phone » row of Settings, section « Devices and remote », where
the paired phones are listed and revoked: see [settings.md](settings.md). The library screen has no
pairing button any more, so there is one path only.

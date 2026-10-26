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

Accessibility: the title is a header; the code is spoken digit by digit ("Pairing code: 1 2 3 4 5 6");
the countdown is not read every second (it would be noise): a fixed sentence says how long the code is
valid, and an announcement (`liveRegion`) says when it expired. Buttons use `focusRing`, a 4 px white
side when focused.

## Paired phones (`lib/devices_dialog.dart`)

`DevicesDialog(client:)` calls `devices()` when it opens and lists each phone (name and id) with a
"Revoke" button. Revoke opens a confirmation ("Revoke <name>?", Cancel focused); on confirm it calls
`revokeDevice(id)`, reloads the list and writes "<name> was revoked." in a live region. A daemon
refusal (401, 404...) is written in the dialog with "Retry"; an empty list says "No phone is paired.".

Accessibility: the title is a header; each Revoke button is named "Revoke <name>" (tooltip), uses
`focusRing`, and the whole dialog works with Tab, Enter and Escape. Close is focused at start.

# ADR 0009: Network share protocol

- **Status**: proposed, to be accepted by the group in the pull request of user story #89
- **Date**: 2026-12-02
- **Decision makers**: the group: Jean-Jacques Delegue (`Zarrock77`), Stanislas (`stanislas-vaudois`),
  Côme le Masne de Chermont (`comelemasnedechermont`)
- **Depends on**: ADR 0002 (rule 3: the daemon gives a playable URL, streamed with `Range`),
  ADR 0003 (error codes), ADR 0008 (storage of share logins)
- **Unblocks**: #363 (connection check), #364 (add-a-share form), #365 and #94 (tests against a demo
  share)

## Context

User story #89 asks for media on a NAS: a share added from the interface with its address and login,
scanned like a local folder, and played through the daemon. The brief names SMB or WebDAV, handled by
the daemon. `CLAUDE.md` limits the scope to a single network protocol, WebDAV if SMB is a problem.

The proof of concept already reads WebDAV: `daemon/mediad/library/webdav.py` lists a folder with
`PROPFIND` through `httpx`, the index walks it, and `GET /sources/{id}/stream` forwards a `Range`
request to the share ([streaming](../daemon/streaming.md)). The tests run it against a real wsgidav
server started by pytest. SMB is not implemented ([known limits](../daemon/known-limits.md)).

Constraints: Windows and Linux, nothing mounted in the operating system (the daemon is a user process,
also run in a container), tests that pass offline, a container share for the demo (#94), and about
three person-days for the whole story.

## Options compared

| | WebDAV (`httpx`, kept) | SMB 2/3 (`smbprotocol`) | NFS |
|---|---|---|---|
| Home devices | Synology (WebDAV Server package), QNAP (Control Panel), TrueNAS, Nextcloud and ownCloud built in; to switch on | On by default on every NAS and on Windows shared folders | Synology, QNAP, TrueNAS; rarely switched on at home; not on Windows |
| Windows and Linux, nothing mounted | Yes: HTTP from the daemon | Yes: a pure Python client | No maintained Python client; the OS client needs mounting (an optional feature on Windows) |
| `Range` streaming through the daemon | The share answers `Range` itself: the daemon forwards it | The daemon opens the file, seeks and copies: a second streaming path to write | Through a mount only |
| Authentication | HTTP Basic or Digest, the same `httpx` auth for list, read and stream | NTLM or Kerberos, sessions and signing handled by the library | By host address, no login: does not fit the story |
| Offline tests | wsgidav in-process (already in place) and `httpx.MockTransport` | Needs a Samba server: a container, not in `uv run pytest` | Needs a server and root rights |
| Container share (#94) | A small wsgidav image, the one of the tests | A Samba image to choose and pin | A kernel server: not in a plain container |
| Effort | Done for list, index and stream; the connection check is left | A new module, its errors, a streaming path and a test server: more than the story's budget | Out of reach |

## Decision

1. **WebDAV is the only network protocol**, read by the daemon with `httpx`. SMB and NFS are not
   implemented this year.
2. **A NAS that only offers SMB**: its user switches on the NAS's WebDAV service (Synology, QNAP,
   TrueNAS and Nextcloud have one). A Windows shared folder, which has no WebDAV service, is mapped
   to a drive letter by Windows and added as a **local folder**: the daemon then reads it like a disk,
   and the user guide says so.
3. **Every share is checked before it is saved**: one `PROPFIND` with `Depth: 1` and the login, with
   one stable code per outcome (`share_login_refused`, `source_unreachable`, `not_a_share`), on
   `POST /sources/check` and on `POST /sources` ([API](../daemon/api.md)).

## Consequences

- **Address rules**: `http://` or `https://` only, with a host; never a login inside the URL (it would
  be listed and logged); spaces and trailing slashes are removed, so a share has one spelling.
- **No server-side request forgery from a client**: a source is added or checked with the local token
  only (the TV app). The stream route builds its URL from the saved share URL plus the quoted path, so
  a phone cannot make the daemon fetch another host; `httpx` does not follow redirects.
- **Certificates**: HTTPS certificates are verified. A self-signed certificate fails the check as
  `source_unreachable`; on a home network the user picks the plain HTTP port of the NAS, or installs a
  valid certificate. Accepting a self-signed certificate after a confirmation is left out.
- **Logins**: stored as decided in ADR 0008 (#91); never in an answer, an error `detail` or a log.
- **Seeking needs a share that answers `Range` requests**; the main NAS servers and wsgidav do.
- The demo share of #94 is a wsgidav container, and its integration tests (#365) run the same code as
  the product.
- If the group later adds SMB, it is a second module next to `webdav.py`, with its own streaming path
  in the daemon: the clients and the API do not change, since they only see a source `kind`.

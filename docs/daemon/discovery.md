# Daemon: network discovery (mDNS)

Part of the [daemon documentation](README.md). The phone side is in
[discovery-and-pairing.md](../mobile/discovery-and-pairing.md). Decisions: ADR 0002 (the daemon
advertises itself) and [ADR 0003](../adr/0003-control-api-protocol.md), section 5 (the API version).

## What is announced

The daemon publishes one DNS-SD service over multicast DNS (`api/mdns.py`, with python-zeroconf) when
the app starts, and removes it when the app stops (the FastAPI lifespan, also after an error).

| Record | Value |
|---|---|
| Service type | `_mediad._tcp` |
| Instance name | `MEDIAD_MDNS_NAME`, default `Media daemon`: what the phone shows in its list |
| Port | `MEDIAD_PORT`, default `8000` |
| Address | one IPv4 address, see [address rules](#address-rules) |
| TXT `api` | major version of the API, today `1` (`API_VERSION` in `api/app.py`) |
| TXT `id` | the daemon id: 32 hexadecimal characters |

The **daemon id** is random. Migration `0010_daemon.sql` creates it once in the database (table
`daemon`, one row), so it is kept across restarts and does not change with the address. Another
database means another media center with another id. It is not a secret: the whole local network
receives it.

`GET /health`, which is open, returns the same two values as `api_version` and `daemon_id`. A phone
that typed the address learns them too ([api.md](api.md)).

The records keep the python-zeroconf TTLs: 120 s for the address and the SRV record (host and port),
4500 s (75 min) for the PTR record (the service in the list) and the TXT record.

### Address rules

- The address is the bind address (`MEDIAD_HOST`). For `0.0.0.0` it is the address of the interface
  that holds the default route (`advertised_address`), or `127.0.0.1` when there is no route.
- With the default bind `127.0.0.1`, other devices discover the daemon but cannot reach it. A phone
  needs `MEDIAD_HOST=0.0.0.0` or a LAN address ([configuration.md](configuration.md)).
- The address is resolved once, when the app is created. The QR code address is resolved again
  at each `POST /pairing`, with the same rule ([authentication.md](authentication.md#pairing-a-phone)).

## When mDNS is off

`MEDIAD_MDNS=off` announces nothing. It is set in the Docker image, because a container does not see
the host network and would announce a wrong address. Without mDNS, `POST /pairing` gives no QR code
and the user types the address on the phone.

## Stop and goodbye

A clean stop sends the **goodbye**: the same records with a TTL of 0, three times, about 140 ms
apart. Browsers then drop the service at once. These stops are clean:

- Ctrl+C or Ctrl+Break in a terminal, or `SIGTERM`: uvicorn handles them the same way;
- the end of standard input when `MEDIAD_EXIT_WITH_PARENT=1` is set. This is how the desktop app
  stops the daemon it started: it closes the pipe and kills the process only if it is still
  running 3 s later ([daemon-connection.md](../desktop/daemon-connection.md)).

A hard kill sends nothing: `taskkill /F`, `kill -9`, a crash or a power cut. Browsers keep the
service until its records expire: the address after 120 s, the service in the list after up to
75 min. Meanwhile a phone may still list the daemon, and connecting to it fails as « unreachable ».
A daemon started again with the same name announces the same records again.

## How to check it

Start the daemon on the network (`MEDIAD_HOST=0.0.0.0`), then on another machine of the same network:

- Linux: `avahi-browse -rt _mediad._tcp` lists the instance with its address, port and TXT record
  (`api=1`, `id=…`).
- Windows with Bonjour, or macOS: `dns-sd -B _mediad._tcp` lists it (`Add`). Then
  `dns-sd -L "Media daemon" _mediad._tcp` gives the host, port and TXT record.

After a clean stop, `avahi-browse -r _mediad._tcp` (without `-t`, it keeps running) prints a line
starting with `-`, and `dns-sd -B` prints `Rmv`.

`avahi-browse` inside WSL 2 does not see a daemon that runs on Windows: the default NAT mode does
not forward multicast. Browse from another machine.

## How the phone uses it

`apps/mobile/lib/discovery.dart` browses `_mediad._tcp` with the `nsd` package (IPv4 addresses) and
shows one row per instance. It does not read the TXT record yet. #393 will store the device token
under the daemon `id` instead of `host:port`, so a daemon that changed address keeps its pairing.
Details: [discovery-and-pairing.md](../mobile/discovery-and-pairing.md).

## Tests

`daemon/tests/test_mdns.py`, offline:

- the service is registered at startup and unregistered at shutdown, even after an error;
- `MEDIAD_MDNS=off` builds no registrar;
- the `ServiceInfo` has the type, name, port, address and both TXT properties;
- the TXT `id` is the one `GET /health` returns, and a second app on the same database finds the
  same id, while another database gets another one;
- the advertised address rules.

The goodbye itself goes on the network, so no unit test checks it. It was checked with a packet
capture of the three stops above ([#357](https://github.com/Zarrock77/EPIKODI-DVL/issues/357)).

## Known limits

- One IPv4 address. A machine reachable on several networks announces only one of them. A VPN or a
  virtual adapter that holds the default route would make it the wrong one.
- The address is stale if the PC changes network: restart the daemon.
- After a hard kill, phones may list the daemon for up to 75 min (see [Stop and goodbye](#stop-and-goodbye)).
- Two daemons with the same `MEDIAD_MDNS_NAME` on one network are not detected: both start and
  announce the same instance name. Give each one its own name.
- No IPv6 address is announced.

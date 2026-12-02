import re
import socket

from authed import LOCAL, authed

from mediad import config
from mediad.api.app import create_app, create_app_from_settings
from mediad.api.mdns import SERVICE_TYPE, ZeroconfRegistrar, advertised_address


class FakeRegistrar:
    def __init__(self):
        self.events = []
        self.properties = None

    async def register(self, properties):
        self.events.append("register")
        self.properties = properties

    async def unregister(self):
        self.events.append("unregister")


def test_registers_at_startup_and_unregisters_at_shutdown():
    registrar = FakeRegistrar()
    with authed(create_app(LOCAL, registrar=registrar)) as client:
        assert registrar.events == ["register"]
        assert client.get("/health").status_code == 200
    assert registrar.events == ["register", "unregister"]


def test_unregisters_even_if_shutdown_follows_an_error():
    registrar = FakeRegistrar()
    try:
        with authed(create_app(LOCAL, registrar=registrar)):
            raise RuntimeError("boom")
    except RuntimeError:
        pass
    assert registrar.events == ["register", "unregister"]


def test_advertises_the_mediad_service_type():
    info = ZeroconfRegistrar("Living room", "127.0.0.1", 9123).service_info({"api": "1", "id": "abc"})
    assert (info.type, info.name, info.port) == (SERVICE_TYPE, f"Living room.{SERVICE_TYPE}", 9123)
    assert info.addresses == [socket.inet_aton("127.0.0.1")]
    assert info.properties == {b"api": b"1", b"id": b"abc"}


def test_publishes_the_api_version_and_the_daemon_id():
    registrar = FakeRegistrar()
    with authed(create_app(LOCAL, registrar=registrar)) as client:
        health = client.get("/health").json()
    assert registrar.properties == {"api": "1", "id": health["daemon_id"]}
    assert re.fullmatch(r"[0-9a-f]{32}", health["daemon_id"])


def test_the_daemon_id_is_kept_with_the_database(tmp_path):
    def daemon_id(db_path):
        with authed(create_app(LOCAL, db_path=db_path)) as client:
            return client.get("/health").json()["daemon_id"]

    first = daemon_id(tmp_path / "mediad.db")
    assert daemon_id(tmp_path / "mediad.db") == first  # a restart keeps it
    assert daemon_id(tmp_path / "other.db") != first  # another database is another media center


def test_mdns_can_be_turned_off(monkeypatch):
    def refuse(*args):
        raise AssertionError("the registrar must not be built when MEDIAD_MDNS=off")

    monkeypatch.setenv("MEDIAD_LOCAL_TOKEN", LOCAL)
    monkeypatch.setenv("MEDIAD_MDNS", "off")
    monkeypatch.setattr("mediad.api.app.ZeroconfRegistrar", refuse)
    with authed(create_app_from_settings(config.load())) as client:
        assert client.get("/health").status_code == 200


def test_a_bind_address_is_advertised_as_it_is():
    assert advertised_address("127.0.0.1") == "127.0.0.1"
    assert advertised_address("192.168.1.10") == "192.168.1.10"


def test_binding_every_interface_never_advertises_the_wildcard():
    address = advertised_address("0.0.0.0")
    assert address != "0.0.0.0"
    socket.inet_aton(address)  # a real IPv4 address, whatever the machine (loopback when offline)

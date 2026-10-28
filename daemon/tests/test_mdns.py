import socket

from authed import LOCAL, authed
from zeroconf import ServiceInfo

from mediad.api.app import create_app, create_app_from_env, listen_address
from mediad.api.mdns import SERVICE_TYPE, ZeroconfRegistrar, advertised_address


class FakeRegistrar:
    def __init__(self):
        self.events = []

    async def register(self):
        self.events.append("register")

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


def test_env_configures_the_listen_address(monkeypatch):
    assert listen_address() == ("127.0.0.1", 8000)
    monkeypatch.setenv("MEDIAD_HOST", "10.0.0.5")
    monkeypatch.setenv("MEDIAD_PORT", "9123")
    assert listen_address() == ("10.0.0.5", 9123)


def test_advertises_the_mediad_service_type():
    info = ZeroconfRegistrar("Living room", "127.0.0.1", 9123)._info
    assert (info.type, info.name, info.port) == (SERVICE_TYPE, f"Living room.{SERVICE_TYPE}", 9123)
    assert info.addresses == [socket.inet_aton("127.0.0.1")]


def test_mdns_can_be_turned_off(monkeypatch):
    def refuse(*args):
        raise AssertionError("the registrar must not be built when MEDIAD_MDNS=off")

    monkeypatch.setenv("MEDIAD_LOCAL_TOKEN", LOCAL)
    monkeypatch.setenv("MEDIAD_MDNS", "off")
    monkeypatch.setattr("mediad.api.app.ZeroconfRegistrar", refuse)
    with authed(create_app_from_env()) as client:
        assert client.get("/health").status_code == 200


def test_a_bind_address_is_advertised_as_it_is():
    assert advertised_address("127.0.0.1") == "127.0.0.1"
    assert advertised_address("192.168.1.10") == "192.168.1.10"


def test_binding_every_interface_never_advertises_the_wildcard():
    address = advertised_address("0.0.0.0")
    assert address != "0.0.0.0"
    socket.inet_aton(address)  # a real IPv4 address, whatever the machine (loopback when offline)

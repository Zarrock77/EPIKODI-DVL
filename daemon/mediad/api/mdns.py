"""mDNS advertisement so clients find the daemon without typing an address (ADR 0002)."""

import socket
from typing import Protocol

from zeroconf import ServiceInfo
from zeroconf.asyncio import AsyncZeroconf

SERVICE_TYPE = "_mediad._tcp.local."


class Registrar(Protocol):
    """What the app lifespan needs; tests inject a fake one."""

    async def register(self, properties: dict[str, str]) -> None: ...

    async def unregister(self) -> None: ...


def advertised_address(host: str) -> str:
    """What clients should connect to: the bind address, or the LAN one when bound to every interface."""
    if host not in ("0.0.0.0", ""):
        return socket.gethostbyname(host)
    # shortcut: one address, that of the interface holding the default route; a machine with
    # several reachable networks advertises only that one. No packet is sent by `connect` on UDP.
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
        try:
            probe.connect(("192.0.2.1", 9))
            return probe.getsockname()[0]
        except OSError:  # no route at all (offline): only this machine can reach the daemon
            return "127.0.0.1"


class ZeroconfRegistrar:
    def __init__(self, name: str, host: str, port: int) -> None:
        self._name = name
        self._port = port
        self._address = socket.inet_aton(advertised_address(host))
        self._info: ServiceInfo | None = None
        self._zc: AsyncZeroconf | None = None

    def service_info(self, properties: dict[str, str]) -> ServiceInfo:
        """The announced service: its name, port and address, and `properties` as its TXT record."""
        return ServiceInfo(
            SERVICE_TYPE,
            f"{self._name}.{SERVICE_TYPE}",
            port=self._port,
            addresses=[self._address],
            properties=properties,
        )

    async def register(self, properties: dict[str, str]) -> None:
        self._info = self.service_info(properties)
        self._zc = AsyncZeroconf()
        await self._zc.async_register_service(self._info)

    async def unregister(self) -> None:
        """Sends the goodbye packets, so browsers drop the service at once instead of at its TTL."""
        if self._zc is not None and self._info is not None:
            # The call only schedules the goodbye: closing before that task ends would never send it.
            await (await self._zc.async_unregister_service(self._info))
            await self._zc.async_close()

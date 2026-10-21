"""mDNS advertisement so clients find the daemon without typing an address (ADR 0002)."""

import socket
from typing import Protocol

from zeroconf import ServiceInfo
from zeroconf.asyncio import AsyncZeroconf

SERVICE_TYPE = "_epikodi._tcp.local."


class Registrar(Protocol):
    """What the app lifespan needs; tests inject a fake one."""

    async def register(self) -> None: ...

    async def unregister(self) -> None: ...


class ZeroconfRegistrar:
    def __init__(self, name: str, host: str, port: int) -> None:
        self._info = ServiceInfo(
            SERVICE_TYPE,
            f"{name}.{SERVICE_TYPE}",
            port=port,
            # shortcut: advertises the bind address as is, so 0.0.0.0 is not reachable; resolve
            # the LAN addresses when the daemon stops being loopback-only.
            addresses=[socket.inet_aton(socket.gethostbyname(host))],
        )
        self._zc: AsyncZeroconf | None = None

    async def register(self) -> None:
        self._zc = AsyncZeroconf()
        await self._zc.async_register_service(self._info)

    async def unregister(self) -> None:
        if self._zc is not None:
            await self._zc.async_unregister_service(self._info)
            await self._zc.async_close()

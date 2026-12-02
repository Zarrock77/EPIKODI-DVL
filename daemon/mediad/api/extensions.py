"""Routes of the extension lifecycle (#384, ADR 0006 section 7): list, install, start, stop, remove.

Reads take any token; changes take the local token (the desktop app). The manager does the work
(`mediad/extensions/manager.py`); this module maps its errors to the answers of ADR 0003.
"""

import os
import tempfile
from collections.abc import Awaitable, Callable
from pathlib import Path
from typing import Annotated, Literal

from fastapi import Depends, FastAPI, File, Form, HTTPException, Request, Response, UploadFile
from pydantic import BaseModel

from ..extensions.manager import ExtensionError, ExtensionManager
from ..extensions.package import MAX_PACKAGE_BYTES, PackageError
from .errors import ApiError

_MULTIPART_OVERHEAD = 64 * 1024  # the form fields and boundaries around the package


class ExtensionOut(BaseModel):
    id: str
    name: str
    version: str
    type: str
    state: Literal["installed", "running", "stopped", "failed"]
    permissions: list[str]


class ExtensionList(BaseModel):
    items: list[ExtensionOut]


def add_extension_routes(
    app: FastAPI,
    manager: ExtensionManager,
    any_token: Callable[..., Awaitable[None]],
    local_only: Callable[..., Awaitable[None]],
) -> None:
    async def bounded(request: Request) -> None:
        """Refuse an upload that announces more than a package may weigh, before reading it."""
        length = request.headers.get("content-length", "")
        if length.isdigit() and int(length) > MAX_PACKAGE_BYTES + _MULTIPART_OVERHEAD:
            raise HTTPException(413, f"a package is at most {MAX_PACKAGE_BYTES} bytes")

    @app.get("/extensions", dependencies=[Depends(any_token)], tags=["extensions"])
    async def list_extensions() -> ExtensionList:
        return {"items": manager.list()}

    @app.post("/extensions", status_code=201, dependencies=[Depends(local_only), Depends(bounded)], tags=["extensions"])
    async def install_extension(
        package: Annotated[UploadFile, File(description="the .dvlx package")],
        permissions: Annotated[list[str], Form(description="the permissions the user accepted")] = (),
    ) -> ExtensionOut:
        """Install a package and start it; 422 lists every problem of an invalid package."""
        with tempfile.TemporaryDirectory(prefix="dvl-upload-") as folder:
            path = Path(folder) / "package.dvlx"
            await _save(package, path)
            try:
                return await manager.install(path, permissions)
            except PackageError as exc:
                problems = [{"loc": p.location, "msg": p.message} for p in exc.problems]
                raise ApiError(422, problems, "invalid_package") from None
            except ExtensionError as exc:
                raise ApiError(exc.status, str(exc), exc.code) from None

    @app.post("/extensions/{extension_id}/start", dependencies=[Depends(local_only)], tags=["extensions"])
    async def start_extension(extension_id: str) -> ExtensionOut:
        return await _run(manager.start(extension_id))

    @app.post("/extensions/{extension_id}/stop", dependencies=[Depends(local_only)], tags=["extensions"])
    async def stop_extension(extension_id: str) -> ExtensionOut:
        return await _run(manager.stop(extension_id))

    @app.delete("/extensions/{extension_id}", status_code=204, dependencies=[Depends(local_only)], tags=["extensions"])
    async def remove_extension(extension_id: str) -> Response:
        await _run(manager.remove(extension_id))
        return Response(status_code=204)


async def _save(upload: UploadFile, path: Path) -> None:
    """Copy the upload to `path`; 413 once it goes past the package limit, whatever its headers said."""
    written = 0
    with path.open("wb") as out:
        while chunk := await upload.read(1024 * 1024):
            written += len(chunk)
            if written > MAX_PACKAGE_BYTES:
                raise HTTPException(413, f"a package is at most {MAX_PACKAGE_BYTES} bytes")
            out.write(chunk)
        out.flush()
        os.fsync(out.fileno())


async def _run(action: Awaitable):
    try:
        return await action
    except ExtensionError as exc:
        raise ApiError(exc.status, str(exc), exc.code) from None

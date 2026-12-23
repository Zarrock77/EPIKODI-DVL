"""Routes of the extension lifecycle (#384, ADR 0006 section 7): list, read a package before its installation
(#469), install, start, stop, remove; the settings of an extension (#461); and the home-screen widgets, their
actions and their images (#466).

Reads take any token; changes take the local token (the desktop app). The manager does the work
(`mediad/extensions/manager.py`); this module maps its errors to the answers of ADR 0003.
"""

import os
import tempfile
from collections.abc import Awaitable, Callable
from datetime import datetime
from pathlib import Path
from typing import Annotated, Any, Literal

from fastapi import Body, Depends, FastAPI, File, Form, HTTPException, Response, UploadFile
from fastapi.responses import FileResponse
from pydantic import BaseModel
from starlette.exceptions import HTTPException as StarletteHTTPException
from starlette.requests import HTTPConnection
from starlette.responses import JSONResponse
from starlette.types import ASGIApp, Message, Receive, Scope, Send

from ..extensions.manager import ExtensionError, ExtensionManager
from ..extensions.package import MAX_PACKAGE_BYTES, PackageError
from ..extensions.rpc import Reason
from ..extensions.settings import SettingsRefused
from .errors import CODES, ApiError

INSPECT = "/extensions/inspect"
UPLOADS = {"/extensions", INSPECT}  # the routes that take a package
_MULTIPART_OVERHEAD = 64 * 1024  # the form fields and boundaries around the package
MAX_UPLOAD_BYTES = MAX_PACKAGE_BYTES + _MULTIPART_OVERHEAD


class ExtensionFailure(BaseModel):
    """Why the extension last failed (docs/daemon/extension-runtime.md, « Failures »)."""

    reason: Reason
    detail: str  # for the developer, never shown as the reason
    at: datetime


class ExtensionOut(BaseModel):
    id: str
    name: str
    version: str
    type: str
    state: Literal["installed", "running", "stopped", "failed"]
    permissions: list[str]
    failure: ExtensionFailure | None  # the last one, also once the extension runs again


class ExtensionList(BaseModel):
    items: list[ExtensionOut]


class ExtensionPackage(BaseModel):
    """What a package says of itself, for the user to accept its permissions before it is installed."""

    id: str
    name: str
    version: str
    author: str
    description: str
    type: str
    permissions: list[str]
    installed_version: str | None  # of the same extension: an installation answers 409 until it is removed
    sha256: str  # of the package: to send with the installation, so that the one installed is the one shown


class SettingChoice(BaseModel):
    value: str
    label: str


class ExtensionSetting(BaseModel):
    """A setting the manifest declares, with the value the extension receives."""

    id: str
    type: Literal["text", "number", "choice"]
    label: str
    value: str | float
    default: str | float
    min: float | None = None  # number: the bounds, null when there is none
    max: float | None = None
    choices: list[SettingChoice] = []  # choice: in the order of the manifest


class ExtensionSettings(BaseModel):
    items: list[ExtensionSetting]


class WidgetBlock(BaseModel):
    """A block of a widget (ADR 0006, section 5): the fields of its `type` are given, the others are not."""

    type: Literal["text", "icon", "image", "value", "action"]
    style: Literal["title", "body"] | None = None  # text
    text: str | None = None  # text
    name: str | None = None  # icon: a widget icon of docs/design/ui-spec.md, section 5
    label: str | None = None  # icon, image, value, action: what the screen reader says
    url: str | None = None  # image: the path of GET /extensions/{extension_id}/assets/{name}
    value: str | None = None  # value
    unit: str | None = None  # value, optional
    id: str | None = None  # action: for POST /widgets/{extension_id}/actions/{action_id}


class WidgetOut(BaseModel):
    extension_id: str
    name: str  # of the extension
    blocks: list[WidgetBlock]
    updated_at: datetime  # of the last valid answer of the extension
    stale: bool  # its last call failed: these blocks are those of the call before


class WidgetList(BaseModel):
    items: list[WidgetOut]


IMAGE_TYPES = {".png": "image/png", ".jpg": "image/jpeg", ".jpeg": "image/jpeg"}


def add_extension_routes(
    app: FastAPI,
    manager: ExtensionManager,
    any_token: Callable[..., Awaitable[None]],
    local_only: Callable[..., Awaitable[None]],
) -> None:
    app.add_middleware(UploadGuard, check=local_only)

    @app.get("/extensions", dependencies=[Depends(any_token)], tags=["extensions"])
    async def list_extensions() -> ExtensionList:
        return {"items": manager.list()}

    @app.post("/extensions", status_code=201, dependencies=[Depends(local_only)], tags=["extensions"])
    async def install_extension(
        package: Annotated[UploadFile, File(description="the .dvlx package")],
        permissions: Annotated[list[str], Form(description="the permissions the user accepted")] = (),
        sha256: Annotated[
            str | None, Form(description="the digest POST /extensions/inspect gave: another package is refused")
        ] = None,
    ) -> ExtensionOut:
        """Install a package and start it; 422 lists every problem of an invalid package."""
        return await _with_package(package, lambda path: manager.install(path, permissions, sha256))

    @app.post(INSPECT, dependencies=[Depends(local_only)], tags=["extensions"])
    async def inspect_extension(
        package: Annotated[UploadFile, File(description="the .dvlx package")],
    ) -> ExtensionPackage:
        """What the package asks for, checked as an installation does; nothing is installed, run nor kept."""
        return await _with_package(package, manager.inspect)

    @app.post("/extensions/{extension_id}/start", dependencies=[Depends(local_only)], tags=["extensions"])
    async def start_extension(extension_id: str) -> ExtensionOut:
        return await _run(manager.start(extension_id))

    @app.post("/extensions/{extension_id}/stop", dependencies=[Depends(local_only)], tags=["extensions"])
    async def stop_extension(extension_id: str) -> ExtensionOut:
        return await _run(manager.stop(extension_id))

    @app.get("/extensions/{extension_id}/settings", dependencies=[Depends(any_token)], tags=["extensions"])
    async def extension_settings(extension_id: str) -> ExtensionSettings:
        try:
            return {"items": manager.get_settings(extension_id)}
        except ExtensionError as exc:
            raise ApiError(exc.status, str(exc), exc.code) from None

    @app.patch("/extensions/{extension_id}/settings", dependencies=[Depends(local_only)], tags=["extensions"])
    async def change_extension_settings(
        extension_id: str,
        changes: Annotated[dict[str, Any], Body(description="setting id: its new value, or null for its default")],
    ) -> ExtensionSettings:
        """Change the settings sent, and no other; a refused value answers 422 and nothing is saved."""
        try:
            return {"items": manager.change_settings(extension_id, changes)}
        except ExtensionError as exc:
            raise ApiError(exc.status, str(exc), exc.code) from None
        except SettingsRefused as exc:
            detail = [{"type": "setting", "loc": ["body", k], "msg": v} for k, v in exc.problems.items()]
            raise ApiError(422, detail, "invalid_body") from None

    @app.get("/widgets", dependencies=[Depends(any_token)], tags=["extensions"])
    async def list_widgets() -> WidgetList:
        """The cards of the running extensions that hold `widget`; one that never gave a valid card is not
        listed. `widget.changed` on /ws/events says when to read them again."""
        return {"items": manager.widget_list()}

    @app.post(
        "/widgets/{extension_id}/actions/{action_id}",
        status_code=204,
        dependencies=[Depends(local_only)],
        tags=["extensions"],
    )
    async def run_widget_action(extension_id: str, action_id: str) -> Response:
        """Run an action of the card (`widget.action`); answers once the card was asked again after it."""
        await _run(manager.widget_action(extension_id, action_id))
        return Response(status_code=204)

    @app.get(
        "/extensions/{extension_id}/assets/{name:path}",
        response_class=FileResponse,
        responses={200: {"content": {"image/png": {}, "image/jpeg": {}}, "description": "The image file"}},
        dependencies=[Depends(any_token)],
        tags=["extensions"],
    )
    async def extension_asset(extension_id: str, name: str) -> FileResponse:
        """An image of the assets/ folder of the package, and no other file of it."""
        try:
            path = manager.asset(extension_id, name)
        except ExtensionError as exc:
            raise ApiError(exc.status, str(exc), exc.code) from None
        return FileResponse(
            path, media_type=IMAGE_TYPES[path.suffix.lower()], headers={"X-Content-Type-Options": "nosniff"}
        )

    @app.delete("/extensions/{extension_id}", status_code=204, dependencies=[Depends(local_only)], tags=["extensions"])
    async def remove_extension(extension_id: str) -> Response:
        await _run(manager.remove(extension_id))
        return Response(status_code=204)


class UploadGuard:
    """Checks the token and the size of a POST to one of `UPLOADS` before its body is read.

    FastAPI parses a form, and spools it to disk, before it runs the dependencies of the route: without
    this, anyone on the network could make the daemon write gigabytes before hearing a 401. The body
    is read here, at most MAX_UPLOAD_BYTES of it (a chunked upload has no length to trust), then
    handed to the route.
    """

    def __init__(self, app: ASGIApp, check: Callable[[HTTPConnection], Awaitable[None]]) -> None:
        self.app, self.check = app, check

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http" or scope["method"] != "POST" or scope["path"] not in UPLOADS:
            await self.app(scope, receive, send)
            return
        connection = HTTPConnection(scope)
        try:
            await self.check(connection)
        except StarletteHTTPException as exc:
            await _answer(scope, receive, send, exc.status_code, str(exc.detail), exc.headers)
            return
        length = connection.headers.get("content-length", "")
        if length.isdigit() and int(length) > MAX_UPLOAD_BYTES:
            await _answer(scope, receive, send, 413, f"a package is at most {MAX_PACKAGE_BYTES} bytes")
            return
        body, more = bytearray(), True
        while more:
            message = await receive()
            if message["type"] == "http.disconnect":
                return
            body += message.get("body", b"")
            more = message.get("more_body", False)
            if len(body) > MAX_UPLOAD_BYTES:
                await _answer(scope, receive, send, 413, f"a package is at most {MAX_PACKAGE_BYTES} bytes")
                return
        replayed = False

        async def replay() -> Message:
            nonlocal replayed
            if replayed:
                return await receive()  # the disconnect, once the answer is sent
            replayed = True
            return {"type": "http.request", "body": bytes(body), "more_body": False}

        await self.app(scope, replay, send)


async def _answer(scope: Scope, receive: Receive, send: Send, status: int, detail: str, headers=None) -> None:
    """An error answer of ADR 0003, sent before the route runs."""
    code = CODES.get(status, "error")
    await JSONResponse({"detail": detail, "code": code}, status_code=status, headers=headers)(scope, receive, send)


async def _with_package(upload: UploadFile, action: Callable[[Path], Awaitable[dict]]) -> dict:
    """The answer of `action` for the uploaded package, whose copy is deleted once it ends."""
    with tempfile.TemporaryDirectory(prefix="dvl-upload-") as folder:
        path = Path(folder) / "package.dvlx"
        await _save(upload, path)
        try:
            return await _run(action(path))
        except PackageError as exc:
            problems = [{"loc": p.location, "msg": p.message} for p in exc.problems]
            raise ApiError(422, problems, "invalid_package") from None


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

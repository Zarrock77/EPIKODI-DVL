"""Error answers of ADR 0003 (section 3): `{"detail": ..., "code": ...}`, `code` stable for clients."""

import json

from fastapi import FastAPI, HTTPException, Request
from fastapi.exception_handlers import http_exception_handler, request_validation_exception_handler
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from starlette.exceptions import HTTPException as StarletteHTTPException

# The code of a status when the route gives no more precise one (ADR 0003 table).
CODES = {
    400: "bad_request",
    401: "unauthorized",
    403: "forbidden",
    404: "not_found",
    405: "method_not_allowed",
    409: "conflict",
    413: "too_large",
    415: "unsupported_format",
    416: "range_not_satisfiable",
    422: "invalid_body",
    429: "too_many_attempts",
    502: "source_unreachable",
}


class ApiError(HTTPException):
    """An error whose code is more precise than the one of its status (`last_profile`, not `conflict`)."""

    def __init__(self, status_code: int, detail: str, code: str) -> None:
        super().__init__(status_code, detail)
        self.code = code


def install_error_codes(app: FastAPI) -> None:
    @app.exception_handler(StarletteHTTPException)
    async def with_code(request: Request, exc: StarletteHTTPException) -> JSONResponse:
        response = await http_exception_handler(request, exc)
        if isinstance(response, JSONResponse):
            code = exc.code if isinstance(exc, ApiError) else CODES.get(exc.status_code, "error")
            return JSONResponse(
                {"detail": exc.detail, "code": code},
                status_code=exc.status_code,
                headers=exc.headers,
            )
        return response

    @app.exception_handler(Exception)
    async def internal(request: Request, exc: Exception) -> JSONResponse:
        return JSONResponse({"detail": "internal error", "code": "internal"}, status_code=500)

    @app.exception_handler(RequestValidationError)
    async def invalid(request: Request, exc: RequestValidationError) -> JSONResponse:
        response = await request_validation_exception_handler(request, exc)  # FastAPI's encoded detail
        body = json.loads(response.body)
        # Never echo what was sent: `input` and `ctx` can hold a whole body, password included.
        body["detail"] = [{k: e[k] for k in ("type", "loc", "msg") if k in e} for e in body["detail"]]
        return JSONResponse({**body, "code": "invalid_body"}, status_code=response.status_code)

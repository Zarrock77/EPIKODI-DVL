"""Error answers of ADR 0003 (section 3): `{"detail": ..., "code": ...}`, `code` stable for clients."""

import json

from fastapi import FastAPI, Request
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
    409: "conflict",
    413: "too_large",
    415: "unsupported_format",
    429: "too_many_attempts",
    502: "source_unreachable",
}


def install_error_codes(app: FastAPI) -> None:
    @app.exception_handler(StarletteHTTPException)
    async def with_code(request: Request, exc: StarletteHTTPException) -> JSONResponse:
        response = await http_exception_handler(request, exc)
        if exc.status_code in CODES and isinstance(response, JSONResponse):
            return JSONResponse(
                {"detail": exc.detail, "code": CODES[exc.status_code]},
                status_code=exc.status_code,
                headers=exc.headers,
            )
        return response

    @app.exception_handler(RequestValidationError)
    async def invalid(request: Request, exc: RequestValidationError) -> JSONResponse:
        response = await request_validation_exception_handler(request, exc)  # FastAPI's encoded detail
        body = json.loads(response.body)
        return JSONResponse({**body, "code": "invalid_body"}, status_code=response.status_code)

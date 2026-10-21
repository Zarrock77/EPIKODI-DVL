FROM python:3.12-slim

COPY --from=ghcr.io/astral-sh/uv:0.9.28 /uv /usr/local/bin/uv

WORKDIR /app
# Dependencies first, so a code change does not reinstall them.
COPY pyproject.toml uv.lock ./
RUN uv sync --frozen --no-dev --no-install-project
COPY mediad ./mediad
RUN uv sync --frozen --no-dev

RUN useradd --system --no-create-home mediad
USER mediad

# Inside the container the daemon listens on every interface; publish the port on the host
# loopback only (see README) until authentication exists.
ENV MEDIAD_HOST=0.0.0.0 MEDIAD_PORT=8000 MEDIAD_MDNS=off PATH="/app/.venv/bin:$PATH"
EXPOSE 8000
HEALTHCHECK --interval=30s --timeout=3s CMD python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health')"
CMD ["python", "-m", "mediad"]

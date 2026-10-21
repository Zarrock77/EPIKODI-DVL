import uvicorn

# Loopback only: the POC has no authentication yet (see app.py).
uvicorn.run("mediad.app:create_app_from_env", factory=True, host="127.0.0.1", port=8000)

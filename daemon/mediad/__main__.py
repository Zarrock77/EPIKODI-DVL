import uvicorn

# Absolute import and a factory object (not a "module:name" string): PyInstaller runs this file as a
# plain script and cannot see a module that is only imported by name at run time.
from mediad.app import create_app_from_env, listen_address

# Loopback by default: the POC has no authentication yet (see app.py).
host, port = listen_address()
uvicorn.run(create_app_from_env, factory=True, host=host, port=port)

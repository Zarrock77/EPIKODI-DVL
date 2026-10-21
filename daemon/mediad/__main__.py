import logging

import uvicorn

# Absolute import and a factory object (not a "module:name" string): PyInstaller runs this file as a
# plain script and cannot see a module that is only imported by name at run time.
from mediad.app import create_app_from_env, listen_address

# Loopback by default; MEDIAD_HOST opens it to the network (requests are authenticated, see auth.py).
logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")
host, port = listen_address()
uvicorn.run(create_app_from_env, factory=True, host=host, port=port)

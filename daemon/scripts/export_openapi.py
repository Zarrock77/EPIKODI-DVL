"""Write the OpenAPI schema of the daemon: `uv run python scripts/export_openapi.py [output]`.

The default output is packages/api_client/openapi.json, the input of the Dart client generator.
"""

import json
import sys
from pathlib import Path

from mediad.api.app import create_app

default = Path(__file__).resolve().parents[2] / "packages" / "api_client" / "openapi.json"
output = Path(sys.argv[1]) if len(sys.argv) > 1 else default
# The token and the in-memory database are placeholders: the schema does not depend on them.
schema = create_app("export").openapi()
output.write_text(json.dumps(schema, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

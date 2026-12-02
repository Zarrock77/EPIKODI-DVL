"""Write the JSON Schema of an extension manifest: `uv run python scripts/export_manifest_schema.py`.

The output is docs/extensions/manifest.schema.json; tests/test_extension_manifest.py fails until it is
written again after a change of mediad/extensions/manifest.py.
"""

import json
from pathlib import Path

from mediad.extensions.manifest import json_schema

output = Path(__file__).resolve().parents[2] / "docs" / "extensions" / "manifest.schema.json"
output.write_bytes((json.dumps(json_schema(), indent=2, ensure_ascii=False) + "\n").encode("utf-8"))

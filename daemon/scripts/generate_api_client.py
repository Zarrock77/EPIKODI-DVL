"""Regenerate packages/api_client from the API: `uv run python scripts/generate_api_client.py`.

Exports the OpenAPI schema, then runs the Dart generator and build_runner. Needs the Dart SDK on the PATH.
"""

import shutil
import subprocess
import sys
from pathlib import Path

client = Path(__file__).resolve().parents[2] / "packages" / "api_client"
dart = shutil.which("dart")
if dart is None:
    sys.exit("dart not found: install Flutter or the Dart SDK (docs/getting-started.md)")

subprocess.run([sys.executable, str(Path(__file__).with_name("export_openapi.py"))], check=True)
shutil.rmtree(client / "lib", ignore_errors=True)  # the generator never deletes the files of a removed route
for args in (["pub", "get"], ["run", "swagger_parser"], ["run", "build_runner", "build"]):
    subprocess.run([dart, *args], cwd=client, check=True)
# build_runner leaves its formatting to the user: format as the repository hooks do, so the diff stays stable.
subprocess.run([dart, "format", "lib"], cwd=client, check=True)

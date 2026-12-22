# Daemon: generated Dart client

Part of the [daemon documentation](README.md).

## How it works

`packages/api_client` is the Dart client of the [API](api.md). It is **generated**, never edited by
hand: `lib/` is rebuilt from the OpenAPI schema that FastAPI produces.

1. `daemon/scripts/export_openapi.py` writes the schema to `packages/api_client/openapi.json`
   (committed, so a schema change shows up in the diff of the pull request).
2. `swagger_parser` (pure Dart, configured in `packages/api_client/swagger_parser.yaml`) turns it
   into one Retrofit client per route tag (`sources`, `player`, `devices`, `pairing`, `health`) and
   one data class per schema.
3. `build_runner` writes the `.g.dart` files (JSON serialization and the Retrofit calls).

```mermaid
flowchart TB
  accTitle: Generation of the Dart client
  accDescr: The FastAPI routes are exported to openapi.json, swagger_parser turns it into Dart classes, build_runner completes them, and both apps use the result.
  routes["FastAPI routes"] -->|export_openapi.py| schema["openapi.json"]
  schema -->|swagger_parser| classes["Retrofit clients<br/>and data classes"]
  classes -->|build_runner| lib["packages/api_client/lib"]
  lib --> desktop["Desktop app"]
  lib --> mobile["Mobile app"]
```

## Regenerate

From `daemon/`, with the Dart SDK on the PATH:

```
uv run python scripts/generate_api_client.py
```

Commit `openapi.json` and `lib/` together with the API change. The CI job *API client is up to date*
runs the same command and fails if any file differs (see [CI pipeline](../ci/pipeline.md)).

## Adding a route

Give it a response model (`-> Model`, never `-> dict`) and a `tags=[...]`: without them the schema
has no response type and the route lands in a client without a name. The function name becomes the
Dart method name (`generate_unique_id_function` in `mediad/api/app.py`).

## Known limits

- The client talks `dio`: the apps pass it a `Dio` carrying the `Authorization` header.
- `GET /sources/{id}/stream` is generated as `Future<void>`: the player opens that URL itself, the
  client is never used to read the body.
- shortcut: the WebSocket `/ws/player` is not in OpenAPI, so it has no generated code.

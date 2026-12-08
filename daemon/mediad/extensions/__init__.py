"""Extensions: manifests, permissions and child processes (ADR 0006, issues #134, #135, #137).

`manifest` and `package` validate a package before it is installed (#135); `runtime` builds the Deno
command of an extension, `rpc` speaks JSON-RPC with it, and `manager` installs, starts, stops and
removes extensions while the daemon runs (#137). See docs/daemon/extension-runtime.md.
"""

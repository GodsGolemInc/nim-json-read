## JR-4: readJson builds with --os:standalone on wasm32 (no try/except there). Compiled, not run
## (`nimble test`).
import nim_json_read

proc ok*(text: cstring): bool {.exportc.} =
  readJson($text).ok

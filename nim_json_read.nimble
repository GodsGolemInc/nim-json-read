# Package
version       = "0.1.0"
author        = "Gods & Golem, Inc."
description   = "Read untrusted JSON text the same way natively and under nim js: a size limit, and a reason instead of an exception when the text is not JSON"
license       = "Apache-2.0"
srcDir        = "src"

requires "nim >= 2.0.0"

task test, "Run the external-spec tests natively and with nim js (node)":
  exec "nim c -r -d:release --hints:off tests/external/test_json_read.nim"
  exec "nim js -r -d:release -d:nodejs --hints:off tests/external/test_json_read.nim"
  exec "nim c -r -d:release --hints:off tests/external/test_json_fields.nim"
  exec "nim js -r -d:release -d:nodejs --hints:off tests/external/test_json_fields.nim"
  # JR-2: deep nesting must be refused, not crash, in a debug build too (call depth limit 2000)
  exec "nim c -r --hints:off tests/external/test_json_read_debug.nim"
  # JR-4: the reader without exceptions, natively and under node, against the same tests
  exec "nim c -r -d:release -d:jsonReadPlain --hints:off tests/external/test_json_read.nim"
  exec "nim js -r -d:release -d:nodejs -d:jsonReadPlain --hints:off -o:tests/external/test_json_read_plain.js tests/external/test_json_read.nim"
  # JR-4: it builds where there is no OS and no exceptions (wasm32, --os:standalone)
  exec "nim c --compileOnly --hints:off --os:standalone --cpu:wasm32 --mm:arc --threads:off -d:useMalloc --panics:on --noMain --nimcache:nimcache/standalone tests/standalone/use_read.nim"

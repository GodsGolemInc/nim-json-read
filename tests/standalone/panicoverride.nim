## panicoverride.nim
## --os:standalone で組む確かめ (tests/standalone) の、panic の受け口 (--os:standalone が求める)。
## 止まったことが分かるよう、trap する (wasm32 では unreachable)。
proc rawoutput(s: string) = discard
proc panic(s: string) {.noreturn.} =
  {.emit: "__builtin_trap();".}
  while true: discard

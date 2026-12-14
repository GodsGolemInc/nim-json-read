## JR-2: 深い入れ子は、debug ビルド (呼び出し深さの上限 2000) でも致命的な落ち方をせず、理由つきで断る。
## nimble の test は -d:release で走らせるので、この試験だけ debug (-d:release なし) で走らせる。
import std/[unittest, strutils]
import nim_json_read

suite "JR-2 深い入れ子 (debug ビルド)":
  test "Given 100000 段の入れ子 When 読む Then 呼び出し深さの上限に届かず、理由つきで断る":
    let r = readJson("[".repeat(100_000) & "]".repeat(100_000), 1_000_000)
    check not r.ok
    check r.reason.startsWith("not JSON")
  test "Given StrictMaxDepth ちょうどの入れ子 When 読む Then 読む":
    check readJson("[".repeat(StrictMaxDepth) & "]".repeat(StrictMaxDepth), 1_000_000).ok
  test "Given StrictMaxDepth ちょうどの入れ子の鍵つきの値 When 読む Then 読む":
    check readJson("{\"a\":".repeat(StrictMaxDepth) & "1" & "}".repeat(StrictMaxDepth), 1_000_000).ok

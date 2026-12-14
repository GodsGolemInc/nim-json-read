## 外部仕様テスト (E)。規則 JR-1..JR-4。ネイティブと node で同じものを走らせ、
## -d:jsonReadPlain で例外を使わない読み手 (JR-4) でも走らせる。
import std/[unittest, json, strutils]
import nim_json_read


when not defined(js):
  proc readSafely(text: string): JsonRead {.gcsafe.} =
    ## GC に対して安全と示した手続きから読めること (loquat の単位や、スレッドの手続きから使う)。
    ## 読み手が GC に対して安全でなければ、ここでコンパイルが止まる。JS の組は対象外 (例外の文を JS の
    ## 大域から読むので、もとから安全ではない)
    readJson(text)

suite "JR-1 大きさの上限":
  test "Given 上限を越える文字列 When 読む Then 読まずに理由つきで断る":
    let r = readJson("[" & "1,".repeat(100) & "1]", maxBytes = 50)
    check not r.ok
    check "longer than 50" in r.reason
  test "Given 上限ちょうどの文字列 When 読む Then 読む":
    check readJson("[1]", maxBytes = 3).ok

suite "JR-2 壊れた JSON":
  test "Given 壊れた JSON When 読む Then 例外を出さず、理由つきで断る":
    for t in ["{", "", "[1,", "{\"a\": }", "nul"]:
      let r = readJson(t)
      check not r.ok
      check r.reason.startsWith("not JSON")

suite "JR-2 RFC 8259 の外の書き方":
  # どの読み手 (ネイティブ・JS・例外を使わない読み手) でも同じに断る。読み分けると、ネイティブで通した入力が
  # ブラウザで落ちる (L-0014)。受け入れる集合は plain の文法が決める。
  const outsideRfc = [
    "[1,]", "{\"a\":1,}", "[,1]", "[1,,2]", "{,}", "[,]",          # 末尾・余分な ,
    "/* c */ 1", "// c\n1", "[1] // x",                            # 注釈
    "NaN", "Infinity", "-Infinity", "[NaN]",                       # 数でない数
    "01", "-01", "00", "+1", ".5", "1.", "1.e3", "1e", "1e+", "-", # 数の形
    "'a'", "{'a':1}", "{a:1}",                                     # 引用符・鍵
    "\"a\tb\"", "\"a\nb\"", "\"\\q\"", "\"\\'\"",                  # 文字列の中
    "\"\\ud800\"", "\"\\udc00\"",                                  # 対の無い代理
    "\xEF\xBB\xBF1", "\x0C1", "\x0B1", "\xC2\xA01",                # BOM・空白でない空白
    "1\0", "[1]\0", "\0", "1 2", "[1] [2]"]                        # 後ろの余り
  test "Given RFC 8259 の外の書き方 When 読む Then どの読み手でも理由つきで断る":
    for t in outsideRfc:
      checkpoint t
      let r = readJson(t)
      check not r.ok
      check r.reason.startsWith("not JSON")
  test "Given RFC 8259 の内の書き方 When 読む Then 読む":
    for t in ["[1]", "{\"a\":[1,{\"b\":null}]}", "-0", "1E5", "0.5e-3", "\"\"", " \t\r\n[ ] ", "{\"\":1}",
              "\"\\u00e9\\ud83d\\ude00\"", "\"\\/\""]:
      checkpoint t
      check readJson(t).ok
  when not defined(jsonReadPlain) and not defined(standalone):
    test "Given 入れ子が StrictMaxDepth を越える JSON When 読む Then どの読み手でも理由つきで断り、上限ちょうどは読む":
      check not readJson("[".repeat(StrictMaxDepth + 1) & "]".repeat(StrictMaxDepth + 1), 100_000).ok
      check readJson("[".repeat(StrictMaxDepth) & "]".repeat(StrictMaxDepth), 100_000).ok

when not defined(standalone):
  suite "JR-8 例外で知らせる読み手":
    test "Given 断る入力 When readJsonOrRaise Then JsonParsingError が上がり、理由は readJson と同じ文":
      for t in ["[1,]", "{", "", "nul", "/* c */ 1"]:
        checkpoint t
        let expected = readJson(t).reason
        var got = ""
        try:
          discard readJsonOrRaise(t)
        except JsonParsingError as e:
          got = e.msg
        check got.len > 0
        check got == expected
    test "Given 上限を越える文字列 When readJsonOrRaise Then JsonParsingError":
      var raised = false
      try:
        discard readJsonOrRaise("[" & "1,".repeat(100) & "1]", maxBytes = 50)
      except JsonParsingError as e:
        raised = true
        check "longer than 50" in e.msg
      check raised
    test "Given 通る入力 When readJsonOrRaise Then readJson と同じ木":
      let text = "{\"a\": [1, 2.5, \"x\", true, null]}"
      check readJsonOrRaise(text) == readJson(text).node

suite "JR-3 読めた JSON":
  test "Given 正しい JSON When 読む Then その木":
    let r = readJson("{\"a\": [1, 2.5, \"x\", true, null]}")
    check r.ok
    check r.node["a"][0].getInt == 1
    check r.node["a"][2].getStr == "x"
    check r.node["a"][4].kind == JNull
  test "Given 文字の逃がしと数 When 読む Then どの読み手でも同じ木":
    let r = readJson("""{"e": "\u00e9\ud83d\ude00\n", "i": -0, "f": 1e3, "g": -2.5E-1}""")
    check r.ok
    check r.node["e"].getStr == "\u00e9\u{1F600}\n"
    check r.node["i"].getInt == 0
    check r.node["f"].getFloat == 1000.0
    check r.node["g"].getFloat == -0.25

suite "JR-4 例外を使わない読み手":
  when defined(jsonReadPlain):
    test "Given RFC 8259 の外の書き方 When 読む Then 理由つきで断る":
      for t in ["[1,]", "{\"a\":1,}", "01", "[1] x", "\"\\ud800\"", "\"\\q\"", "\"a\tb\"", "/* c */ 1", "NaN", "1.", "-"]:
        checkpoint t
        let r = readJson(t)
        check not r.ok
        check r.reason.startsWith("not JSON")
    test "Given 入れ子が上限を越える JSON When 読む Then 理由つきで断り、上限ちょうどは読む":
      check not readJson("[".repeat(PlainMaxDepth + 1) & "]".repeat(PlainMaxDepth + 1)).ok
      check readJson("[".repeat(PlainMaxDepth) & "]".repeat(PlainMaxDepth)).ok
    test "Given 小数と指数の数 When 読む Then 速い道は正しく丸め、ほかは近い値":
      let r = readJson("[0.1, 1.5, -2.5E-1, 1e3, 0.000123, 1e22, 1e-22, 123456789.125, 1e400, -0.0, 0e5]")
      check r.ok
      check r.node[0].getFloat == 0.1
      check r.node[1].getFloat == 1.5
      check r.node[2].getFloat == -0.25
      check r.node[3].getFloat == 1000.0
      check r.node[4].getFloat == 0.000123
      check r.node[5].getFloat == 1e22
      check r.node[6].getFloat == 1e-22
      check r.node[7].getFloat == 123456789.125
      check r.node[8].getFloat == Inf
      check r.node[9].getFloat == 0.0
      check r.node[10].getFloat == 0.0
      let far = readJson("[1.7976931348623157e308, 2.2250738585072014e-308, 12345678901234567890123.5]")
      check far.ok
      check abs(far.node[0].getFloat / 1.7976931348623157e308 - 1.0) < 1e-14
      check abs(far.node[1].getFloat / 2.2250738585072014e-308 - 1.0) < 1e-14
      check abs(far.node[2].getFloat / 12345678901234567890123.5 - 1.0) < 1e-14
    when not defined(js):
      test "Given int64 の端と、それを越える整数 When 読む Then 端は整数、越えたものは浮動小数":
        let r = readJson("[9223372036854775807, -9223372036854775808, 9223372036854775808]")
        check r.ok
        check r.node[0].getBiggestInt == high(BiggestInt)
        check r.node[1].getBiggestInt == low(BiggestInt)
        check r.node[2].kind == JFloat
  else:
    test "Given 例外を使う読み手 When 確かめる Then この組では JR-4 の読み手を使っていない":
      skip()

when not defined(js):
  suite "JR-1 GC に対して安全":
    test "Given GC に対して安全と示した手続き When そこから読む Then 読める":
      let r = readSafely("[1, 2]")
      check r.ok
      check r.node.len == 2

suite "JR-9 数の綴りを保つ読み":
  test "Given rawNumbers When 数を含む JSON を読む Then 数は書かれた綴りの JString で、数でないものはそのまま":
    let r = readJson("""{"big": 12345678901234567890123, "f": 0.1000000000000000055511151231257827, "e": [1, -2.5e3, 0], "s": "7", "b": true, "n": null}""", rawNumbers = true)
    check r.ok
    check r.node["big"].kind == JString and r.node["big"].str == "12345678901234567890123"
    check r.node["f"].kind == JString and r.node["f"].str == "0.1000000000000000055511151231257827"
    check r.node["e"][0].str == "1" and r.node["e"][1].str == "-2.5e3" and r.node["e"][2].str == "0"
    check r.node["s"].kind == JString and r.node["s"].str == "7"
    check r.node["b"].getBool
    check r.node["n"].kind == JNull
  test "Given rawNumbers 無し When 読む Then 数は従来どおり JInt・JFloat":
    let r = readJson("[1, 2.5]")
    check r.ok and r.node[0].kind == JInt and r.node[1].kind == JFloat
  test "Given rawNumbers When RFC 8259 の外や壊れた JSON を読む Then 断る":
    for bad in ["[1,]", "[01]", "[NaN]", "{", "[1.]"]:
      let r = readJson(bad, rawNumbers = true)
      check not r.ok
      check r.reason.startsWith("not JSON")

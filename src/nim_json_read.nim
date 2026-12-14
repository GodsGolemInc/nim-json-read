## nim-json-read: 外から来た JSON の文字列を、ネイティブでも `nim js` でも同じに読み、読めなければ理由を返す（JR-1..JR-3）。
## nim js の parseJson は JSON.parse を使い、その SyntaxError は CatchableError にならない（外の例外）。
## JS では裸の except で受け、ネイティブと同じく理由として返す。握りつぶさない。
## OS の無い wasm32 (`--os:standalone`) では try/except を組めないので、例外を使わない読み手
## (`nim_json_read/plain`) で読む (JR-4)。`-d:jsonReadPlain` で、ほかの処理系でもそれを使う (試験のため)。
import std/json
import nim_json_read/plain

type
  JsonRead* = object
    ## `ok` のときだけ `node` を使う。`reason` は人が読む説明で、契約ではない。
    ok*: bool
    node*: JsonNode
    reason*: string

const
  DefaultMaxBytes* = 1_048_576   ## JR-1: 既定の上限 (1 MiB)
  StrictMaxDepth* = 512          ## JR-2: 入れ子の上限。ネイティブでも JS でも同じに断る。再帰の 1 段が 2 呼び出しで、
                                 ## debug ビルドの呼び出し深さの上限 (2000) に収まる値 (std/json の既定 1000 では収まらない)
  PlainMaxDepth* = 512           ## JR-4: 例外を使わない読み手の入れ子の上限

proc readJson*(text: string, maxBytes = DefaultMaxBytes, rawNumbers = false): JsonRead {.raises: [].} =
  ## JR-1: maxBytes を越える文字列は、読む前に断る（大きな入力で時間とメモリを使わない）。
  ## JR-2: 壊れた JSON は、ネイティブでも JS でも ok = false と理由で返す。
  ## JR-3: 読めた JSON は、その木をそのまま返す（型の検査は呼び手がする）。
  if text.len > maxBytes:
    return JsonRead(ok: false, reason: "the JSON text is longer than " & $maxBytes & " bytes")
  when defined(standalone) or defined(jsonReadPlain):
    let (node, why) = readPlain(text, PlainMaxDepth, rawNumbers)
    if node.isNil: JsonRead(ok: false, reason: "not JSON: " & why)
    else: JsonRead(ok: true, node: node)
  else:
    # JR-2: 何を JSON とするかは plain の文法 (RFC 8259) 1 つが決める。std/json の parseJson は末尾の ,・注釈・
    # 先頭の 0 などを通し、JS の JSON.parse は断るので、parseJson だけに任せるとネイティブと JS で読み分ける。
    # 木 (JR-3: 大きな整数や小数の扱いも) は従来どおり parseJson が作る。
    let (checked, why) = readPlain(text, StrictMaxDepth, rawNumbers)
    if checked.isNil:
      return JsonRead(ok: false, reason: "not JSON: " & why)
    if rawNumbers:
      # JR-9: 数の綴りを保つ木は、parseJson (JS では JSON.parse) にはできないので、確かめた読み手の木をそのまま返す
      return JsonRead(ok: true, node: checked)
    when defined(js):
      try:
        JsonRead(ok: true, node: parseJson(text))
      except:
        JsonRead(ok: false, reason: "not JSON: " & getCurrentExceptionMsg())
    else:
      try:
        JsonRead(ok: true, node: parseJson(text))
      except CatchableError as e:
        JsonRead(ok: false, reason: "not JSON: " & e.msg)

when not defined(standalone):
  proc readJsonOrRaise*(text: string, maxBytes = DefaultMaxBytes, rawNumbers = false): JsonNode {.raises: [JsonParsingError].} =
    ## JR-8: readJson と同じ読み方で、断るときは理由を JsonParsingError の文にして上げる。既存の except で
    ## JsonParsingError を受けている呼び手が、読み方を変えずに移るため (OS の無い wasm32 には例外が無いので無い)。
    let r = readJson(text, maxBytes, rawNumbers)
    if not r.ok:
      raise newException(JsonParsingError, r.reason)
    r.node

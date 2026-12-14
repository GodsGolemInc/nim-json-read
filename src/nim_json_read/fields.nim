## 読めた木から 1 つの欄を基の型で読む (JR-5..JR-7)。
## どれも、読めたら変数に入れて "" を返し、読めなければ変数に触れず理由を返す。理由は人が読む説明で、
## 契約ではない。値の範囲と意味を確かめるのは呼び手で、ここは型と、整数が収まる大きさだけを見る。
import std/json

proc readEnum*[T: enum](node: JsonNode, key: string, into: var T): string {.raises: [].} =
  ## JR-5: 文字列の欄を、同じ名前の enum の値として読む。
  let field = node{key}
  if field.isNil or field.kind != JString: return key & " must be a string"
  for candidate in T:
    if $candidate == field.getStr:
      into = candidate
      return ""
  key & " is not a known value"

proc readNumber*(node: JsonNode, key: string, into: var float): string {.raises: [].} =
  ## JR-6: 整数か小数の欄を float として読む。
  let field = node{key}
  if field.isNil or field.kind notin {JInt, JFloat}: return key & " must be a number"
  into = field.getFloat
  ""

proc readInteger*(node: JsonNode, key: string, into: var int, limit: Natural): string {.raises: [].} =
  ## JR-7: 整数の欄を読む。`-limit .. limit` の外は断る。
  let field = node{key}
  if field.isNil or field.kind != JInt: return key & " must be an integer"
  let big = field.getBiggestInt
  if big < -BiggestInt(limit) or big > BiggestInt(limit): return key & " is out of range"
  into = int(big)
  ""

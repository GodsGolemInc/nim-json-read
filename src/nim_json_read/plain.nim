## 例外を使わない JSON の読み手 (JR-4)。OS の無い wasm32 (`--os:standalone`: VM の WASM のアクター、
## ブラウザの WASM) では try/except を組めない (system が nimBorrowCurrentException を求める) ので、
## std/json の parseJson の代わりにこれで読む。木は std/json の JsonNode のまま返す。
##
## RFC 8259 の JSON だけを受ける (注釈、末尾のカンマ、NaN は断る)。
## Why not std/parsejson を例外なしに包む: 誤りを例外で知らせるので、包む所で try が要る

import std/json

{.push raises: [], gcsafe.}

type
  Reader = object
    text: string
    at: int
    depth: int
    maxDepth: int
    raw: bool   ## 数は綴りのまま JString で返す (rawNumbers)
    why: string

proc fail(r: var Reader, why: string) =
  if r.why.len == 0: r.why = why & " at byte " & $r.at

proc skipSpace(r: var Reader) =
  while r.at < r.text.len and r.text[r.at] in {' ', '\t', '\n', '\r'}: inc r.at

proc expectWord(r: var Reader, word: string): bool =
  if r.at + word.len <= r.text.len and r.text[r.at ..< r.at + word.len] == word:
    r.at += word.len
    return true
  r.fail("expected " & word)
  false

proc hexValue(c: char): int =
  case c
  of '0'..'9': ord(c) - ord('0')
  of 'a'..'f': ord(c) - ord('a') + 10
  of 'A'..'F': ord(c) - ord('A') + 10
  else: -1

proc hex4(r: var Reader): int =
  ## \u の後の 4 桁。読めなければ -1。
  if r.at + 4 > r.text.len:
    r.fail("a short \\u escape")
    return -1
  result = 0
  for i in 0 ..< 4:
    let v = hexValue(r.text[r.at + i])
    if v < 0:
      r.fail("a \\u escape that is not hexadecimal")
      return -1
    result = result * 16 + v
  r.at += 4

proc addUtf8(s: var string, cp: int) =
  if cp < 0x80:
    s.add char(cp)
  elif cp < 0x800:
    s.add char(0xC0 or (cp shr 6))
    s.add char(0x80 or (cp and 0x3F))
  elif cp < 0x10000:
    s.add char(0xE0 or (cp shr 12))
    s.add char(0x80 or ((cp shr 6) and 0x3F))
    s.add char(0x80 or (cp and 0x3F))
  else:
    s.add char(0xF0 or (cp shr 18))
    s.add char(0x80 or ((cp shr 12) and 0x3F))
    s.add char(0x80 or ((cp shr 6) and 0x3F))
    s.add char(0x80 or (cp and 0x3F))

proc readString(r: var Reader, into: var string): bool =
  ## `"` の位置から。閉じの `"` の後まで進む。
  inc r.at
  while r.at < r.text.len:
    let c = r.text[r.at]
    case c
    of '"':
      inc r.at
      return true
    of '\\':
      if r.at + 1 >= r.text.len:
        r.fail("an escape at the end")
        return false
      let e = r.text[r.at + 1]
      r.at += 2
      case e
      of '"': into.add '"'
      of '\\': into.add '\\'
      of '/': into.add '/'
      of 'b': into.add '\b'
      of 'f': into.add '\f'
      of 'n': into.add '\n'
      of 'r': into.add '\r'
      of 't': into.add '\t'
      of 'u':
        var cp = r.hex4()
        if cp < 0: return false
        if cp >= 0xD800 and cp <= 0xDBFF:
          # 上位の代理: 下位の代理が続かなければ断る
          if r.at + 2 > r.text.len or r.text[r.at] != '\\' or r.text[r.at + 1] != 'u':
            r.fail("a high surrogate without its low surrogate")
            return false
          r.at += 2
          let low = r.hex4()
          if low < 0: return false
          if low < 0xDC00 or low > 0xDFFF:
            r.fail("a high surrogate without its low surrogate")
            return false
          cp = 0x10000 + ((cp - 0xD800) shl 10) + (low - 0xDC00)
        elif cp >= 0xDC00 and cp <= 0xDFFF:
          r.fail("a low surrogate alone")
          return false
        into.addUtf8(cp)
      else:
        r.fail("an unknown escape")
        return false
    else:
      if ord(c) < 0x20:
        r.fail("a control character in a string")
        return false
      into.add c
      inc r.at
  r.fail("a string without its closing quote")
  false

const exactPowers = [1e0, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6, 1e7, 1e8, 1e9, 1e10, 1e11, 1e12, 1e13, 1e14,
                     1e15, 1e16, 1e17, 1e18, 1e19, 1e20, 1e21, 1e22]

proc decimalToFloat(lexeme: string): float =
  ## 字句の形を確かめ済みの JSON の数を浮動小数にする。
  ## Why not parseutils.parseFloat: C の strtod を呼び、wasm32 では WASI の時計（clock_time_get）を
  ## 求めて、VM のアクターに組めない。
  ## 正しく丸めるのは、有効数字が 2^53 以下で指数が ±22 以内のとき（Clinger の速い道）だけ。
  ## それ以外は 10 の冪を掛け割りした近似で、最後の桁がずれうる（ADR の限界）。
  var i = 0
  let negative = lexeme[0] == '-'
  if negative: inc i
  var mantissa = 0'u64
  var exp10 = 0
  var significant = 0
  var seenDot = false
  while i < lexeme.len and lexeme[i] notin {'e', 'E'}:
    let c = lexeme[i]
    if c == '.':
      seenDot = true
    else:
      let d = uint64(ord(c) - ord('0'))
      if mantissa == 0 and d == 0:
        if seenDot: dec exp10          # 先頭の 0 は有効数字に数えない
      elif significant < 19:
        mantissa = mantissa * 10 + d
        inc significant
        if seenDot: dec exp10
      elif not seenDot:
        inc exp10                      # 19 桁を越えた整数部の桁は、桁の数だけ数える
    inc i
  if i < lexeme.len:
    inc i
    var expNegative = false
    if lexeme[i] in {'+', '-'}:
      expNegative = lexeme[i] == '-'
      inc i
    var e = 0
    while i < lexeme.len:
      if e < 100_000: e = e * 10 + (ord(lexeme[i]) - ord('0'))
      inc i
    exp10 += (if expNegative: -e else: e)
  var f: float
  if mantissa == 0:
    f = 0.0
  elif mantissa <= (1'u64 shl 53) and exp10 >= -22 and exp10 <= 22:
    f = if exp10 >= 0: float(mantissa) * exactPowers[exp10] else: float(mantissa) / exactPowers[-exp10]
  elif exp10 > 400:
    f = Inf
  elif exp10 < -400:
    f = 0.0
  else:
    f = float(mantissa)
    var e = exp10
    while e >= 22:
      f *= 1e22
      e -= 22
    while e <= -22:
      f /= 1e22
      e += 22
    f = if e >= 0: f * exactPowers[e] else: f / exactPowers[-e]
  if negative: -f else: f

proc readNumber(r: var Reader): JsonNode =
  let start = r.at
  if r.at < r.text.len and r.text[r.at] == '-': inc r.at
  if r.at >= r.text.len or r.text[r.at] notin {'0'..'9'}:
    r.fail("a number without digits")
    return nil
  if r.text[r.at] == '0':
    inc r.at
    if r.at < r.text.len and r.text[r.at] in {'0'..'9'}:
      r.fail("a number with a leading zero")
      return nil
  else:
    while r.at < r.text.len and r.text[r.at] in {'0'..'9'}: inc r.at
  var isFloat = false
  if r.at < r.text.len and r.text[r.at] == '.':
    isFloat = true
    inc r.at
    if r.at >= r.text.len or r.text[r.at] notin {'0'..'9'}:
      r.fail("a fraction without digits")
      return nil
    while r.at < r.text.len and r.text[r.at] in {'0'..'9'}: inc r.at
  if r.at < r.text.len and r.text[r.at] in {'e', 'E'}:
    isFloat = true
    inc r.at
    if r.at < r.text.len and r.text[r.at] in {'+', '-'}: inc r.at
    if r.at >= r.text.len or r.text[r.at] notin {'0'..'9'}:
      r.fail("an exponent without digits")
      return nil
    while r.at < r.text.len and r.text[r.at] in {'0'..'9'}: inc r.at
  let lexeme = r.text[start ..< r.at]
  if r.raw: return newJString(lexeme)
  if not isFloat:
    # int64 に収まれば整数。収まらなければ浮動小数 (限界: std/json は桁のままの数にする)
    var n: BiggestInt = 0
    let negative = lexeme[0] == '-'
    var fits = true
    for c in lexeme:
      if c == '-': continue
      let d = BiggestInt(ord(c) - ord('0'))
      if negative:
        if n < (low(BiggestInt) + d) div 10: fits = false; break
        n = n * 10 - d
      else:
        if n > (high(BiggestInt) - d) div 10: fits = false; break
        n = n * 10 + d
    if fits: return newJInt(n)
  newJFloat(decimalToFloat(lexeme))

proc readValue(r: var Reader): JsonNode

proc readArray(r: var Reader): JsonNode =
  inc r.at
  result = newJArray()
  r.skipSpace()
  if r.at < r.text.len and r.text[r.at] == ']':
    inc r.at
    return
  while true:
    let v = r.readValue()
    if v.isNil: return nil
    result.add v
    r.skipSpace()
    if r.at >= r.text.len:
      r.fail("an array without its closing bracket")
      return nil
    case r.text[r.at]
    of ',':
      inc r.at
    of ']':
      inc r.at
      return
    else:
      r.fail("expected , or ]")
      return nil

proc readObject(r: var Reader): JsonNode =
  inc r.at
  result = newJObject()
  r.skipSpace()
  if r.at < r.text.len and r.text[r.at] == '}':
    inc r.at
    return
  while true:
    r.skipSpace()
    if r.at >= r.text.len or r.text[r.at] != '"':
      r.fail("expected a key")
      return nil
    var key = ""
    if not r.readString(key): return nil
    r.skipSpace()
    if r.at >= r.text.len or r.text[r.at] != ':':
      r.fail("expected :")
      return nil
    inc r.at
    let v = r.readValue()
    if v.isNil: return nil
    result[key] = v        # 同じ鍵は後のものが勝つ (std/json と同じ)
    r.skipSpace()
    if r.at >= r.text.len:
      r.fail("an object without its closing brace")
      return nil
    case r.text[r.at]
    of ',':
      inc r.at
    of '}':
      inc r.at
      return
    else:
      r.fail("expected , or }")
      return nil

proc readValue(r: var Reader): JsonNode =
  r.skipSpace()
  if r.at >= r.text.len:
    r.fail("the text ends before a value")
    return nil
  case r.text[r.at]
  of '{', '[':
    inc r.depth
    if r.depth > r.maxDepth:
      r.fail("nested deeper than " & $r.maxDepth)
      return nil
    result = if r.text[r.at] == '{': r.readObject() else: r.readArray()
    dec r.depth
  of '"':
    var s = ""
    if r.readString(s): result = newJString(s)
  of 't':
    if r.expectWord("true"): result = newJBool(true)
  of 'f':
    if r.expectWord("false"): result = newJBool(false)
  of 'n':
    if r.expectWord("null"): result = newJNull()
  of '-', '0'..'9':
    result = r.readNumber()
  else:
    r.fail("an unexpected character")

proc readPlain*(text: string, maxDepth: int, rawNumbers = false): tuple[node: JsonNode, why: string] {.raises: [].} =
  ## 1 つの JSON の値を読む。読めなければ node は nil で、why が理由。
  ## rawNumbers: 数 (整数も小数も) は、書かれた綴りのままの JString で返す (JR-9)。
  var r = Reader(text: text, maxDepth: maxDepth, raw: rawNumbers)
  let v = r.readValue()
  if v.isNil: return (nil, r.why)
  r.skipSpace()
  if r.at != r.text.len:
    r.fail("bytes after the value")
    return (nil, r.why)
  (v, "")

{.pop.}

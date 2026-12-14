## JR-5..JR-7: 木から 1 つの欄を基の型で読む (`nim_json_read/fields`)。
import std/[unittest, json]
import nim_json_read
import nim_json_read/fields

type Shape = enum round, spiky

proc tree(text: string): JsonNode =
  let r = readJson(text)
  doAssert r.ok, r.reason
  r.node

suite "JR-5 readEnum":
  test "Given a string that names a value of the enum When read Then the value is set and no reason is given":
    var s = round
    check readEnum(tree("""{"shape": "spiky"}"""), "shape", s) == ""
    check s == spiky

  test "Given a string that names no value When read Then a reason is given and the variable is untouched":
    var s = spiky
    check readEnum(tree("""{"shape": "square"}"""), "shape", s).len > 0
    check s == spiky

  test "Given a field that is absent or not a string When read Then a reason is given":
    var s = round
    check readEnum(tree("""{}"""), "shape", s).len > 0
    check readEnum(tree("""{"shape": 1}"""), "shape", s).len > 0

suite "JR-6 readNumber":
  test "Given an integer or a fraction When read Then it is the float and no reason is given":
    var v = 0.0
    check readNumber(tree("""{"x": 3}"""), "x", v) == ""
    check v == 3.0
    check readNumber(tree("""{"x": 0.5}"""), "x", v) == ""
    check v == 0.5

  test "Given a field that is absent or not a number When read Then a reason is given and the variable is untouched":
    var v = 7.0
    check readNumber(tree("""{}"""), "x", v).len > 0
    check readNumber(tree("""{"x": "3"}"""), "x", v).len > 0
    check v == 7.0

suite "JR-7 readInteger":
  test "Given an integer within the limit When read Then it is set and no reason is given":
    var v = 0
    check readInteger(tree("""{"n": -1000}"""), "n", v, 1000) == ""
    check v == -1000
    check readInteger(tree("""{"n": 1000}"""), "n", v, 1000) == ""
    check v == 1000

  test "Given an integer past the limit on either side When read Then a reason is given and the variable is untouched":
    var v = 5
    check readInteger(tree("""{"n": 1001}"""), "n", v, 1000).len > 0
    check readInteger(tree("""{"n": -1001}"""), "n", v, 1000).len > 0
    check v == 5

  test "Given a fraction, a string or no field When read Then a reason is given":
    var v = 5
    check readInteger(tree("""{"n": 1.5}"""), "n", v, 1000).len > 0
    check readInteger(tree("""{"n": "1"}"""), "n", v, 1000).len > 0
    check readInteger(tree("""{}"""), "n", v, 1000).len > 0
    check v == 5

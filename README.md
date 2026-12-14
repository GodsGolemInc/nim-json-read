# nim-json-read

外から来た JSON の文字列を、ネイティブでも `nim js` でも同じに読む。大きさの上限を越える文字列と壊れた JSON は、例外ではなく理由で返す。

```nim
let r = readJson(text)
if not r.ok: echo r.reason
```

OS の無い wasm32（`--os:standalone`）では、例外を使わない読み手で読む（JR-4）。

Apache-2.0

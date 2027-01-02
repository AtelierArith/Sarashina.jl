# 画像について質問する

作業ディレクトリに PNG 画像 `sample.png` を用意します。例えば 512 × 512 ピクセルの写真を使えます。
`image_part` はファイルを読み込み、Base64 の data URL に変換します。

```julia
using Sarashina
parts = [(type = "text", text = "この画像を一文で説明して。"),
         image_part("sample.png")]
messages = [(role = "user", content = parts)]
r = chat(Client(), messages; model = MODELS.nano_thinking, reasoning_effort = "low")
println(content(r))
```

[画像入力の仕様](https://docs.sarashina.ai/api-reference/chat-completions)では、
PNG または JPEG を 1 リクエストに 1 枚まで指定できます。総画素数は 50,176〜2,304,000、
縦横比は 1/200〜200 です。画像のバイト列も渡せます。

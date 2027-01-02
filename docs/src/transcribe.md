# 音声を文字に起こす

次の例はサンプル音声を合成してから文字に起こすので、音声ファイルの準備は不要です。

```julia
using Sarashina
c = Client()
wav = speak(c, "更級日記を読みます。")
text = transcribe(c, wav; keywords = ["更級日記"], keyword_readings = ["サラシナニッキ"])
println(text)
```

`wav` には WAV ファイルのパスも渡せます。0.1〜60 秒の音声を使ってください。
クライアントが必要に応じて 16 kHz・16 bit・モノラルに変換します。
読みは各キーワードと同じ順に全角カタカナで指定します。最大 200 語、各 1〜64 文字です。

# 音声を合成して保存する

```julia
using Sarashina
path = speak(Client(), "こんにちは。今日は晴れです。";
             voice = "ja_f_2", speed = 1.1, path = "hello.wav")
println(filesize(path), " bytes")
```

`path` を省くとバイト列が返ります。入力は 2〜700 文字、速度は 0.25〜4.0 倍です。
音声は `ja_f_1`、`ja_f_2`、`ja_m_1` から選べます。

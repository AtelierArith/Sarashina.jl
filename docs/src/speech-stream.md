# 音声を受信しながら保存する

## SSE で使用量も受け取る

```julia
using Sarashina
usage = open("stream.wav", "w") do io
    speak_stream(Client(), "こんにちは。音声を順番に保存します。") do bytes
        write(io, bytes)
    end
end
println(usage)
```

各チャンクは Base64 デコード済みです。完了イベントを受け取る前に接続が終了すると例外が発生します。

## 生音声を受け取る

```julia
using Sarashina
open("stream.pcm", "w") do io
    speak_stream(Client(), "こんにちは。"; stream_format = "audio", response_format = "pcm") do bytes
        write(io, bytes)
    end
end
```

どちらの方式も WAV と PCM に対応し、自動再試行はしません。
生音声では使用量は返りません。失敗時には書きかけのファイルが残ることがあります。

# 生成中のテキストを表示する

`chat_stream` は受信したチャンクごとに関数を呼び、最後に本文全体を返します。
使用量だけを含むチャンクでは `choices` が空です。

```julia
using Sarashina
answer = chat_stream(Client(), "春の俳句を一句。"; model = MODELS.nano) do chunk
    for choice in get(chunk, "choices", [])
        text = get(choice["delta"], "content", nothing)
        isnothing(text) || print(text)
    end
end
println()
println(length(answer), " 文字")
```

応答の重複を避けるため、ストリーミング中は自動再試行しません。

# チャットと会話履歴

既定の思考モデルに質問します。2 回目のリクエストには最初の質問と応答を含めます。
応答のメッセージをそのまま渡すと、返された `reasoning` も引き継げます。

```julia
using Sarashina
c = Client()
first_question = Dict("role" => "user", "content" => "17 × 23 は？")
r = chat(c, [first_question]; reasoning_effort = "low")
println(content(r))
history = [first_question, r["choices"][1]["message"],
           Dict("role" => "user", "content" => "その答えを2倍して。")]
println(content(chat(c, history)))
```

`reasoning_effort` は思考モデルで `"low"`、`"medium"`、`"high"` から選びます。
`max_completion_tokens` の上限は思考モデルで 32,768、ほかは 8,000 です。
思考に使うトークンも含みます。

# 構造化出力とツール呼び出し

## JSON で受け取る

```julia
using Sarashina
using JSON
r = chat(Client(), "東京の国名を country キーの JSON オブジェクトで返して。";
         response_format = (type = "json_object",))
println(JSON.parse(content(r))["country"])
```

## 関数の引数を取り出す

関数の定義を渡し、モデルが提案した引数を表示します。外部サービスの呼び出しは行いません。

```julia
using Sarashina
using JSON
params = (type = "object", properties = (city = (type = "string",),), required = ["city"])
tool = Dict("type" => "function",
            "function" => (name = "weather", description = "都市の天気を調べる", parameters = params))
r = chat(Client(), "東京の天気は？"; tools = [tool], tool_choice = "required")
for call in r["choices"][1]["message"]["tool_calls"]
    fn = call["function"]
    println(fn["name"], " ", JSON.parse(fn["arguments"])["city"])
end
```

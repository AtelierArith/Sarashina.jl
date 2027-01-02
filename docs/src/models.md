# モデル一覧とエラー処理

```julia
using Sarashina
c = Client(max_retries = 2, read_idle_timeout = 60)
try
    println.(list_models(c))
catch err
    err isa SarashinaError || rethrow()
    println("HTTP ", err.status, " ", err.message)
end
```

`list_models` は API に問い合わせます。翻訳専用モデルはこの応答に含まれません。
パッケージに登録した全モデルはオフラインでも確認できます。

```jldoctest
julia> using Sarashina

julia> length(MODELS)
10

julia> MODELS.nano_thinking
"sarashina3.2v-nano-thinking"
```

通常のリクエストは HTTP 429 で `Retry-After` に従って待機し、
500、502、503、504 では待ち時間を倍にしながら再試行します。
[レート制限](https://docs.sarashina.ai/rate-limits)はモデルごとに異なります。

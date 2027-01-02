# Sarashina.jl

[Sarashina API](https://docs.sarashina.ai/) を Julia から呼び出す非公式クライアントです。
各ページのコード例は、セットアップ後にそれぞれ単独で実行できます。

## セットアップ

リポジトリを取得し、そのディレクトリで Julia を起動します。

```sh
git clone https://github.com/AtelierArith/Sarashina.jl.git
cd Sarashina.jl
julia --project=. -e 'using Pkg; Pkg.instantiate()'
julia --project=.
```

[API キーを発行](https://chat.sarashina.ai/dashboard/api-keys)し、環境変数
`SARASHINA_API_KEY` または作業ディレクトリの `.env` に設定してください。
`.env` は Git に登録しないでください。各例を実行すると、入力した内容が API に送られます。

## 最初のリクエスト

```julia
using Sarashina
println(content(chat(Client(), "更級日記の作者を教えてください。")))
```

## 目的から探す

```@contents
Pages = ["chat.md", "stream.md", "vision.md", "tools.md", "guard.md", "embed.md",
         "rerank.md", "translate.md", "transcribe.md", "speak.md", "speech-stream.md",
         "models.md", "api.md"]
Depth = 1
```

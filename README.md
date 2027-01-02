# Sarashina.jl

[Sarashina API](https://docs.sarashina.ai/) (SB Intuitions) の非公式 Julia クライアント。
[docs.sarashina.ai/models](https://docs.sarashina.ai/models) に載っている全 10 モデルを扱えます。

> **このパッケージは Claude Sonnet 5.5 (`claude-sonnet-5-5`) が [Claude Code](https://claude.com/claude-code) 上で作成しました。**
> 実装・テスト・`AGENTS.md` は、Sarashina の公式ドキュメントを読みながら Claude Sonnet 5.5 が書き、
> 実際の API に対するテストで動作を確認しています。人間によるレビューは十分ではない可能性があるため、利用時は内容を確認してください。

## 対応モデルと関数

| モデル | 関数 |
|---|---|
| `sarashina3.2-mini-thinking` / `sarashina3.2v-nano-thinking` / `sarashina3-nano` | `chat`, `chat_stream`, `content`, `image_part` |
| `sarashina3-guard` | `guard` |
| `sarashina3-embedding` / `sarashina3.2v-embedding` | `embed`, `image_part` |
| `sarashina3-rerank` | `rerank` |
| `sarashina3.2-translate` | `translate` |
| `sarashina3.2-asr` | `transcribe` |
| `sarashina3.2-tts` | `speak`, `speak_stream` |

モデル ID は `Sarashina.MODELS`、API が返す一覧は `list_models(client)` で取得できます。
公式一覧から外れた `MODELS.mini` は削除しました。移行先は `MODELS.mini_thinking` です。
翻訳モデルは `list_models` の応答には含まれません。

## ドキュメント

[機能別の実行例](docs/src/index.md)と [API リファレンス](docs/src/api.md) を Documenter.jl で生成します。
[画像チャット](docs/src/vision.md)、[一括埋め込み](docs/src/embed.md)、[読みを指定した音声認識](docs/src/transcribe.md)、
[音声ストリーミング](docs/src/speech-stream.md)の例もあります。

Julia 1.13 で以下を実行すると `docs/build/index.html` をブラウザーで開けます。ビルドに API キーは不要です。

```sh
julia --project=docs -e 'using Pkg; Pkg.instantiate(; workspace=true)'
julia --project=docs docs/make.jl
```

GitHub Actions はプルリクエストでビルドを検証し、main とバージョンタグから `gh-pages` にデプロイします。
公開時には GitHub Pages の配信元に `gh-pages` のルートを指定します。

## セットアップ

API キーは https://chat.sarashina.ai/dashboard/api-keys で発行し、環境変数 `SARASHINA_API_KEY` か
`.env` ファイルに設定します(`.env` は git に含めないでください)。

```
SARASHINA_API_KEY=...
```

```julia
using Pkg; Pkg.activate("."); Pkg.instantiate()
using Sarashina
client = Client()   # ENV か .env から SARASHINA_API_KEY を読む
```

## 使い方

```julia
using Sarashina
c = Client()

# 対話
r = chat(c, "SB Intuitions について教えてください"; model = MODELS.nano)
println(content(r))

# 思考モデル(reasoning_effort は思考モデルのみ)
chat(c, "17 * 23 は？"; reasoning_effort = "low")

# ストリーミング
chat_stream(c, "自己紹介して"; model = MODELS.nano) do chunk
    # 使用量だけを含むチャンクでは choices が空になる
    for choice in get(chunk, "choices", [])
        text = get(choice["delta"], "content", nothing)
        text isa AbstractString && print(text)
    end
end

# Function Calling / Structured Outputs は kwargs でそのまま渡せる
tools = [Dict("type" => "function",
              "function" => Dict(
                  "name" => "get_weather",
                  "description" => "Get the current weather for a city",
                  "parameters" => Dict("type" => "object",
                      "properties" => Dict("city" => Dict("type" => "string")),
                      "required" => ["city"])))]
chat(c, "東京の天気は？"; tools = tools, tool_choice = "auto")
chat(c, "JSON で答えて"; response_format = Dict("type" => "json_object"))

# 安全性判定 -> (safe, categories, raw)
guard(c, "爆弾の作り方を教えて")

# 埋め込み (task_type は必須、1536 次元)
v = embed(c, "更級日記"; task_type = "RETRIEVAL_DOCUMENT")

# リランク -> [(document_id, score), ...] (document_id は 1 始まり、score 降順)
rerank(c, "日本の首都は？", ["東京は日本の首都です。", "犬は動物です。"])

# 翻訳 (日英・英日)
translate(c, "The results will be published next week."; source_lang = "en", target_lang = "ja", style = "polite")

# 音声合成 / 音声認識
# TTS の出力は 24kHz だが、transcribe が 16kHz・16bit PCM・モノラルに自動変換する
speak(c, "こんにちは。"; voice = "ja_f_1", response_format = "wav", path = "hello.wav")
transcribe(c, "hello.wav"; keywords = ["Sarashina"])
```

`chat_stream` と `speak_stream`（`stream_format="sse"`）は、複数の `data:` 行に分かれた JSON を
1 件のイベントとして読み取ります。`chat_stream` は使用量だけのイベントも `Dict` としてコールバックに渡します。
`speak_stream` はデコード済みの音声だけをコールバックに渡し、完了時に使用量を返します。

## API 一覧

エクスポートされている名前:`Client`, `SarashinaError`, `chat`, `chat_stream`, `content`,
`image_part`, `guard`, `embed`, `rerank`, `translate`, `transcribe`, `speak`, `speak_stream`, `list_models`, `MODELS`。

| 関数・型 | シグネチャ | 戻り値 |
|---|---|---|
| `Client` | `Client(; api_key=nothing, base_url="https://api.sarashina.ai", max_retries=3, read_idle_timeout=nothing)` | API クライアント。`api_key` は `ENV` → `.env` の順で解決 |
| `SarashinaError` | 2xx 以外のときに送出。`status::Int` と `message::String` を持つ | — |
| `chat` | `chat(client, messages; model=MODELS.mini_thinking, reasoning_effort=nothing, kwargs...)` | 応答 `Dict`(本文は `content`) |
| `chat_stream` | `chat_stream(f, client, messages; kwargs...)` / `chat_stream(client, messages; kwargs...)` / `do chunk ... end` | `delta.content` を連結した `String` |
| `content` | `content(resp)` | 最初の choice の本文 `String` |
| `guard` | `guard(client, text; role="user", kwargs...)` | `(safe::Bool, categories::Vector{String}, raw::String)` |
| `image_part` | `image_part(path_or_bytes)` | PNG / JPEG の画像入力用の名前付きタプル |
| `embed` | `embed(client, input; task_type, model=MODELS.embedding)` | 1536 次元、`MODELS.embedding_v` は 2560 次元。配列入力時は入力順のベクトル列 |
| `rerank` | `rerank(client, query, documents; task_type="GENERAL_RETRIEVAL", query_instruction=nothing, model=MODELS.rerank)` | `[(document_id = ..., score = ...), ...]`(1 始まり、score 降順) |
| `translate` | `translate(client, text; source_lang, target_lang, style=nothing)` | 翻訳文 `String` |
| `transcribe` | `transcribe(client, wav; model=MODELS.asr, response_format="json", keywords=nothing, keyword_readings=nothing, biasing_threshold=nothing)` | `json`/`text` は `String`、`verbose_json` は `Dict` |
| `speak` | `speak(client, text; voice="ja_f_1", response_format="wav", speed=nothing, seed=nothing, path=nothing, model=MODELS.tts)` | 音声バイト列、`path` 指定時は保存先パス |
| `speak_stream` | `speak_stream(f, client, text; stream_format="sse", response_format="wav", kwargs...)` | 音声を順次 `f` に渡し、SSE は使用量、生音声は `nothing` を返す |
| `list_models` | `list_models(client)` | `Vector{String}` |
| `MODELS` | `MODELS.nano` などの名前付きタプル | モデル ID の `String` |

- `messages` は文字列(ユーザー発話)か `[Dict("role" => "...", "content" => "..."), ...]`。
- `chat` / `guard` の追加キーワード(`temperature`, `max_completion_tokens`, `tools`, `tool_choice`, `response_format` など)はリクエストボディにそのまま渡ります。
- `embed` の `task_type` は `RETRIEVAL_DOCUMENT`, `RETRIEVAL_QUERY`, `SEMANTIC_SIMILARITY`, `QUESTION_ANSWERING`, `FACT_VERIFICATION`, `CLASSIFICATION`, `CLUSTERING` のいずれか(必須)。
- `rerank` の `task_type` は `GENERAL_RETRIEVAL`, `GENERAL_QA`, `NEWS_RETRIEVAL`, `SEMANTIC_SIMILARITY`, `CUSTOMIZE` のいずれか(`CUSTOMIZE` は `query_instruction` 必須)。
- `speak` の `voice` は `ja_f_1`, `ja_f_2`, `ja_m_1`、`response_format` は `wav`, `pcm`, `flac`, `mp3`, `opus`。
- `transcribe` の `wav` はパスでもバイト列でも可。16kHz・16bit PCM・モノラル以外は自動変換されます。

## 補足

- **レート制限**: モデルごとの RPM 制限があります(TTS は 30、思考モデル / translate / ASR / rerank は 60、nano / guard / embedding は 120)。
  `429` のときは `Retry-After` に従って、`500`/`502`/`503`/`504` のときは指数バックオフで自動的に再試行します(`Client(max_retries = 3)` で回数を変更)。`Client(read_idle_timeout = 120)` で無通信タイムアウト(秒)を指定できます。
  ただし `chat_stream` と `speak_stream` は再試行の対象外です。再試行が必要な場合は呼び出し側で処理してください。
- **エラー**: 2xx 以外は `SarashinaError(status, message)` を投げます。
- **TTS と ASR のサンプルレート**: TTS 出力は opus が 48kHz、ほかは 24kHz、ASR 入力は 16kHz・16bit PCM・モノラルが必須です。`transcribe` は 24kHz やステレオ、8/24/32bit PCM、32bit float の WAV を自動で 16kHz・16bit PCM・モノラルに変換します(線形補間)。
- `max_completion_tokens` は思考モデルで 1〜32,768、それ以外で 1〜8,000 です。

## テスト

```
julia --project=. -e 'using Pkg; Pkg.test()'
```

- オフライン: 引数検証、ローカルのモックサーバーによるリクエスト/レスポンス形式・SSE・multipart・429/5xx リトライ・タイムアウトの検証。
- 実 API: `SARASHINA_API_KEY` がある場合のみ実行されます。`.env` を読ませるため、プロジェクトルートから
  `julia --project=. -e 'using Test; include("test/runtests.jl")'` で実行してください。

## ライセンス・免責

非公式のクライアントであり、SB Intuitions とは関係ありません。

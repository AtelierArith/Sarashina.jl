# テキストと画像の埋め込み

## テキストを 1 件変換する

```julia
using Sarashina
v = embed(Client(), "更級日記の作者は？"; task_type = "RETRIEVAL_QUERY")
println(length(v))  # 1536
```

## テキストと画像を一括で変換する

[画像入力](vision.md)と同じ要件の `sample.png` を用意します。
検索対象の文書と画像を同じモデルで変換します。

```julia
using Sarashina
item = (content = [image_part("sample.png"), (type = "text", text = "表紙")],)
vectors = embed(Client(), ["更級日記の解説", item];
                model = MODELS.embedding_v, task_type = "RETRIEVAL_DOCUMENT")
println(length.(vectors))  # [2560, 2560]
```

配列を渡すと入力順にベクトルが返ります。1 回に 1〜64 件、各入力は画像 1 枚まで、
画像とテキストの合計で各 8,000 トークンまでです。全画像の合計は 18,432,000 画素、
リクエスト全体は 8 MiB までです。[Embeddings 仕様](https://docs.sarashina.ai/api-reference/embeddings)

# 検索結果を並べ替える

```julia
using Sarashina
docs = ["枕草子は随筆です。", "更級日記の作者は菅原孝標女です。"]
for hit in rerank(Client(), "更級日記を書いたのは誰？", docs)
    println(hit.score, " ", docs[hit.document_id])
end
```

文書は 1〜20 件指定できます。結果はスコアの高い順です。
`document_id` は Julia の配列を直接引けるように 1 から始まります。

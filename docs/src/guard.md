# テキストの安全性を判定する

```julia
using Sarashina
result = guard(Client(), "図書館の開館時間を教えてください。")
println(result.safe)
println(result.categories)
```

`safe` は判定結果を表す真偽値です。有害と判定されると `categories` に分類コードが入ります。
元の応答は `result.raw` で確認できます。

# 日英・英日翻訳

```julia
using Sarashina
c = Client()
en = translate(c, "次の電車は何時ですか？"; source_lang = "ja", target_lang = "en")
println(en)
println(translate(c, en; source_lang = "en", target_lang = "ja", style = "polite"))
```

1 回に 5,000 文字まで翻訳できます。日本語訳では `style` に `"auto"`、`"plain"`、`"polite"` を指定できます。

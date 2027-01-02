using Documenter, Sarashina

makedocs(;
    sitename = "Sarashina.jl",
    modules = [Sarashina],
    checkdocs = :exports,
    format = Documenter.HTML(edit_link = "main", prettyurls = get(ENV, "CI", "") == "true"),
    pages = [
        "はじめに" => "index.md",
        "対話と判定" => ["chat.md", "stream.md", "vision.md", "tools.md", "guard.md"],
        "検索と翻訳" => ["embed.md", "rerank.md", "translate.md"],
        "音声" => ["transcribe.md", "speak.md", "speech-stream.md"],
        "設定とモデル" => "models.md",
        "API リファレンス" => "api.md",
    ],
)

if get(ENV, "GITHUB_ACTIONS", "") == "true"
    deploydocs(repo = "github.com/AtelierArith/Sarashina.jl.git", devbranch = "main")
end

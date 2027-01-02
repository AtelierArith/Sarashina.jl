# Exercise each standalone example in a fresh module with only Client redirected.
function example_response(req)
    path = req.target
    path == "/v1/models" && return json_response((data = [(id = MODELS.nano,)],))
    path == "/v1/audio/transcriptions" && return json_response((text = "更級日記",))
    p = JSON.parse(String(copy(req.body)))
    if path == "/v1/chat/completions"
        if get(p, "stream", false)
            delta = JSON.json((choices = [(delta = (content = "春",),)],))
            return HTTP.Response(200, "data: $delta\n\ndata: [DONE]\n\n")
        end
        msg = Dict{String,Any}("role" => "assistant", "content" => "安全")
        if haskey(p, "response_format")
            msg["content"] = JSON.json((country = "日本",))
        elseif haskey(p, "tools")
            fn = (name = "weather", arguments = JSON.json((city = "東京",)))
            msg["tool_calls"] = [Dict("function" => fn)]
        end
        return json_response((choices = [(message = msg,)],))
    elseif path == "/v1/embeddings"
        n = p["input"] isa AbstractVector ? length(p["input"]) : 1
        dim = p["model"] == MODELS.embedding ? 1536 : 2560
        return json_response((data = [(index = i-1, embedding = zeros(dim)) for i in 1:n],))
    elseif path == "/v1/rerank"
        return json_response((data = [(result = [(document_id = 1, score = 0.9)],)],))
    elseif path == "/v1/translate"
        return json_response((translated_text = "Next train",))
    elseif path == "/v1/audio/speech"
        if get(p, "stream_format", "") == "sse"
            delta = JSON.json((type = "speech.audio.delta", audio = "AQI="))
            done = JSON.json((type = "speech.audio.done", usage = (total_tokens = 2,)))
            return HTTP.Response(200, "data: $delta\n\ndata: $done\n\n")
        end
        return HTTP.Response(200, make_pcm16_wav(24000))
    end
    return HTTP.Response(404)
end

@testset "documentation examples" begin
    src = joinpath(@__DIR__, "..", "docs", "src")
    for file in readdir(src; join = true)
        endswith(file, ".md") || continue
        for block in eachmatch(r"```julia\n(.*?)\n```"s, read(file, String))
            @testset "$(basename(file)) at byte $(block.offset)" begin
                with_mock(example_response) do
                    mktempdir() do dir
                        cd(dir) do
                            write("sample.png", UInt8[0x89, 0x50, 0x4e, 0x47, 13, 10, 26, 10])
                            setup = """
                            Client(; kwargs...) = Sarashina.Client(; api_key="dummy",
                                base_url="$(client.base_url)", kwargs...)
                            """
                            redirect_stdout(devnull) do
                                Base.include_string(Module(), setup * block.captures[1], file)
                            end
                            @test !isempty(REQUESTS)
                        end
                    end
                end
            end
        end
    end
end

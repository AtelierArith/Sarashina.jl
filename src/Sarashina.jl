module Sarashina

using Base64
using Unicode
using DotEnv
using HTTP
using JSON

export Client, SarashinaError
export chat, chat_stream, content, guard, embed, rerank, translate, transcribe, speak, list_models
export MODELS, image_part, speak_stream

# ---------------------------------------------------------------------------
# Models (https://docs.sarashina.ai/models)
# ---------------------------------------------------------------------------

"""
Model IDs offered by Sarashina API, keyed by a short symbol.
"""
const MODELS = (
    mini_thinking = "sarashina3.2-mini-thinking",
    nano_thinking = "sarashina3.2v-nano-thinking",
    nano = "sarashina3-nano",
    guard = "sarashina3-guard",
    embedding = "sarashina3-embedding",
    embedding_v = "sarashina3.2v-embedding",
    rerank = "sarashina3-rerank",
    translate = "sarashina3.2-translate",
    asr = "sarashina3.2-asr",
    tts = "sarashina3.2-tts",
)

const DEFAULT_BASE_URL = "https://api.sarashina.ai"
const EMBEDDING_TASK_TYPES = (
    "RETRIEVAL_DOCUMENT", "RETRIEVAL_QUERY", "SEMANTIC_SIMILARITY",
    "QUESTION_ANSWERING", "FACT_VERIFICATION", "CLASSIFICATION", "CLUSTERING",
)
const RERANK_TASK_TYPES = (
    "GENERAL_RETRIEVAL", "GENERAL_QA", "NEWS_RETRIEVAL",
    "SEMANTIC_SIMILARITY", "CUSTOMIZE",
)
const TTS_VOICES = ("ja_f_1", "ja_f_2", "ja_m_1")
const TTS_FORMATS = ("wav", "pcm", "flac", "mp3", "opus")
const ASR_FORMATS = ("json", "text", "verbose_json")
const REASONING_EFFORTS = ("low", "medium", "high")
const RETRY_SERVER_ERRORS = (500, 502, 503, 504)
const MAX_RETRY_AFTER = 120   # seconds; upper bound for honoring `Retry-After`
const MAX_BACKOFF = 30.0      # seconds; upper bound for the 5xx exponential backoff

# ---------------------------------------------------------------------------
# Client / errors
# ---------------------------------------------------------------------------

"""
    SarashinaError(status, message)

Raised on a non-2xx response. `message` is the `message` field of the JSON body when present.
"""
struct SarashinaError <: Exception
    status::Int
    message::String
end
function Base.showerror(io::IO, e::SarashinaError)
    print(io, "SarashinaError(", e.status, "): ", e.message)
    if e.status == 401
        print(io, "\nCheck that SARASHINA_API_KEY holds a valid API key ",
            "(issue one at https://chat.sarashina.ai/dashboard/api-keys).")
    elseif e.status == 403
        print(io, "\nThe Sarashina API rejects access from outside Japan.")
    end
end

"""
    Client(; api_key, base_url, max_retries, read_idle_timeout)

API client. `api_key` defaults to `ENV["SARASHINA_API_KEY"]`, falling back to a `.env` file
loaded with DotEnv.jl.

Requests are retried up to `max_retries` times on `429` (waiting for the number of seconds in
the `Retry-After` header, at most $(MAX_RETRY_AFTER) s) and on `500`/`502`/`503`/`504`
(exponential backoff: 1, 2, 4, ... up to $(MAX_BACKOFF) s). Streaming (`chat_stream`, `speak_stream`) is not
retried; handle retries there in the caller.

`read_idle_timeout` is the number of seconds without incoming data after which a request
fails; `nothing` (the default) leaves it to HTTP.jl.
"""
struct Client
    api_key::String
    base_url::String
    max_retries::Int
    read_idle_timeout::Union{Nothing,Int}
end

function Client(; api_key::Union{Nothing,AbstractString} = nothing,
                  base_url::AbstractString = DEFAULT_BASE_URL,
                  max_retries::Integer = 3,
                  read_idle_timeout::Union{Nothing,Integer} = nothing)
    key = api_key === nothing ? _load_api_key() : String(api_key)
    timeout = read_idle_timeout === nothing ? nothing : Int(read_idle_timeout)
    return Client(key, rstrip(String(base_url), '/'), Int(max_retries), timeout)
end

Base.show(io::IO, c::Client) = print(io, "Client(base_url=", c.base_url, ", api_key=***)")

function _load_api_key()
    k = "SARASHINA_API_KEY"
    haskey(ENV, k) && !isempty(ENV[k]) && return ENV[k]
    cfg = DotEnv.config()
    v = get(cfg, k, "")
    isempty(v) && error("SARASHINA_API_KEY is not set (environment variable or .env)")
    return String(v)
end

_headers(c::Client; json::Bool = true) = begin
    h = Pair{String,String}["Authorization" => "Bearer $(c.api_key)"]
    json && push!(h, "Content-Type" => "application/json")
    h
end

function _error_message(body::AbstractVector{UInt8})
    s = String(copy(body))
    try
        obj = JSON.parse(s; dicttype = Dict{String,Any})
        obj isa AbstractDict && haskey(obj, "message") && return string(obj["message"])
    catch
    end
    return s
end

# Seconds to wait before retrying `resp` (a retryable response), or `nothing` if it is not retryable.
function _retry_delay(resp, attempt::Int)
    if resp.status == 429
        s = something(tryparse(Int, strip(HTTP.header(resp, "Retry-After", "1"))), 1)
        return clamp(s, 1, MAX_RETRY_AFTER)
    elseif resp.status in RETRY_SERVER_ERRORS
        return min(2.0^attempt, MAX_BACKOFF)
    end
    return nothing
end

# Send a request, retrying on 429 (Retry-After) and transient 5xx (exponential backoff).
function _request(c::Client, method::String, path::String, body, headers)
    url = c.base_url * path
    opts = c.read_idle_timeout === nothing ? (;) : (; read_idle_timeout = c.read_idle_timeout)
    attempt = 0
    while true
        # retry = false: HTTP.jl's own retry would ignore Retry-After; we handle retries ourselves.
        resp = HTTP.request(method, url, headers, body; status_exception = false, retry = false, opts...)
        delay = _retry_delay(resp, attempt)
        if delay !== nothing && attempt < c.max_retries
            @debug "Sarashina API returned $(resp.status); retrying in $(delay) s" attempt
            attempt += 1
            sleep(delay)
            continue
        end
        200 <= resp.status < 300 || throw(SarashinaError(resp.status, _error_message(resp.body)))
        return resp
    end
end

_parse(resp) = JSON.parse(String(copy(resp.body)); dicttype = Dict{String,Any})

function _post_json(c::Client, path, payload)
    return _request(c, "POST", path, JSON.json(payload), _headers(c))
end

function _check_in(name, value, allowed)
    value in allowed || throw(ArgumentError("$name must be one of $(join(allowed, ", ")); got $(repr(value))"))
end

_field(x::NamedTuple, key) = get(x, key, nothing)
_field(x::AbstractDict, key) = get(x, String(key), get(x, key, nothing))
_field(x, key) = nothing

_messages(prompt::AbstractString) = [Dict("role" => "user", "content" => prompt)]
_messages(msgs::AbstractVector) = msgs

"""
    image_part(image)

Build a chat or embedding content part from a local PNG/JPEG path or byte vector.
The API checks image dimensions and aspect ratio.
"""
image_part(path::AbstractString) = image_part(read(path))
function image_part(bytes::AbstractVector{UInt8})
    mime = if length(bytes) >= 8 && bytes[1:8] == UInt8[0x89, 0x50, 0x4e, 0x47, 13, 10, 26, 10]
        "image/png"
    elseif length(bytes) >= 3 && bytes[1:3] == UInt8[0xff, 0xd8, 0xff]
        "image/jpeg"
    else
        throw(ArgumentError("expected PNG or JPEG bytes"))
    end
    return (type = "image_url", image_url = (url = "data:$mime;base64,$(base64encode(bytes))",))
end

# Chat Completions
function _chat_payload(model, messages; reasoning_effort, max_completion_tokens = nothing, extra...)
    thinking = model in (MODELS.mini_thinking, MODELS.nano_thinking)
    payload = Dict{String,Any}("model" => model, "messages" => _messages(messages))
    if model == MODELS.nano_thinking
        images = 0
        for msg in payload["messages"]
            parts = _field(msg, :content)
            parts isa AbstractVector || continue
            _field(msg, :role) == "user" || throw(ArgumentError("content arrays require a user message"))
            images += count(part -> _field(part, :type) == "image_url", parts)
        end
        images <= 1 || throw(ArgumentError("at most one image per chat request"))
    end
    if max_completion_tokens !== nothing
        limit = thinking ? 32768 : 8000
        max_completion_tokens isa Integer && !(max_completion_tokens isa Bool) &&
            1 <= max_completion_tokens <= limit ||
            throw(ArgumentError("max_completion_tokens must be an integer in 1:$limit"))
        payload["max_completion_tokens"] = max_completion_tokens
    end
    if reasoning_effort !== nothing
        thinking || throw(ArgumentError("reasoning_effort requires a thinking model"))
        _check_in("reasoning_effort", reasoning_effort, REASONING_EFFORTS)
        payload["reasoning_effort"] = reasoning_effort
    end
    for (k, v) in extra
        v === nothing || (payload[String(k)] = v)
    end
    return payload
end

"""
    chat(client, messages; model=MODELS.mini_thinking, reasoning_effort=nothing, kwargs...)

POST `/v1/chat/completions`. `messages` is a prompt `String` or a vector of
`Dict("role"=>..., "content"=>...)`. Extra keyword arguments (`temperature`, `max_completion_tokens`,
`tools`, `tool_choice`, `response_format`, ...) are passed through to the request body.
Returns the parsed response `Dict`; the answer is
`resp["choices"][1]["message"]["content"]` (see also [`content`](@ref)).

`reasoning_effort` (`"low"`, `"medium"`, `"high"`) requires `MODELS.mini_thinking` or
`MODELS.nano_thinking`. The latter accepts a user content array with one [`image_part`](@ref).
"""
function chat(c::Client, messages; model::AbstractString = MODELS.mini_thinking,
              reasoning_effort = nothing, kwargs...)
    payload = _chat_payload(model, messages; reasoning_effort, kwargs...)
    return _parse(_post_json(c, "/v1/chat/completions", payload))
end

function _stream(f, c, path, payload)
    result = nothing
    opts = c.read_idle_timeout === nothing ? (;) : (; read_idle_timeout = c.read_idle_timeout)
    HTTP.open("POST", c.base_url * path, _headers(c);
              status_exception = false, opts...) do io
        write(io, JSON.json(payload))
        HTTP.closewrite(io)
        resp = HTTP.startread(io)
        if !(200 <= resp.status < 300)
            throw(SarashinaError(resp.status, _error_message(read(io))))
        end
        result = f(io)
    end
    return result
end

"""
    chat_stream(f, client, messages; model, reasoning_effort, kwargs...)

Streaming chat (`stream=true`, Server-Sent Events). `f` is called with each parsed chunk
`Dict`. Returns the concatenated `delta.content` text. Unlike the non-streaming functions,
`chat_stream` does not retry on `429`/`5xx`.
"""
function chat_stream(f, c::Client, messages; model::AbstractString = MODELS.mini_thinking,
                     reasoning_effort = nothing, kwargs...)
    payload = _chat_payload(model, messages; reasoning_effort, kwargs...)
    payload["stream"] = true
    out = IOBuffer()
    _stream(c, "/v1/chat/completions", payload) do io
        while !eof(io)
            line = strip(readline(io))
            startswith(line, "data:") || continue
            data = strip(line[6:end])
            data == "[DONE]" && break
            isempty(data) && continue
            chunk = JSON.parse(data; dicttype = Dict{String,Any})
            f(chunk)
            for ch in get(chunk, "choices", Any[])
                delta = get(ch, "delta", nothing)
                delta isa AbstractDict || continue
                txt = get(delta, "content", nothing)
                txt isa AbstractString && write(out, txt)
            end
        end
    end
    return String(take!(out))
end
chat_stream(c::Client, messages; kwargs...) = chat_stream(identity, c, messages; kwargs...)

"""
    content(resp) -> String

Text of the first choice of a [`chat`](@ref) response.
"""
content(resp::AbstractDict) = String(resp["choices"][1]["message"]["content"])

# ---------------------------------------------------------------------------
# Guard (sarashina3-guard, via Chat Completions)
# ---------------------------------------------------------------------------

"""
    guard(client, text; role="user") -> NamedTuple{(:safe, :categories, :raw)}

Safety classification with `sarashina3-guard` (via `/v1/chat/completions`). The model answers
"安全", or "有害" followed by a newline and category codes such as `T8, T9` (T1–T12).
Returns `(safe::Bool, categories::Vector{String}, raw::String)`. To judge a whole conversation,
pass a vector of messages instead of a `String`. `tools`/`tool_choice` are unsupported by Guard.
"""
function guard(c::Client, text; role::AbstractString = "user", kwargs...)
    msgs = text isa AbstractString ? [Dict("role" => role, "content" => text)] : text
    resp = chat(c, msgs; model = MODELS.guard, kwargs...)
    return _parse_guard(content(resp))
end

function _parse_guard(raw::AbstractString)
    lines = split(strip(raw), '\n')
    safe = !startswith(strip(first(lines)), "有害")
    cats = String[]
    for l in lines[2:end], m in eachmatch(r"T\d+", l)
        push!(cats, m.match)
    end
    return (safe = safe, categories = cats, raw = String(raw))
end

# ---------------------------------------------------------------------------
# Embeddings
# ---------------------------------------------------------------------------

"""
    embed(client, input; task_type, model=MODELS.embedding)

POST `/v1/embeddings`. Returns one Float64 vector for a single input, or a vector
of vectors in input order for a batch. The default model accepts one string (1536
dimensions). `MODELS.embedding_v` accepts strings, objects with a `content` array
(up to one [`image_part`](@ref)), or batches of 1–64 such inputs (2560 dimensions).
Each input is limited to 8,000 tokens.
`task_type` is required: $(join(EMBEDDING_TASK_TYPES, ", ")).
"""
function embed(c::Client, input; task_type::AbstractString,
               model::AbstractString = MODELS.embedding, kwargs...)
    _check_in("task_type", task_type, EMBEDDING_TASK_TYPES)
    batch = input isa AbstractVector
    if !(input isa AbstractString)
        model == MODELS.embedding_v || throw(ArgumentError("structured or batch input requires MODELS.embedding_v"))
        batch && !(1 <= length(input) <= 64) && throw(ArgumentError("expected 1 to 64 inputs"))
        for item in (batch ? input : (input,))
            item isa AbstractString && continue
            parts = _field(item, :content)
            parts isa AbstractVector && !isempty(parts) || throw(ArgumentError("expected a nonempty content array"))
            count(part -> _field(part, :type) == "image_url", parts) <= 1 ||
                throw(ArgumentError("at most one image per embedding input"))
        end
    end
    payload = Dict{String,Any}("model" => model, "input" => input, "task_type" => task_type)
    for (k, v) in kwargs
        payload[String(k)] = v
    end
    resp = _parse(_post_json(c, "/v1/embeddings", payload))
    data = resp["data"]
    batch || return Float64.(only(data)["embedding"])
    sort!(data; by = row -> row["index"])
    [row["index"] for row in data] == 0:(length(input) - 1) ||
        error("embedding response indices do not match the inputs")
    return [Float64.(row["embedding"]) for row in data]
end

# ---------------------------------------------------------------------------
# Rerank (sarashina3-rerank)
# ---------------------------------------------------------------------------

"""
    rerank(client, query, documents; task_type="GENERAL_RETRIEVAL", query_instruction=nothing)

POST `/v1/rerank`. Scores 1–20 `documents` against `query`. `task_type`: $(join(RERANK_TASK_TYPES, ", ")).
`CUSTOMIZE` requires `query_instruction`. Returns a `Vector` of `(document_id, score)` named tuples sorted by score descending;
`document_id` is the 1-based index into `documents`. Scores are ranking signals only
(do not compare across queries or apply an absolute threshold).
"""
function rerank(c::Client, query::AbstractString, documents::AbstractVector{<:AbstractString};
                task_type::AbstractString = "GENERAL_RETRIEVAL",
                query_instruction::Union{Nothing,AbstractString} = nothing,
                model::AbstractString = MODELS.rerank, kwargs...)
    _check_in("task_type", task_type, RERANK_TASK_TYPES)
    1 <= length(documents) <= 20 ||
        throw(ArgumentError("documents must contain 1 to 20 items; got $(length(documents))"))
    task_type == "CUSTOMIZE" && query_instruction === nothing &&
        throw(ArgumentError("query_instruction is required when task_type is CUSTOMIZE"))
    payload = Dict{String,Any}("model" => model, "query" => query,
                               "documents" => collect(String, documents), "task_type" => task_type)
    query_instruction === nothing || (payload["query_instruction"] = query_instruction)
    for (k, v) in kwargs
        payload[String(k)] = v
    end
    resp = _parse(_post_json(c, "/v1/rerank", payload))
    res = resp["data"][1]["result"]
    out = [(document_id = Int(r["document_id"]) + 1, score = Float64(r["score"])) for r in res]
    return sort!(out; by = r -> r.score, rev = true)
end

# ---------------------------------------------------------------------------
# Translate (sarashina3.2-translate)
# ---------------------------------------------------------------------------

"""
    translate(client, text; source_lang, target_lang, style=nothing)

POST `/v1/translate` (ja↔en, up to 5,000 characters, no streaming). `style` is one of
`"auto"`, `"plain"`, `"polite"` (beta; effective only for Japanese output). Returns the translated `String`
(`translated_text`). The `model` is not needed by this endpoint.
"""
function translate(c::Client, text::AbstractString; source_lang::AbstractString,
                   target_lang::AbstractString, style::Union{Nothing,AbstractString} = nothing, kwargs...)
    _check_in("source_lang", source_lang, ("ja", "en"))
    _check_in("target_lang", target_lang, ("ja", "en"))
    source_lang == target_lang && throw(ArgumentError("source_lang and target_lang must differ"))
    length(text) <= 5000 || throw(ArgumentError("text must be at most 5,000 characters"))
    payload = Dict{String,Any}("text" => text, "source_lang" => source_lang, "target_lang" => target_lang)
    if style !== nothing
        _check_in("style", style, ("auto", "plain", "polite"))
        payload["style"] = style
    end
    for (k, v) in kwargs
        payload[String(k)] = v
    end
    return String(_parse(_post_json(c, "/v1/translate", payload))["translated_text"])
end

# ---------------------------------------------------------------------------
# WAV conversion for ASR (any WAV -> 16 kHz, 16-bit PCM, mono)
# ---------------------------------------------------------------------------

const ASR_SAMPLE_RATE = 16_000

_u16(b, i) = Int(b[i]) | (Int(b[i + 1]) << 8)
_u32(b, i) = Int(b[i]) | (Int(b[i + 1]) << 8) | (Int(b[i + 2]) << 16) | (Int(b[i + 3]) << 24)

struct _WavInfo
    audio_format::Int     # 1 = PCM, 3 = IEEE float
    channels::Int
    sample_rate::Int
    bits_per_sample::Int
    data_offset::Int      # 1-based index of the first sample byte
    data_length::Int
end

# Parse a RIFF/WAVE header, or return `nothing` when `bytes` is not a WAV we understand.
function _wav_info(bytes::AbstractVector{UInt8})
    n = length(bytes)
    (n >= 44 && String(bytes[1:4]) == "RIFF" && String(bytes[9:12]) == "WAVE") || return nothing
    fmt = nothing
    data = nothing
    pos = 13
    while pos + 7 <= n
        id = String(bytes[pos:pos + 3])
        len = _u32(bytes, pos + 4)
        start = pos + 8
        avail = n - start + 1
        if id == "fmt "
            (len >= 16 && avail >= 16) || return nothing
            fmt = (format = _u16(bytes, start), channels = _u16(bytes, start + 2),
                   rate = _u32(bytes, start + 4), bits = _u16(bytes, start + 14))
        elseif id == "data"
            data = (start = start, len = max(min(len, avail), 0))
        end
        pos = start + len + isodd(len)   # chunks are padded to an even number of bytes
    end
    (fmt === nothing || data === nothing) && return nothing
    return _WavInfo(fmt.format, fmt.channels, fmt.rate, fmt.bits, data.start, data.len)
end

# Decode one sample to Float64 in [-1, 1]. `o` is the 1-based offset of its first byte.
function _wav_sample(b, o::Int, fmt::Int, bits::Int)
    if fmt == 3
        return Float64(reinterpret(Float32, UInt32(b[o]) | (UInt32(b[o + 1]) << 8) |
                                             (UInt32(b[o + 2]) << 16) | (UInt32(b[o + 3]) << 24)))
    elseif bits == 8
        return (Int(b[o]) - 128) / 128
    elseif bits == 16
        return reinterpret(Int16, UInt16(b[o]) | (UInt16(b[o + 1]) << 8)) / 32768
    elseif bits == 24
        v = Int32(b[o]) | (Int32(b[o + 1]) << 8) | (Int32(b[o + 2]) << 16)
        return ((v << 8) >> 8) / 8388608
    else   # 32-bit PCM
        return reinterpret(Int32, UInt32(b[o]) | (UInt32(b[o + 1]) << 8) |
                                     (UInt32(b[o + 2]) << 16) | (UInt32(b[o + 3]) << 24)) / 2147483648
    end
end

# Mono Float64 samples averaged over channels, or `nothing` for an unsupported format.
function _wav_samples(bytes::AbstractVector{UInt8}, info::_WavInfo)
    bits = info.bits_per_sample
    fmt = info.audio_format
    ((fmt == 1 && bits in (8, 16, 24, 32)) || (fmt == 3 && bits == 32)) || return nothing
    info.channels >= 1 || return nothing
    width = bits ÷ 8
    frames = info.data_length ÷ (width * info.channels)
    out = Vector{Float64}(undef, frames)
    o = info.data_offset
    for i in 1:frames
        acc = 0.0
        for _ in 1:info.channels
            acc += _wav_sample(bytes, o, fmt, bits)
            o += width
        end
        out[i] = acc / info.channels
    end
    return out
end

# Linear-interpolation resampling.
function _resample(samples::Vector{Float64}, from::Int, to::Int)
    from == to && return samples
    n = floor(Int, length(samples) * to / from)
    out = Vector{Float64}(undef, n)
    for i in 1:n
        x = (i - 1) * from / to + 1
        lo = floor(Int, x)
        hi = min(lo + 1, length(samples))
        f = x - lo
        out[i] = (1 - f) * samples[lo] + f * samples[hi]
    end
    return out
end

function _encode_wav16k(samples::Vector{Float64})
    pcm = Vector{Int16}(undef, length(samples))
    for i in eachindex(samples)
        pcm[i] = round(Int16, clamp(samples[i], -1.0, 1.0) * 32767)
    end
    data = collect(reinterpret(UInt8, pcm))
    io = IOBuffer()
    write(io, b"RIFF", UInt32(36 + length(data)), b"WAVE", b"fmt ", UInt32(16),
          UInt16(1), UInt16(1), UInt32(ASR_SAMPLE_RATE), UInt32(ASR_SAMPLE_RATE * 2),
          UInt16(2), UInt16(16), b"data", UInt32(length(data)), data)
    return take!(io)
end

"""
    _to_asr_wav(bytes) -> Vector{UInt8}

Convert a WAV to the layout the ASR endpoint requires (16 kHz, 16-bit PCM, mono) using linear
interpolation. Anything that is not a WAV, or whose samples cannot be decoded, is returned as-is
so the API can report the problem.
"""
function _to_asr_wav(bytes::Vector{UInt8})
    info = _wav_info(bytes)
    info === nothing && return bytes
    (info.sample_rate == ASR_SAMPLE_RATE && info.channels == 1 &&
     info.audio_format == 1 && info.bits_per_sample == 16) && return bytes
    samples = _wav_samples(bytes, info)
    samples === nothing && return bytes
    return _encode_wav16k(_resample(samples, info.sample_rate, ASR_SAMPLE_RATE))
end

# ---------------------------------------------------------------------------
# ASR (sarashina3.2-asr)
# ---------------------------------------------------------------------------

function _asr_words(value, name)
    words = if value isa AbstractString
        try
            JSON.parse(value)
        catch e
            e isa ArgumentError || rethrow()
            split(replace(value, "\r\n" => "\n"), [',', '\n'])
        end
    else
        collect(value)
    end
    words isa AbstractVector && 1 <= length(words) <= 200 ||
        throw(ArgumentError("$name requires 1 to 200 strings"))
    return map(words) do word
        word isa AbstractString || throw(ArgumentError("$name requires strings"))
        if name == "keyword_readings"
            word = lstrip(Unicode.normalize(word, :NFC))
            occursin(r"^[ァ-ヺー・ 　]+\z", word) ||
                throw(ArgumentError("keyword_readings must use full-width katakana"))
        end
        1 <= length(word) <= 64 || throw(ArgumentError("$name entries must be 1 to 64 characters"))
        word
    end
end

"""
    transcribe(client, wav; response_format="json", keywords=nothing, keyword_readings=nothing, biasing_threshold=nothing)

POST `/v1/audio/transcriptions` (multipart). `wav` is a path or the raw bytes of a WAV file
(0.1–60 s, at most 2 MiB after conversion). The API requires 16 kHz, 16-bit PCM, mono; other
WAV layouts (24 kHz TTS output, stereo, 8/24/32-bit PCM, 32-bit float) are converted
automatically. Supply `keywords` and optional matching katakana `keyword_readings`
as vectors, JSON arrays, or comma/newline-separated strings.
Returns the transcript `String` for `json` and `text`, or the full `Dict`
(`text`, `language`, `duration`) for `verbose_json`.
"""
function transcribe(c::Client, wav::Union{AbstractString,AbstractVector{UInt8}};
                    model::AbstractString = MODELS.asr, response_format::AbstractString = "json",
                    keywords = nothing, keyword_readings = nothing, biasing_threshold = nothing)
    _check_in("response_format", response_format, ASR_FORMATS)
    bytes = _to_asr_wav(Vector{UInt8}(wav isa AbstractString ? read(wav) : wav))
    length(bytes) <= 2 * 1024 * 1024 || throw(ArgumentError("audio must be at most 2 MiB"))
    fields = Pair{String,Any}[
        "file" => HTTP.Multipart("audio.wav", IOBuffer(bytes), "audio/wav"),
        "model" => model,
        "response_format" => response_format,
    ]
    words = keywords === nothing ? String[] : _asr_words(keywords, "keywords")
    isempty(words) || push!(fields, "keywords" => JSON.json(words))
    if keyword_readings !== nothing
        readings = _asr_words(keyword_readings, "keyword_readings")
        length(readings) == length(words) ||
            throw(ArgumentError("supply one keyword_reading per keyword"))
        push!(fields, "keyword_readings" => JSON.json(readings))
    end
    if biasing_threshold !== nothing
        0 < biasing_threshold <= 1 || throw(ArgumentError("biasing_threshold must be in (0, 1]"))
        push!(fields, "biasing_threshold" => string(biasing_threshold))
    end
    form = HTTP.Form(Dict(fields))
    resp = _request(c, "POST", "/v1/audio/transcriptions", form, _headers(c; json = false))
    response_format == "text" && return String(copy(resp.body))
    parsed = _parse(resp)
    return response_format == "json" ? String(parsed["text"]) : parsed
end

# ---------------------------------------------------------------------------
# TTS (sarashina3.2-tts)
# ---------------------------------------------------------------------------

function _speech_payload(text; voice::AbstractString = "ja_f_1",
                         response_format::AbstractString = "wav", speed = nothing,
                         seed = nothing, model::AbstractString = MODELS.tts)
    2 <= length(text) <= 700 || throw(ArgumentError("text must be 2 to 700 characters"))
    _check_in("voice", voice, TTS_VOICES)
    _check_in("response_format", response_format, TTS_FORMATS)
    payload = Dict{String,Any}("model" => model, "input" => text, "voice" => voice,
                               "response_format" => response_format)
    if speed !== nothing
        0.25 <= speed <= 4.0 || throw(ArgumentError("speed must be in 0.25..4.0"))
        payload["speed"] = speed
    end
    seed === nothing || (payload["seed"] = seed)
    return payload
end

"""
    speak(client, text; voice="ja_f_1", response_format="wav", speed=nothing, seed=nothing, path=nothing)

POST `/v1/audio/speech` (2–700 characters). Returns the audio bytes; if `path` is given, also
writes them there and returns `path`. `voice`: $(join(TTS_VOICES, ", ")). `response_format`:
$(join(TTS_FORMATS, ", ")). `speed` is in 0.25–4.0.
"""
function speak(c::Client, text::AbstractString; path::Union{Nothing,AbstractString} = nothing, kwargs...)
    payload = _speech_payload(text; kwargs...)
    audio = copy(_post_json(c, "/v1/audio/speech", payload).body)
    path === nothing && return audio
    write(path, audio)
    return path
end

"""
    speak_stream(f, client, text; stream_format="sse", response_format="wav", kwargs...)

Call `f(bytes)` for each audio chunk (WAV or PCM), without retries. Accepts the
voice, speed, seed and model options of [`speak`](@ref). Returns the final usage
object for SSE, or `nothing` for raw `stream_format="audio"`.
"""
function speak_stream(f, c::Client, text::AbstractString; stream_format = "sse", kwargs...)
    _check_in("stream_format", stream_format, ("sse", "audio"))
    payload = _speech_payload(text; kwargs...)
    _check_in("response_format", payload["response_format"], ("wav", "pcm"))
    payload["stream_format"] = stream_format
    return _stream(c, "/v1/audio/speech", payload) do io
        if stream_format == "audio"
            while !eof(io)
                bytes = readavailable(io)
                isempty(bytes) || f(bytes)
            end
            return nothing
        end
        while !eof(io)
            line = strip(readline(io))
            startswith(line, "data:") || continue
            data = strip(line[6:end])
            isempty(data) && continue
            event = JSON.parse(data; dicttype = Dict{String,Any})
            kind = event["type"]
            if kind == "speech.audio.delta"
                f(base64decode(event["audio"]))
            elseif kind == "speech.audio.done"
                return get(event, "usage", nothing)
            elseif kind == "speech.audio.error"
                error("speech.audio.error: ", get(event, "message", get(event, "error", "generation failed")))
            end
        end
        error("audio stream ended before speech.audio.done")
    end
end

# ---------------------------------------------------------------------------
# Models
# ---------------------------------------------------------------------------

"""
    list_models(client) -> Vector{String}

GET `/v1/models`. Returns the model IDs. (`sarashina3.2-translate` is not listed by the API.)
"""
function list_models(c::Client)
    resp = _parse(_request(c, "GET", "/v1/models", nothing, _headers(c; json = false)))
    return String[m["id"] for m in resp["data"]]
end

end # module Sarashina

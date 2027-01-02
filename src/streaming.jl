function _stream(f, c, path, payload)
    result = nothing
    opts =
        c.read_idle_timeout === nothing ? (;) : (; read_idle_timeout = c.read_idle_timeout)
    HTTP.open(
        "POST",
        c.base_url * path,
        _headers(c);
        status_exception = false,
        opts...,
    ) do io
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

# An SSE event ends at a blank line. Also accept a final event terminated by EOF.
function _next_sse_data(io)
    data = IOBuffer()
    while !eof(io)
        line = readline(io)
        if isempty(line)
            payload = strip(String(take!(data)))
            isempty(payload) || return payload
        elseif startswith(line, "data:")
            println(data, line[6:end])
        end
    end
    payload = strip(String(take!(data)))
    return isempty(payload) ? nothing : payload
end

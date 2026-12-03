// ============================================================================
// Cluster Standard Library: Redis RESP2/RESP3 Driver & Pool (std/redis.cl)
// Pure Cluster binary RESP wire encoder/decoder, connection pool over std/net,
// and in-memory store for offline/embedded tests.
// ============================================================================

import "std/net.cl"

fn _rd_str_append(&out: vector[int], s: string):
    let mut i: int = 0
    n := string_length(s)
    while i < n:
        out.push(byte_at(s, i) & 255)
        i = i + 1

fn _rd_crlf(&out: vector[int]):
    out.push(13)
    out.push(10)

fn resp_encode_command(&args: vector[string]) -> vector[int]:
    let out: vector[int] = []
    out.push(42) // '*'
    _rd_str_append(out, str(len(args)))
    _rd_crlf(out)
    let mut i: int = 0
    while i < len(args):
        out.push(36) // '$'
        _rd_str_append(out, str(string_length(args[i])))
        _rd_crlf(out)
        _rd_str_append(out, args[i])
        _rd_crlf(out)
        i = i + 1
    return out

fn resp_encode_simple(s: string) -> vector[int]:
    let out: vector[int] = []
    out.push(43) // '+'
    _rd_str_append(out, s)
    _rd_crlf(out)
    return out

fn resp_encode_bulk(s: string) -> vector[int]:
    let out: vector[int] = []
    out.push(36)
    _rd_str_append(out, str(string_length(s)))
    _rd_crlf(out)
    _rd_str_append(out, s)
    _rd_crlf(out)
    return out

fn resp_encode_int(v: int) -> vector[int]:
    let out: vector[int] = []
    out.push(58) // ':'
    _rd_str_append(out, str(v))
    _rd_crlf(out)
    return out

fn _rd_read_line(&buf: vector[int], &pos: int) -> string:
    let mut s: string = ""
    while pos < len(buf):
        b := buf[pos] & 255
        pos = pos + 1
        if b == 13 and pos < len(buf) and (buf[pos] & 255) == 10:
            pos = pos + 1
            return s
        s = s + chr(b)
    return s

fn resp_parse_value(&buf: vector[int], &pos: int) -> string:
    if pos >= len(buf): return ""
    prefix := buf[pos] & 255
    pos = pos + 1
    if prefix == 43 or prefix == 45 or prefix == 58:
        return _rd_read_line(buf, pos)
    if prefix == 36:
        ln := to_int(_rd_read_line(buf, pos))
        if ln < 0: return ""
        let mut s: string = ""
        let mut i: int = 0
        while i < ln and pos < len(buf):
            s = s + chr(buf[pos] & 255)
            pos = pos + 1
            i = i + 1
        if pos + 1 < len(buf): pos = pos + 2
        return s
    if prefix == 42:
        cnt := to_int(_rd_read_line(buf, pos))
        let mut joined: string = ""
        let mut i: int = 0
        while i < cnt:
            if i > 0: joined = joined + "|"
            joined = joined + resp_parse_value(buf, pos)
            i = i + 1
        return joined
    return _rd_read_line(buf, pos)

fn resp_parse_cmd_args(&buf: vector[int]) -> vector[string]:
    let args: vector[string] = []
    let mut pos: int = 0
    if len(buf) == 0: return args
    if (buf[0] & 255) != 42:
        args.push(resp_parse_value(buf, pos))
        return args
    pos = 1
    cnt := to_int(_rd_read_line(buf, pos))
    let mut i: int = 0
    while i < cnt and pos < len(buf):
        args.push(resp_parse_value(buf, pos))
        i = i + 1
    return args

// Pooled TCP Client
model RedisPool:
    host: string
    port: int
    fds: vector[int]
    in_use: vector[int]

fn redis_pool_new(host: string, port: int = 6379) -> RedisPool:
    let fs: vector[int] = []
    let iu: vector[int] = []
    return RedisPool(host=host, port=port, fds=fs, in_use=iu)

fn redis_acquire(&pool: RedisPool) -> int:
    let mut i: int = 0
    while i < len(pool.fds):
        if pool.in_use[i] == 0:
            pool.in_use[i] = 1
            return pool.fds[i]
        i = i + 1
    fd := net_tcp_connect_pure(pool.host, pool.port)
    if fd >= 0:
        pool.fds.push(fd)
        pool.in_use.push(1)
    return fd

fn redis_release(&pool: RedisPool, fd: int):
    let mut i: int = 0
    while i < len(pool.fds):
        if pool.fds[i] == fd:
            pool.in_use[i] = 0
            return
        i = i + 1

fn redis_exec(&pool: RedisPool, &args: vector[string]) -> string:
    fd := redis_acquire(pool)
    if fd < 0: return ""
    pkt := resp_encode_command(args)
    net_tcp_send_bytes(fd, pkt)
    resp := net_tcp_recv_bytes(fd, 8192)
    redis_release(pool, fd)
    let mut p: int = 0
    return resp_parse_value(resp, p)

// In-Memory RESP Server Store (also powers embedded/local --static-pure tests)
model RedisMemStore:
    keys: vector[string]
    vals: vector[string]

fn redis_store_new() -> RedisMemStore:
    let ks: vector[string] = []
    let vs: vector[string] = []
    return RedisMemStore(keys=ks, vals=vs)

fn _rs_find(&st: RedisMemStore, k: string) -> int:
    let mut i: int = 0
    while i < len(st.keys):
        if st.keys[i] == k: return i
        i = i + 1
    return -1

fn redis_store_eval(&st: RedisMemStore, &raw_resp: vector[int]) -> vector[int]:
    args := resp_parse_cmd_args(raw_resp)
    if len(args) == 0: return resp_encode_simple("ERR")
    cmd := args[0]
    if cmd == "PING": return resp_encode_simple("PONG")
    if cmd == "SET" and len(args) >= 3:
        idx := _rs_find(st, args[1])
        if idx < 0:
            st.keys.push(args[1]); st.vals.push(args[2])
        else:
            st.vals[idx] = args[2]
        return resp_encode_simple("OK")
    if cmd == "GET" and len(args) >= 2:
        idx := _rs_find(st, args[1])
        if idx < 0:
            let nl: vector[int] = [36, 45, 49, 13, 10]
            return nl
        return resp_encode_bulk(st.vals[idx])
    if cmd == "INCR" and len(args) >= 2:
        idx := _rs_find(st, args[1])
        let mut nv: int = 1
        if idx < 0:
            st.keys.push(args[1]); st.vals.push("1")
        else:
            nv = to_int(st.vals[idx]) + 1
            st.vals[idx] = str(nv)
        return resp_encode_int(nv)
    return resp_encode_simple("ERR")

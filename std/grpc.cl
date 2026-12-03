// ============================================================================
// Cluster Standard Library: gRPC / Protobuf & Context Deadlines (std/grpc.cl)
// Pure Cluster Protobuf binary wire codec, gRPC framing over HTTP/2,
// request deadlines/cancellation (`GrpcCtx`), and RPC router.
// ============================================================================

import "std/http2.cl"

model GrpcCtx:
    deadline_ms: int
    cancelled: int
    trace_id: string

fn grpc_ctx_new(timeout_ms: int = 5000, now_ms: int = 0) -> GrpcCtx:
    return GrpcCtx(deadline_ms=now_ms + timeout_ms, cancelled=0, trace_id="")

fn grpc_ctx_cancel(&ctx: GrpcCtx):
    ctx.cancelled = 1

fn grpc_ctx_active(&ctx: GrpcCtx, now_ms: int) -> int:
    if ctx.cancelled == 1: return 0
    if now_ms > ctx.deadline_ms: return 0
    return 1

// Protobuf binary wire format helpers
// Wire types: 0=Varint, 2=Length-delimited (string/bytes/submsg)
fn pb_push_varint(&out: vector[int], v_in: int):
    let mut v: int = v_in
    if v == 0:
        out.push(0)
        return
    while v > 0:
        b := v & 127
        v = (v >> 7) & 144115188075855871
        if v > 0:
            out.push(b | 128)
        else:
            out.push(b)

fn pb_read_varint(&buf: vector[int], &pos: int) -> int:
    let mut res: int = 0
    let mut sh: int = 0
    while pos < len(buf) and sh < 63:
        b := buf[pos] & 255
        pos = pos + 1
        res = res | ((b & 127) << sh)
        if (b & 128) == 0:
            return res
        sh = sh + 7
    return res

fn pb_encode_int_field(&out: vector[int], field_num: int, val: int):
    pb_push_varint(out, field_num << 3)
    pb_push_varint(out, val)

fn pb_encode_str_field(&out: vector[int], field_num: int, s: string):
    pb_push_varint(out, (field_num << 3) | 2)
    n := string_length(s)
    pb_push_varint(out, n)
    let mut i: int = 0
    while i < n:
        out.push(byte_at(s, i) & 255)
        i = i + 1

fn pb_encode_bytes_field(&out: vector[int], field_num: int, &b: vector[int]):
    pb_push_varint(out, (field_num << 3) | 2)
    pb_push_varint(out, len(b))
    let mut i: int = 0
    while i < len(b):
        out.push(b[i] & 255)
        i = i + 1

model PbField:
    field_num: int
    wire_type: int
    ival: int
    sval: string

fn pb_decode_all(&buf: vector[int]) -> vector[PbField]:
    let out: vector[PbField] = []
    let mut pos: int = 0
    while pos < len(buf):
        tag := pb_read_varint(buf, pos)
        fnum := tag >> 3
        wt := tag & 7
        if wt == 0:
            v := pb_read_varint(buf, pos)
            out.push(PbField(field_num=fnum, wire_type=0, ival=v, sval=""))
        elif wt == 2:
            ln := pb_read_varint(buf, pos)
            let mut s: string = ""
            let mut i: int = 0
            while i < ln and pos < len(buf):
                s = s + chr(buf[pos] & 255)
                pos = pos + 1
                i = i + 1
            out.push(PbField(field_num=fnum, wire_type=2, ival=ln, sval=s))
        else:
            break
    return out

// gRPC Length-Prefixed Message Frame: [compressed(1 byte)][length(4 bytes BE)][protobuf payload]
fn grpc_encode_frame(&msg_bytes: vector[int], compressed: int = 0) -> vector[int]:
    n := len(msg_bytes)
    let out: vector[int] = []
    out.push(compressed & 255)
    out.push((n >> 24) & 255)
    out.push((n >> 16) & 255)
    out.push((n >> 8) & 255)
    out.push(n & 255)
    let mut i: int = 0
    while i < n:
        out.push(msg_bytes[i] & 255)
        i = i + 1
    return out

fn grpc_decode_frame(&frame: vector[int]) -> vector[int]:
    let out: vector[int] = []
    if len(frame) < 5: return out
    n := ((frame[1] & 255) << 24) | ((frame[2] & 255) << 16) | ((frame[3] & 255) << 8) | (frame[4] & 255)
    let mut i: int = 0
    while i < n and (5 + i) < len(frame):
        out.push(frame[5 + i] & 255)
        i = i + 1
    return out

fn grpc_wrap_http2_request(stream_id: int, service_method: string, &pb_payload: vector[int]) -> vector[int]:
    let names: vector[string] = [":method", ":scheme", ":path", "content-type", "te"]
    let vals: vector[string] = ["POST", "http", service_method, "application/grpc+proto", "trailers"]
    hdr := h2_build_headers_frame(stream_id, names, vals, 0, 1)
    gf := grpc_encode_frame(pb_payload, 0)
    // Encode DATA frame (type 0, END_STREAM flag 1)
    df := h2_encode_frame(0, 1, stream_id, gf)
    let mut i: int = 0
    while i < len(df):
        hdr.push(df[i])
        i = i + 1
    return hdr

model GrpcRouter:
    paths: vector[string]
    handler_ids: vector[int]

fn grpc_router_new() -> GrpcRouter:
    let ps: vector[string] = []
    let hs: vector[int] = []
    return GrpcRouter(paths=ps, handler_ids=hs)

fn grpc_register(&rt: GrpcRouter, full_path: string, handler_id: int):
    rt.paths.push(full_path)
    rt.handler_ids.push(handler_id)

fn grpc_resolve(&rt: GrpcRouter, full_path: string) -> int:
    let mut i: int = 0
    while i < len(rt.paths):
        if rt.paths[i] == full_path:
            return rt.handler_ids[i]
        i = i + 1
    return -1

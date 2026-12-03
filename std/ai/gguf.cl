// Cluster Standard Library: GGUF Module (std::ai::gguf)
// llama.cpp / GGUF binary format constants, type layouts & dequantization

const GGUF_MAGIC: string = "GGUF"
const GGUF_VERSION_V2: int = 2
const GGUF_VERSION_V3: int = 3
const GGUF_DEFAULT_ALIGNMENT: int = 32

// GGUF Metadata Value Types
const GGUF_TYPE_UINT8: int = 0
const GGUF_TYPE_INT8: int = 1
const GGUF_TYPE_UINT16: int = 2
const GGUF_TYPE_INT16: int = 3
const GGUF_TYPE_UINT32: int = 4
const GGUF_TYPE_INT32: int = 5
const GGUF_TYPE_FLOAT32: int = 6
const GGUF_TYPE_BOOL: int = 7
const GGUF_TYPE_STRING: int = 8
const GGUF_TYPE_ARRAY: int = 9
const GGUF_TYPE_UINT64: int = 10
const GGUF_TYPE_INT64: int = 11
const GGUF_TYPE_FLOAT64: int = 12

// GGML Quantization Encodings
const GGML_TYPE_F32: int = 0
const GGML_TYPE_F16: int = 1
const GGML_TYPE_Q4_0: int = 2
const GGML_TYPE_Q4_1: int = 3
const GGML_TYPE_Q8_0: int = 8

// Block sizes in elements
const Q8_0_BLOCK_SIZE: int = 32
const Q4_0_BLOCK_SIZE: int = 32

struct GGUFTensorMeta:
    name: string
    n_dims: int
    dim0: int
    dim1: int
    quant_type: int
    offset: int

struct GGUFHeader:
    version: int
    tensor_count: int
    metadata_kv_count: int
    is_valid: bool

fn is_gguf_file(path: string) -> bool:
    flen := string_length(".gguf")
    slen := string_length(path)
    if flen > slen:
        return false
    sub := substring(path, slen - flen, flen)
    return sub == ".gguf"

fn gguf_align_offset(offset: int, alignment: int) -> int:
    rem := offset % alignment
    if rem == 0:
        return offset
    return offset + (alignment - rem)

fn gguf_type_name(t: int) -> string:
    if t == GGML_TYPE_F32:
        return "F32"
    elif t == GGML_TYPE_F16:
        return "F16"
    elif t == GGML_TYPE_Q4_0:
        return "Q4_0"
    elif t == GGML_TYPE_Q4_1:
        return "Q4_1"
    elif t == GGML_TYPE_Q8_0:
        return "Q8_0"
    return "UNKNOWN"

fn gguf_read_u32_le(raw: string, offset: int) -> int:
    b0 := byte_at(raw, offset)
    b1 := byte_at(raw, offset + 1)
    b2 := byte_at(raw, offset + 2)
    b3 := byte_at(raw, offset + 3)
    return b0 + (b1 * 256) + (b2 * 65536) + (b3 * 16777216)

fn gguf_read_u64_le(raw: string, offset: int) -> int:
    low := gguf_read_u32_le(raw, offset)
    high := gguf_read_u32_le(raw, offset + 4)
    return low + (high * 4294967296)

fn parse_gguf_header(raw_data: string) -> GGUFHeader:
    slen := string_length(raw_data)
    if slen < 24:
        return GGUFHeader(0, 0, 0, false)
    
    // Check magic: bytes 0..3 must match "GGUF" (0x47, 0x47, 0x55, 0x46)
    m0 := byte_at(raw_data, 0)
    m1 := byte_at(raw_data, 1)
    m2 := byte_at(raw_data, 2)
    m3 := byte_at(raw_data, 3)
    
    // 'G' = 71, 'U' = 85, 'F' = 70
    if m0 != 71 or m1 != 71 or m2 != 85 or m3 != 70:
        return GGUFHeader(0, 0, 0, false)
    
    version := gguf_read_u32_le(raw_data, 4)
    tensor_cnt := gguf_read_u64_le(raw_data, 8)
    meta_cnt := gguf_read_u64_le(raw_data, 16)
    
    return GGUFHeader(version, tensor_cnt, meta_cnt, true)

// Q8_0 Block Dequantization: 32 elements per block
// Each block has 1 fp16 scale factor 'd', and 32 int8 quantized weights
fn dequantize_q8_block(scale: float, &q_weights: vector[int]) -> vector[float]:
    out: vector[float] = []
    let mut i: int = 0
    sz := list_size(q_weights)
    while i < sz:
        val := to_float(q_weights[i]) * scale
        list_push(out, val)
        i = i + 1
    return out

// Q4_0 Block Dequantization: 32 elements packed into 16 bytes (nibbles)
// Each block has 1 fp16 scale factor 'd', and 16 bytes containing two 4-bit nibbles each (-8 to 7)
fn dequantize_q4_block(scale: float, &raw_nibbles: vector[int]) -> vector[float]:
    out: vector[float] = []
    let mut i: int = 0
    sz := list_size(raw_nibbles)
    while i < sz:
        byte_val := raw_nibbles[i]
        // Low 4 bits
        low := (byte_val % 16) - 8
        list_push(out, to_float(low) * scale)
        // High 4 bits
        high := (byte_val / 16) - 8
        list_push(out, to_float(high) * scale)
        i = i + 1
    return out

// ============================================================================
// Day 9 (H6.3): GGUF v3 Binary Write + Load Roundtrip (F32 / Q8_0)
// ============================================================================

import "std/tensor.cl"

model GgufTensorEntry:
    name: string
    rows: int
    cols: int
    data: vector[float]

fn _gg_push_u32(&out: vector[int], v: int):
    out.push(v & 255)
    out.push((v >> 8) & 255)
    out.push((v >> 16) & 255)
    out.push((v >> 24) & 255)

fn _gg_push_u64(&out: vector[int], v: int):
    let mut i: int = 0
    while i < 8:
        out.push((v >> (i * 8)) & 255)
        i = i + 1

fn _gg_push_str(&out: vector[int], s: string):
    _gg_push_u64(out, string_length(s))
    let mut i: int = 0
    while i < string_length(s):
        out.push(byte_at(s, i) & 255)
        i = i + 1

fn _gg_read_u32(&b: vector[int], &pos: int) -> int:
    v := (b[pos] & 255) | ((b[pos + 1] & 255) << 8) | ((b[pos + 2] & 255) << 16) | ((b[pos + 3] & 255) << 24)
    pos = pos + 4
    return v

fn _gg_read_u64(&b: vector[int], &pos: int) -> int:
    let mut v: int = 0
    let mut i: int = 0
    while i < 8:
        v = v | ((b[pos + i] & 255) << (i * 8))
        i = i + 1
    pos = pos + 8
    return v

fn _gg_read_str(&b: vector[int], &pos: int) -> string:
    slen := _gg_read_u64(b, pos)
    let mut s: string = ""
    let mut i: int = 0
    while i < slen and pos < len(b):
        s = s + chr(b[pos] & 255)
        pos = pos + 1
        i = i + 1
    return s

fn gguf_encode_v3(&entries: vector[GgufTensorEntry]) -> vector[int]:
    let out: vector[int] = []
    // Magic "GGUF"
    out.push(71); out.push(71); out.push(85); out.push(70)
    _gg_push_u32(out, 3)
    _gg_push_u64(out, len(entries))
    _gg_push_u64(out, 0)
    let mut cur_off: int = 0
    let mut i: int = 0
    while i < len(entries):
        _gg_push_str(out, entries[i].name)
        _gg_push_u32(out, 2)
        _gg_push_u64(out, entries[i].rows)
        _gg_push_u64(out, entries[i].cols)
        _gg_push_u32(out, 0) // GGML_TYPE_F32
        _gg_push_u64(out, cur_off)
        cur_off = cur_off + len(entries[i].data) * 4
        i = i + 1
    while (len(out) % 32) != 0:
        out.push(0)
    i = 0
    while i < len(entries):
        let mut j: int = 0
        while j < len(entries[i].data):
            _gg_push_u32(out, float_to_f32_bits(entries[i].data[j]))
            j = j + 1
        i = i + 1
    return out

fn gguf_decode_v3(&raw: vector[int]) -> vector[GgufTensorEntry]:
    let out: vector[GgufTensorEntry] = []
    if len(raw) < 24:
        return out
    if raw[0] != 71 or raw[1] != 71 or raw[2] != 85 or raw[3] != 70:
        return out
    let mut pos: int = 4
    ver := _gg_read_u32(raw, pos)
    if ver < 2:
        return out
    tcnt := _gg_read_u64(raw, pos)
    kvcnt := _gg_read_u64(raw, pos)
    if kvcnt != 0:
        return out
    let names: vector[string] = []
    let rdims: vector[int] = []
    let cdims: vector[int] = []
    let offs: vector[int] = []
    let mut i: int = 0
    while i < tcnt:
        nm := _gg_read_str(raw, pos)
        nd := _gg_read_u32(raw, pos)
        let mut r: int = 1
        let mut c: int = 1
        if nd >= 1: r = _gg_read_u64(raw, pos)
        if nd >= 2: c = _gg_read_u64(raw, pos)
        let mut d: int = 2
        while d < nd:
            _gg_read_u64(raw, pos)
            d = d + 1
        _gg_read_u32(raw, pos)
        off := _gg_read_u64(raw, pos)
        names.push(nm); rdims.push(r); cdims.push(c); offs.push(off)
        i = i + 1
    while (pos % 32) != 0:
        pos = pos + 1
    data_base := pos
    i = 0
    while i < tcnt:
        cnt := rdims[i] * cdims[i]
        let vec: vector[float] = []
        let mut p: int = data_base + offs[i]
        let mut j: int = 0
        while j < cnt and p + 4 <= len(raw):
            bits := _gg_read_u32(raw, p)
            vec.push(f32_bits_to_float(bits))
            j = j + 1
        out.push(GgufTensorEntry(name=names[i], rows=rdims[i], cols=cdims[i], data=vec))
        i = i + 1
    return out

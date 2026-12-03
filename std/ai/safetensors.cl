// Cluster Standard Library: SafeTensors Module (std::ai::safetensors)
// Pure SafeTensors Header & Weight Offset Specification

const SAFETENSORS_MAGIC_LEN: int = 8

struct SafeTensorEntry:
    name: string
    dtype: string
    shape_dim0: int
    shape_dim1: int
    data_start: int
    data_end: int

fn is_safetensors_file(path: string) -> bool:
    flen := string_length(".safetensors")
    slen := string_length(path)
    if flen > slen:
        return false
    sub := substring(path, slen - flen, flen)
    return sub == ".safetensors"

fn safetensors_header_aligned(len: int) -> int:
    rem := (8 - ((8 + len) % 8)) % 8
    return len + rem

fn safetensors_dtype_size(dtype: string) -> int:
    if dtype == "F32" or dtype == "float32":
        return 4
    elif dtype == "F16" or dtype == "float16" or dtype == "BF16" or dtype == "bfloat16":
        return 2
    elif dtype == "I8" or dtype == "int8" or dtype == "U8" or dtype == "uint8":
        return 1
    return 4

fn safetensors_element_count(dim0: int, dim1: int) -> int:
    let mut d0: int = dim0
    if d0 <= 0:
        d0 = 1
    let mut d1: int = dim1
    if d1 <= 0:
        d1 = 1
    return d0 * d1

fn safetensors_byte_size(dim0: int, dim1: int, dtype: string) -> int:
    return safetensors_element_count(dim0, dim1) * safetensors_dtype_size(dtype)

// ============================================================================
// Day 9 (H6.3): Binary SafeTensors Save & Load (F32 Little-Endian Spec)
// Header: [u64_le json_len][JSON metadata][raw float32 little-endian payload]
// ============================================================================

import "std/tensor.cl"
import "std/json.cl"

model SafeTensorBlob:
    name: string
    rows: int
    cols: int
    data: vector[float]

fn _st_push_u64_le(&out: vector[int], v: int):
    let mut i: int = 0
    while i < 8:
        out.push((v >> (i * 8)) & 255)
        i = i + 1

fn _st_push_u32_le(&out: vector[int], v: int):
    out.push(v & 255)
    out.push((v >> 8) & 255)
    out.push((v >> 16) & 255)
    out.push((v >> 24) & 255)

fn _st_read_u64_le(&b: vector[int], off: int) -> int:
    let mut v: int = 0
    let mut i: int = 0
    while i < 8:
        v = v | ((b[off + i] & 255) << (i * 8))
        i = i + 1
    return v

fn _st_read_u32_le(&b: vector[int], off: int) -> int:
    return (b[off] & 255) | ((b[off + 1] & 255) << 8) | ((b[off + 2] & 255) << 16) | ((b[off + 3] & 255) << 24)

fn safetensors_encode_bytes(&blobs: vector[SafeTensorBlob]) -> vector[int]:
    q := chr(34)
    lb := chr(123)
    rb := chr(125)
    let mut hdr: string = lb
    let mut data_off: int = 0
    let mut i: int = 0
    while i < len(blobs):
        if i > 0: hdr = hdr + ","
        nbytes := len(blobs[i].data) * 4
        hdr = hdr + q + blobs[i].name + q + ":" + lb
        hdr = hdr + q + "dtype" + q + ":" + q + "F32" + q + ","
        hdr = hdr + q + "shape" + q + ":[" + str(blobs[i].rows) + "," + str(blobs[i].cols) + "],"
        hdr = hdr + q + "data_offsets" + q + ":[" + str(data_off) + "," + str(data_off + nbytes) + "]" + rb
        data_off = data_off + nbytes
        i = i + 1
    hdr = hdr + rb
    while (string_length(hdr) % 8) != 0:
        hdr = hdr + " "

    let out: vector[int] = []
    _st_push_u64_le(out, string_length(hdr))
    i = 0
    while i < string_length(hdr):
        out.push(byte_at(hdr, i) & 255)
        i = i + 1
    i = 0
    while i < len(blobs):
        let mut j: int = 0
        while j < len(blobs[i].data):
            _st_push_u32_le(out, float_to_f32_bits(blobs[i].data[j]))
            j = j + 1
        i = i + 1
    return out

fn safetensors_save_binary(path: string, &blobs: vector[SafeTensorBlob]) -> int:
    raw := safetensors_encode_bytes(blobs)
    return file_write_bytes(path, raw)

fn safetensors_decode_bytes(&raw: vector[int]) -> vector[SafeTensorBlob]:
    let out: vector[SafeTensorBlob] = []
    if len(raw) < 10:
        return out
    hdr_len := _st_read_u64_le(raw, 0)
    if 8 + hdr_len > len(raw):
        return out
    let mut hdr_s: string = ""
    let mut i: int = 0
    while i < hdr_len:
        hdr_s = hdr_s + chr(raw[8 + i] & 255)
        i = i + 1
    data_base := 8 + hdr_len
    doc := json_parse(hdr_s)
    if doc.ok == 0 or doc.root < 0:
        return out
    i = 0
    en := list_size(doc.edge_parent)
    while i < en:
        if doc.edge_parent[i] == doc.root:
            nm := doc.edge_key[i]
            if nm != "__metadata__":
                ent := doc.edge_child[i]
                shp := doc.jget(ent, "shape")
                offs := doc.jget(ent, "data_offsets")
                let mut r: int = 1
                let mut c: int = 1
                if doc.arr_len(shp) >= 2:
                    r = doc.as_int(doc.at(shp, 0))
                    c = doc.as_int(doc.at(shp, 1))
                elif doc.arr_len(shp) == 1:
                    r = 1
                    c = doc.as_int(doc.at(shp, 0))
                s0 := doc.as_int(doc.at(offs, 0))
                s1 := doc.as_int(doc.at(offs, 1))
                let vec: vector[float] = []
                let mut p: int = data_base + s0
                end_p := data_base + s1
                while p + 4 <= end_p and p + 4 <= len(raw):
                    bits := _st_read_u32_le(raw, p)
                    vec.push(f32_bits_to_float(bits))
                    p = p + 4
                out.push(SafeTensorBlob(name=nm, rows=r, cols=c, data=vec))
        i = i + 1
    return out

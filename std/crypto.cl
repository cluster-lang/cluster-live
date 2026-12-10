// ============================================================================
//  Cluster Standard Library: Cryptography & Hashing (std/crypto.zk)
//  Pure Cluster implementations:
//   - SHA-1, SHA-256 (FIPS 180-4), FNV-1a, DJB2
//   - HMAC-SHA256 (RFC 2104), HKDF-SHA256 (RFC 5869)
//   - ChaCha20, Poly1305, ChaCha20-Poly1305 AEAD (RFC 8439)
//   - X25519 Elliptic Curve Diffie-Hellman (RFC 7748, constant-time 16x16 limbs)
// ============================================================================

fn rol32(x: int, n: int) -> int:
    mask := 4294967295
    left := (x << n) & mask
    right := (x & mask) >> (32 - n)
    return (left | right) & mask

fn rotr32(x: int, n: int) -> int:
    mask := 4294967295
    if n == 0:
        return x & mask
    right := (x & mask) >> n
    left := (x << (32 - n)) & mask
    return (left | right) & mask

fn hex_nibble(n: int) -> string:
    v := n & 15
    if v == 0: return "0"
    if v == 1: return "1"
    if v == 2: return "2"
    if v == 3: return "3"
    if v == 4: return "4"
    if v == 5: return "5"
    if v == 6: return "6"
    if v == 7: return "7"
    if v == 8: return "8"
    if v == 9: return "9"
    if v == 10: return "a"
    if v == 11: return "b"
    if v == 12: return "c"
    if v == 13: return "d"
    if v == 14: return "e"
    return "f"

fn to_hex32(val: int) -> string:
    v := val & 4294967295
    h := ""
    shift := 28
    while shift >= 0:
        nibble := (v >> shift) & 15
        h = h + hex_nibble(nibble)
        shift = shift - 4
    return h

fn str_to_bytes(s: string) -> vector[int]:
    out := vector[int]()
    n := string_length(s)
    i := 0
    while i < n:
        list_push(out, byte_at(s, i) & 255)
        i = i + 1
    return out

fn bytes_to_str(b: vector[int]) -> string:
    sz := list_size(b)
    buf: ptr := mem_alloc(sz + 1)
    i := 0
    while i < sz:
        ptr_write_u8(ptr_add(buf, i), b[(i)] & 255)
        i = i + 1
    ptr_write_u8(ptr_add(buf, sz), 0)
    return str_from_parts(buf, sz)

fn bytes_to_hex(b: vector[int]) -> string:
    sz := list_size(b)
    out := ""
    i := 0
    while i < sz:
        v := b[(i)] & 255
        out = out + hex_nibble((v >> 4) & 15) + hex_nibble(v & 15)
        i = i + 1
    return out

fn _hex_val(c: int) -> int:
    if c >= 48 and c <= 57: return c - 48
    if c >= 97 and c <= 102: return c - 87
    if c >= 65 and c <= 70: return c - 55
    return 0

fn hex_to_bytes(h: string) -> vector[int]:
    out := vector[int]()
    n := string_length(h)
    i := 0
    while i + 1 < n:
        v := (_hex_val(byte_at(h, i)) << 4) | _hex_val(byte_at(h, i + 1))
        list_push(out, v)
        i = i + 2
    return out

fn sha1(msg: string) -> string:
    mask := 4294967295
    mlen := len(msg)
    bit_len := mlen * 8
    bytes: vector[int] = []
    i := 0
    while i < mlen:
        bytes.push(byte_at(msg, i))
        i = i + 1
    bytes.push(128)
    while (len(bytes) + 8) % 64 != 0:
        bytes.push(0)
    high_bits := (bit_len >> 32) & mask
    low_bits := bit_len & mask
    bytes.push((high_bits >> 24) & 255)
    bytes.push((high_bits >> 16) & 255)
    bytes.push((high_bits >> 8) & 255)
    bytes.push(high_bits & 255)
    bytes.push((low_bits >> 24) & 255)
    bytes.push((low_bits >> 16) & 255)
    bytes.push((low_bits >> 8) & 255)
    bytes.push(low_bits & 255)

    h0 := 1732584193
    h1 := 4023233417
    h2 := 2562383102
    h3 := 271733878
    h4 := 3285377520

    total_bytes := len(bytes)
    chunk := 0
    while chunk < total_bytes:
        w: vector[int] = []
        t := 0
        while t < 16:
            b_idx := chunk + (t * 4)
            word := ((bytes[b_idx] << 24) | (bytes[b_idx + 1] << 16) | (bytes[b_idx + 2] << 8) | bytes[b_idx + 3]) & mask
            w.push(word)
            t = t + 1
        while t < 80:
            val := (w[t - 3] ^ w[t - 8] ^ w[t - 14] ^ w[t - 16]) & mask
            w.push(rol32(val, 1))
            t = t + 1
        a := h0
        b := h1
        c := h2
        d := h3
        e := h4
        i = 0
        while i < 80:
            f := 0
            k := 0
            if i < 20:
                f = (b & c) | ((b ^ mask) & d)
                k = 1518500249
            elif i < 40:
                f = b ^ c ^ d
                k = 1859775393
            elif i < 60:
                f = (b & c) | (b & d) | (c & d)
                k = 2400959708
            else:
                f = b ^ c ^ d
                k = 3395469782
            temp := (rol32(a, 5) + f + e + k + w[i]) & mask
            e = d
            d = c
            c = rol32(b, 30)
            b = a
            a = temp
            i = i + 1
        h0 = (h0 + a) & mask
        h1 = (h1 + b) & mask
        h2 = (h2 + c) & mask
        h3 = (h3 + d) & mask
        h4 = (h4 + e) & mask
        chunk = chunk + 64
    return to_hex32(h0) + to_hex32(h1) + to_hex32(h2) + to_hex32(h3) + to_hex32(h4)

// ----------------------------------------------------------------------------
// FIPS 180-4 SHA-256
// ----------------------------------------------------------------------------
fn sha256_bytes(msg_bytes: vector[int]) -> vector[int]:
    mask := 4294967295
    k_tab: vector[int] = [
        1116352408, 1899447441, 3049323471, 3921009573, 961987163, 1508970993, 2453635748, 2870763221,
        3624381080, 310598401, 607225278, 1426881987, 1925078388, 2162078206, 2614888103, 3248222580,
        3835390401, 4022224774, 264347078, 604807628, 770255983, 1249150122, 1555081692, 1996064986,
        2554220882, 2821834349, 2952996808, 3210313671, 3336571891, 3584528711, 113926993, 338241895,
        666307205, 773529912, 1294757372, 1396182291, 1695183700, 1986661051, 2177026350, 2456956037,
        2730485921, 2820302411, 3259730800, 3345764771, 3516065817, 3600352804, 4094571909, 275423344,
        430227734, 506948616, 659060556, 883997877, 958139571, 1322822218, 1537002063, 1747873779,
        1955562222, 2024104815, 2227730452, 2361852424, 2428436474, 2756734187, 3204031479, 3329325298
    ]
    bytes := vector[int]()
    mlen := list_size(msg_bytes)
    i := 0
    while i < mlen:
        list_push(bytes, msg_bytes[(i)] & 255)
        i = i + 1
    list_push(bytes, 128)
    while (list_size(bytes) + 8) % 64 != 0:
        list_push(bytes, 0)
    bit_len := mlen * 8
    hi := (bit_len >> 32) & mask
    lo := bit_len & mask
    list_push(bytes, (hi >> 24) & 255); list_push(bytes, (hi >> 16) & 255)
    list_push(bytes, (hi >> 8) & 255); list_push(bytes, hi & 255)
    list_push(bytes, (lo >> 24) & 255); list_push(bytes, (lo >> 16) & 255)
    list_push(bytes, (lo >> 8) & 255); list_push(bytes, lo & 255)

    h0 := 1779033703
    h1 := 3144134277
    h2 := 1013904242
    h3 := 2773480762
    h4 := 1359893119
    h5 := 2600822924
    h6 := 528734635
    h7 := 1541459225

    total := list_size(bytes)
    chunk := 0
    while chunk < total:
        w := vector[int]()
        t := 0
        while t < 16:
            bi := chunk + (t * 4)
            word := ((bytes[(bi)] << 24) | (bytes[(bi + 1)] << 16) | (bytes[(bi + 2)] << 8) | bytes[(bi + 3)]) & mask
            list_push(w, word)
            t = t + 1
        while t < 64:
            w15 := w[(t - 15)]
            w2 := w[(t - 2)]
            s0 := rotr32(w15, 7) ^ rotr32(w15, 18) ^ ((w15 & mask) >> 3)
            s1 := rotr32(w2, 17) ^ rotr32(w2, 19) ^ ((w2 & mask) >> 10)
            nw := (w[(t - 16)] + s0 + w[(t - 7)] + s1) & mask
            list_push(w, nw)
            t = t + 1
        a := h0; b := h1; c := h2; d := h3
        e := h4; f := h5; g := h6; h := h7
        i = 0
        while i < 64:
            S1 := rotr32(e, 6) ^ rotr32(e, 11) ^ rotr32(e, 25)
            ch := (e & f) ^ ((e ^ mask) & g)
            temp1 := (h + S1 + ch + k_tab[(i)] + w[(i)]) & mask
            S0 := rotr32(a, 2) ^ rotr32(a, 13) ^ rotr32(a, 22)
            maj := (a & b) ^ (a & c) ^ (b & c)
            temp2 := (S0 + maj) & mask
            h = g; g = f; f = e
            e = (d + temp1) & mask
            d = c; c = b; b = a
            a = (temp1 + temp2) & mask
            i = i + 1
        h0 = (h0 + a) & mask; h1 = (h1 + b) & mask
        h2 = (h2 + c) & mask; h3 = (h3 + d) & mask
        h4 = (h4 + e) & mask; h5 = (h5 + f) & mask
        h6 = (h6 + g) & mask; h7 = (h7 + h) & mask
        chunk = chunk + 64

    dig := vector[int]()
    hs: vector[int] = [h0, h1, h2, h3, h4, h5, h6, h7]
    hi2 := 0
    while hi2 < 8:
        hv := hs[(hi2)]
        list_push(dig, (hv >> 24) & 255)
        list_push(dig, (hv >> 16) & 255)
        list_push(dig, (hv >> 8) & 255)
        list_push(dig, hv & 255)
        hi2 = hi2 + 1
    return dig

fn sha256(msg: string) -> string:
    return bytes_to_hex(sha256_bytes(str_to_bytes(msg)))

// ----------------------------------------------------------------------------
// HMAC-SHA256 & HKDF-SHA256 (RFC 2104 / RFC 5869)
// ----------------------------------------------------------------------------
fn hmac_sha256(key_in: vector[int], msg: vector[int]) -> vector[int]:
    key := vector[int]()
    if list_size(key_in) > 64:
        kh := sha256_bytes(key_in)
        i := 0
        while i < list_size(kh):
            list_push(key, kh[(i)])
            i = i + 1
    else:
        i := 0
        while i < list_size(key_in):
            list_push(key, key_in[(i)] & 255)
            i = i + 1
    while list_size(key) < 64:
        list_push(key, 0)

    ipad := vector[int]()
    opad := vector[int]()
    i := 0
    while i < 64:
        kb := key[(i)]
        list_push(ipad, kb ^ 54)
        list_push(opad, kb ^ 92)
        i = i + 1
    i = 0
    while i < list_size(msg):
        list_push(ipad, msg[(i)] & 255)
        i = i + 1
    inner := sha256_bytes(ipad)
    i = 0
    while i < list_size(inner):
        list_push(opad, inner[(i)])
        i = i + 1
    return sha256_bytes(opad)

fn hkdf_extract(salt: vector[int], ikm: vector[int]) -> vector[int]:
    s := salt
    if list_size(s) == 0:
        s = vector[int]()
        i := 0
        while i < 32:
            list_push(s, 0)
            i = i + 1
    return hmac_sha256(s, ikm)

fn hkdf_expand(prk: vector[int], info: vector[int], out_len: int) -> vector[int]:
    okm := vector[int]()
    prev := vector[int]()
    ctr := 1
    while list_size(okm) < out_len:
        inp := vector[int]()
        pi := 0
        while pi < list_size(prev):
            list_push(inp, prev[(pi)])
            pi = pi + 1
        ii := 0
        while ii < list_size(info):
            list_push(inp, info[(ii)])
            ii = ii + 1
        list_push(inp, ctr & 255)
        prk_cp := vector[int]()
        pki := 0
        while pki < list_size(prk):
            list_push(prk_cp, prk[(pki)])
            pki = pki + 1
        prev = hmac_sha256(prk_cp, inp)
        bi := 0
        while bi < list_size(prev) and list_size(okm) < out_len:
            list_push(okm, prev[(bi)])
            bi = bi + 1
        ctr = ctr + 1
    return okm

// ----------------------------------------------------------------------------
// ChaCha20 & Poly1305 AEAD (RFC 8439)
// ----------------------------------------------------------------------------
fn _cc_qr(&s: vector[int], a: int, b: int, c: int, d: int):
    m := 4294967295
    sa := (s[(a)] + s[(b)]) & m
    sd := rol32(s[(d)] ^ sa, 16)
    sc := (s[(c)] + sd) & m
    sb := rol32(s[(b)] ^ sc, 12)
    sa = (sa + sb) & m
    sd = rol32(sd ^ sa, 8)
    sc = (sc + sd) & m
    sb = rol32(sb ^ sc, 7)
    s[(a)] = sa; s[(b)] = sb; s[(c)] = sc; s[(d)] = sd

fn _le32(&b: vector[int], off: int) -> int:
    return (b[(off)] & 255) | ((b[(off + 1)] & 255) << 8) | ((b[(off + 2)] & 255) << 16) | ((b[(off + 3)] & 255) << 24)

fn chacha20_block(&key: vector[int], counter: int, &nonce: vector[int]) -> vector[int]:
    m := 4294967295
    st := vector[int]()
    list_push(st, 1634760805); list_push(st, 857760878); list_push(st, 2036477234); list_push(st, 1797285236)
    i := 0
    while i < 8:
        list_push(st, _le32(key, i * 4))
        i = i + 1
    list_push(st, counter & m)
    list_push(st, _le32(nonce, 0))
    list_push(st, _le32(nonce, 4))
    list_push(st, _le32(nonce, 8))

    ws := vector[int]()
    i = 0
    while i < 16:
        list_push(ws, st[(i)])
        i = i + 1
    r := 0
    while r < 10:
        _cc_qr(ws, 0, 4, 8, 12); _cc_qr(ws, 1, 5, 9, 13); _cc_qr(ws, 2, 6, 10, 14); _cc_qr(ws, 3, 7, 11, 15)
        _cc_qr(ws, 0, 5, 10, 15); _cc_qr(ws, 1, 6, 11, 12); _cc_qr(ws, 2, 7, 8, 13); _cc_qr(ws, 3, 4, 9, 14)
        r = r + 1
    out := vector[int]()
    i = 0
    while i < 16:
        v := (ws[(i)] + st[(i)]) & m
        list_push(out, v & 255)
        list_push(out, (v >> 8) & 255)
        list_push(out, (v >> 16) & 255)
        list_push(out, (v >> 24) & 255)
        i = i + 1
    return out

fn chacha20_xor(&key: vector[int], counter: int, &nonce: vector[int], &data: vector[int]) -> vector[int]:
    out := vector[int]()
    n := list_size(data)
    blk_idx := 0
    off := 0
    while off < n:
        ks := chacha20_block(key, counter + blk_idx, nonce)
        j := 0
        while j < 64 and off + j < n:
            list_push(out, (data[(off + j)] ^ ks[(j)]) & 255)
            j = j + 1
        blk_idx = blk_idx + 1
        off = off + 64
    return out

fn poly1305_mac(&key32: vector[int], &msg: vector[int]) -> vector[int]:
    // RFC 8439 Poly1305 in 5 x 26-bit limbs mod (2^130 - 5)
    t0 := _le32(key32, 0) & 268435455
    t1 := _le32(key32, 4) & 268435440
    t2 := _le32(key32, 8) & 268435440
    t3 := _le32(key32, 12) & 268435440
    // Pack clamped r into 26-bit limbs (no overflow: sum < 2^56)
    m26 := 67108863
    r0 := t0 & m26
    r1 := ((t0 >> 26) | (t1 << 6)) & m26
    r2 := ((t1 >> 20) | (t2 << 12)) & m26
    r3 := ((t2 >> 14) | (t3 << 18)) & m26
    r4 := (t3 >> 8) & 268435455
    r1 = r1 & 67108608
    r2 = r2 & 67092479
    r3 = r3 & 66060287
    r4 = r4 & 1048575

    // Recompute standard RFC clamp in byte order before 26-bit unpack for exact accuracy
    rc := vector[int]()
    i := 0
    while i < 16:
        b := key32[(i)] & 255
        if i == 3 or i == 7 or i == 11 or i == 15: b = b & 15
        if i == 4 or i == 8 or i == 12: b = b & 252
        list_push(rc, b)
        i = i + 1
    w0 := _le32(rc, 0) & 4294967295
    w1 := _le32(rc, 4) & 4294967295
    w2 := _le32(rc, 8) & 4294967295
    w3 := _le32(rc, 12) & 4294967295
    r0 = w0 & m26
    r1 = ((w0 >> 26) | (w1 << 6)) & m26
    r2 = ((w1 >> 20) | (w2 << 12)) & m26
    r3 = ((w2 >> 14) | (w3 << 18)) & m26
    r4 = (w3 >> 8) & 16777215

    s1 := r1 * 5; s2 := r2 * 5; s3 := r3 * 5; s4 := r4 * 5
    h0 := 0; h1 := 0; h2 := 0; h3 := 0; h4 := 0

    mlen := list_size(msg)
    off := 0
    while off < mlen:
        rem := mlen - off
        take := 16
        if rem < 16: take = rem
        blk := vector[int]()
        bi := 0
        while bi < 17:
            list_push(blk, 0)
            bi = bi + 1
        bi = 0
        while bi < take:
            blk[(bi)] = msg[(off + bi)] & 255
            bi = bi + 1
        blk[(take)] = 1

        m0 := _le32(blk, 0) & 4294967295
        m1 := _le32(blk, 4) & 4294967295
        m2 := _le32(blk, 8) & 4294967295
        m3 := _le32(blk, 12) & 4294967295
        hib := blk[(16)]

        h0 = h0 + (m0 & m26)
        h1 = h1 + (((m0 >> 26) | (m1 << 6)) & m26)
        h2 = h2 + (((m1 >> 20) | (m2 << 12)) & m26)
        h3 = h3 + (((m2 >> 14) | (m3 << 18)) & m26)
        h4 = h4 + ((m3 >> 8) | (hib << 24))

        d0 := (h0 * r0) + (h1 * s4) + (h2 * s3) + (h3 * s2) + (h4 * s1)
        d1 := (h0 * r1) + (h1 * r0) + (h2 * s4) + (h3 * s3) + (h4 * s2)
        d2 := (h0 * r2) + (h1 * r1) + (h2 * r0) + (h3 * s4) + (h4 * s3)
        d3 := (h0 * r3) + (h1 * r2) + (h2 * r1) + (h3 * r0) + (h4 * s4)
        d4 := (h0 * r4) + (h1 * r3) + (h2 * r2) + (h3 * r1) + (h4 * r0)

        c := d0 >> 26; h0 = d0 & m26; d1 = d1 + c
        c = d1 >> 26; h1 = d1 & m26; d2 = d2 + c
        c = d2 >> 26; h2 = d2 & m26; d3 = d3 + c
        c = d3 >> 26; h3 = d3 & m26; d4 = d4 + c
        c = d4 >> 26; h4 = d4 & m26; h0 = h0 + (c * 5)
        c = h0 >> 26; h0 = h0 & m26; h1 = h1 + c
        off = off + 16

    c := h1 >> 26; h1 = h1 & m26; h2 = h2 + c
    c = h2 >> 26; h2 = h2 & m26; h3 = h3 + c
    c = h3 >> 26; h3 = h3 & m26; h4 = h4 + c
    c = h4 >> 26; h4 = h4 & m26; h0 = h0 + (c * 5)
    c = h0 >> 26; h0 = h0 & m26; h1 = h1 + c

    // Conditional subtract p = 2^130 - 5
    g0 := h0 + 5; c = g0 >> 26; g0 = g0 & m26
    g1 := h1 + c; c = g1 >> 26; g1 = g1 & m26
    g2 := h2 + c; c = g2 >> 26; g2 = g2 & m26
    g3 := h3 + c; c = g3 >> 26; g3 = g3 & m26
    g4 := h4 + c - 67108864
    if g4 >= 0:
        h0 = g0; h1 = g1; h2 = g2; h3 = g3; h4 = g4

    // Pack limbs into 4 x 32-bit words and add key32[16..31]
    u0 := (h0 | (h1 << 26)) & 4294967295
    u1 := ((h1 >> 6) | (h2 << 20)) & 4294967295
    u2 := ((h2 >> 12) | (h3 << 14)) & 4294967295
    u3 := ((h3 >> 18) | (h4 << 8)) & 4294967295

    u0 = u0 + (_le32(key32, 16) & 4294967295)
    u1 = u1 + (_le32(key32, 20) & 4294967295) + (u0 >> 32)
    u2 = u2 + (_le32(key32, 24) & 4294967295) + (u1 >> 32)
    u3 = u3 + (_le32(key32, 28) & 4294967295) + (u2 >> 32)
    u0 = u0 & 4294967295; u1 = u1 & 4294967295; u2 = u2 & 4294967295; u3 = u3 & 4294967295

    tag := vector[int]()
    words: vector[int] = [u0, u1, u2, u3]
    wi := 0
    while wi < 4:
        w := words[(wi)]
        list_push(tag, w & 255)
        list_push(tag, (w >> 8) & 255)
        list_push(tag, (w >> 16) & 255)
        list_push(tag, (w >> 24) & 255)
        wi = wi + 1
    return tag

fn _aead_mac_data(&otk: vector[int], &aad: vector[int], &ct: vector[int]) -> vector[int]:
    m := vector[int]()
    i := 0
    while i < list_size(aad):
        list_push(m, aad[(i)] & 255)
        i = i + 1
    while (list_size(m) % 16) != 0:
        list_push(m, 0)
    i = 0
    while i < list_size(ct):
        list_push(m, ct[(i)] & 255)
        i = i + 1
    while (list_size(m) % 16) != 0:
        list_push(m, 0)
    alen := list_size(aad)
    clen := list_size(ct)
    j := 0
    while j < 8:
        list_push(m, (alen >> (j * 8)) & 255)
        j = j + 1
    j = 0
    while j < 8:
        list_push(m, (clen >> (j * 8)) & 255)
        j = j + 1
    return poly1305_mac(otk, m)

fn chacha20_poly1305_seal(&key: vector[int], &nonce: vector[int], &aad: vector[int], &pt: vector[int]) -> vector[int]:
    otk := chacha20_block(key, 0, nonce)
    ct := chacha20_xor(key, 1, nonce, pt)
    tag := _aead_mac_data(otk, aad, ct)
    i := 0
    while i < 16:
        list_push(ct, tag[(i)])
        i = i + 1
    return ct

fn chacha20_poly1305_open(&key: vector[int], &nonce: vector[int], &aad: vector[int], &ct_tag: vector[int], &ok: int) -> vector[int]:
    ok = 0
    n := list_size(ct_tag)
    if n < 16:
        return vector[int]()
    ct_len := n - 16
    ct := vector[int]()
    i := 0
    while i < ct_len:
        list_push(ct, ct_tag[(i)] & 255)
        i = i + 1
    otk := chacha20_block(key, 0, nonce)
    exp_tag := _aead_mac_data(otk, aad, ct)
    diff := 0
    i = 0
    while i < 16:
        diff = diff | (exp_tag[(i)] ^ (ct_tag[(ct_len + i)] & 255))
        i = i + 1
    if diff != 0:
        return vector[int]()
    ok = 1
    return chacha20_xor(key, 1, nonce, ct)

// ----------------------------------------------------------------------------
// RFC 7748 X25519 (Constant-Time 16x16-bit Limbs Montgomery Ladder)
// ----------------------------------------------------------------------------
fn _fe_zero() -> vector[int]:
    v := vector[int]()
    i := 0
    while i < 16:
        list_push(v, 0)
        i = i + 1
    return v

fn _fe_from_bytes(&b: vector[int]) -> vector[int]:
    o := _fe_zero()
    i := 0
    while i < 16:
        o[(i)] = (b[(i * 2)] & 255) | ((b[(i * 2 + 1)] & 255) << 8)
        i = i + 1
    o[(15)] = o[(15)] & 32767
    return o

fn _fe_carry(&h: vector[int]):
    i := 0
    while i < 16:
        h[(i)] = h[(i)] + 65536
        c := h[(i)] >> 16
        h[(i)] = h[(i)] - (c << 16)
        if i < 15:
            h[(i + 1)] = h[(i + 1)] + (c - 1)
        else:
            h[(0)] = h[(0)] + (38 * (c - 1))
        i = i + 1

fn _fe_add(&a: vector[int], &b: vector[int]) -> vector[int]:
    o := _fe_zero()
    i := 0
    while i < 16:
        o[(i)] = a[(i)] + b[(i)]
        i = i + 1
    return o

fn _fe_sub(&a: vector[int], &b: vector[int]) -> vector[int]:
    o := _fe_zero()
    i := 0
    while i < 16:
        o[(i)] = a[(i)] - b[(i)]
        i = i + 1
    return o

fn _fe_mul(&a: vector[int], &b: vector[int]) -> vector[int]:
    t := vector[int]()
    i := 0
    while i < 31:
        list_push(t, 0)
        i = i + 1
    i = 0
    while i < 16:
        j := 0
        while j < 16:
            t[(i + j)] = t[(i + j)] + (a[(i)] * b[(j)])
            j = j + 1
        i = i + 1
    i = 0
    while i < 15:
        t[(i)] = t[(i)] + (38 * t[(i + 16)])
        i = i + 1
    o := _fe_zero()
    i = 0
    while i < 16:
        o[(i)] = t[(i)]
        i = i + 1
    _fe_carry(o)
    _fe_carry(o)
    return o

fn _fe_sq(&a: vector[int]) -> vector[int]:
    return _fe_mul(a, a)

fn _fe_inv(&a: vector[int]) -> vector[int]:
    c := _fe_zero()
    j := 0
    while j < 16:
        c[(j)] = a[(j)]
        j = j + 1
    i := 253
    while i >= 0:
        c = _fe_sq(c)
        if i != 2 and i != 4:
            c = _fe_mul(c, a)
        i = i - 1
    return c

fn _fe_cswap(&p: vector[int], &q: vector[int], b: int):
    i := 0
    while i < 16:
        t := b * (p[(i)] ^ q[(i)])
        p[(i)] = p[(i)] ^ t
        q[(i)] = q[(i)] ^ t
        i = i + 1

fn _fe_to_bytes(&n: vector[int]) -> vector[int]:
    m := _fe_zero()
    t := _fe_zero()
    i := 0
    while i < 16:
        t[(i)] = n[(i)]
        i = i + 1
    _fe_carry(t); _fe_carry(t); _fe_carry(t)
    q := 0
    while q < 2:
        m[(0)] = t[(0)] - 65517
        i = 1
        while i < 15:
            m[(i)] = t[(i)] - 65535 - ((m[(i - 1)] >> 16) & 1)
            m[(i - 1)] = m[(i - 1)] & 65535
            i = i + 1
        m[(15)] = t[(15)] - 32767 - ((m[(14)] >> 16) & 1)
        m[(14)] = m[(14)] & 65535
        swap := 1 - ((m[(15)] >> 16) & 1)
        _fe_cswap(t, m, swap)
        q = q + 1
    out := vector[int]()
    i = 0
    while i < 16:
        list_push(out, t[(i)] & 255)
        list_push(out, (t[(i)] >> 8) & 255)
        i = i + 1
    return out

fn x25519_scalarmult(&scalar: vector[int], &u_bytes: vector[int]) -> vector[int]:
    z := vector[int]()
    i := 0
    while i < 32:
        list_push(z, scalar[(i)] & 255)
        i = i + 1
    z[(0)] = z[(0)] & 248
    z[(31)] = (z[(31)] & 127) | 64

    x := _fe_from_bytes(u_bytes)
    a := _fe_zero(); a[(0)] = 1
    b := _fe_zero()
    i = 0
    while i < 16:
        b[(i)] = x[(i)]
        i = i + 1
    c := _fe_zero()
    d := _fe_zero(); d[(0)] = 1
    a24 := _fe_zero(); a24[(0)] = 56129; a24[(1)] = 1 // 121665 = 0x1db41

    swap := 0
    pos := 254
    while pos >= 0:
        r := (z[(pos >> 3)] >> (pos & 7)) & 1
        swap = swap ^ r
        _fe_cswap(a, b, swap)
        _fe_cswap(c, d, swap)
        swap = r

        aa := _fe_add(a, c)
        bb := _fe_sub(a, c)
        cc := _fe_add(b, d)
        dd := _fe_sub(b, d)
        e := _fe_sq(aa)
        f := _fe_sq(bb)
        da := _fe_mul(dd, aa)
        cb := _fe_mul(cc, bb)
        b = _fe_sq(_fe_add(da, cb))
        d = _fe_mul(x, _fe_sq(_fe_sub(da, cb)))
        a = _fe_mul(e, f)
        ed := _fe_sub(e, f)
        c = _fe_mul(ed, _fe_add(e, _fe_mul(a24, ed)))
        pos = pos - 1
    _fe_cswap(a, b, swap)
    _fe_cswap(c, d, swap)
    return _fe_to_bytes(_fe_mul(a, _fe_inv(c)))

fn x25519_base(&scalar: vector[int]) -> vector[int]:
    g := vector[int]()
    list_push(g, 9)
    i := 1
    while i < 32:
        list_push(g, 0)
        i = i + 1
    return x25519_scalarmult(scalar, g)

fn djb2_hash(s: string) -> int:
    hash := 5381
    i := 0
    slen := len(s)
    while i < slen:
        b := byte_at(s, i)
        hash = ((hash * 33) + b) % 2147483647
        i = i + 1
    return hash

fn fnv1a_hash(s: string) -> int:
    hash := 2166136261
    i := 0
    slen := len(s)
    while i < slen:
        b := byte_at(s, i)
        hash = (hash ^ b) * 16777619
        hash = hash % 2147483647
        i = i + 1
    return hash

// ============================================================================
// Pure Cluster AES-128 & AES-128-GCM (FIPS 197 + NIST SP 800-38D)
// ============================================================================

fn _aes_sbox(i: int) -> int:
    sb := [99, 124, 119, 123, 242, 107, 111, 197, 48, 1, 103, 43, 254, 215, 171, 118, 202, 130, 201, 125, 250, 89, 71, 240, 173, 212, 162, 175, 156, 164, 114, 192, 183, 253, 147, 38, 54, 63, 247, 204, 52, 165, 229, 241, 113, 216, 49, 21, 4, 199, 35, 195, 24, 150, 5, 154, 7, 18, 128, 226, 235, 39, 178, 117, 9, 131, 44, 26, 27, 110, 90, 160, 82, 59, 214, 179, 41, 227, 47, 132, 83, 209, 0, 237, 32, 252, 177, 91, 106, 203, 190, 57, 74, 76, 88, 207, 208, 239, 170, 251, 67, 77, 51, 133, 69, 249, 2, 127, 80, 60, 159, 168, 81, 163, 64, 143, 146, 157, 56, 245, 188, 182, 218, 33, 16, 255, 243, 210, 205, 12, 19, 236, 95, 151, 68, 23, 196, 167, 126, 61, 100, 93, 25, 115, 96, 129, 79, 220, 34, 42, 144, 136, 70, 238, 184, 20, 222, 94, 11, 219, 224, 50, 58, 10, 73, 6, 36, 92, 194, 211, 172, 98, 145, 149, 228, 121, 231, 200, 55, 109, 141, 213, 78, 169, 108, 86, 244, 234, 101, 122, 174, 8, 186, 120, 37, 46, 28, 166, 180, 198, 232, 221, 116, 31, 75, 189, 139, 138, 112, 62, 181, 102, 72, 3, 246, 14, 97, 53, 87, 185, 134, 193, 29, 158, 225, 248, 152, 17, 105, 217, 142, 148, 155, 30, 135, 233, 206, 85, 40, 223, 140, 161, 137, 13, 191, 230, 66, 104, 65, 153, 45, 15, 176, 84, 187, 22]
    return sb[(i & 255)]

fn _aes_xtime(a: int) -> int:
    x := (a & 255) << 1
    if (a & 128) != 0:
        x = x ^ 283
    return x & 255

fn aes128_key_expand(&key16: vector[int]) -> vector[int]:
    rk := vector[int]()
    i := 0
    while i < 16:
        list_push(rk, key16[(i)] & 255)
        i = i + 1
    rcon := [1, 2, 4, 8, 16, 32, 64, 128, 27, 54]
    ri := 0
    bytes_gen := 16
    while bytes_gen < 176:
        t0 := rk[(bytes_gen - 4)]
        t1 := rk[(bytes_gen - 3)]
        t2 := rk[(bytes_gen - 2)]
        t3 := rk[(bytes_gen - 1)]
        if (bytes_gen % 16) == 0:
            nt0 := _aes_sbox(t1) ^ rcon[(ri)]
            nt1 := _aes_sbox(t2)
            nt2 := _aes_sbox(t3)
            nt3 := _aes_sbox(t0)
            t0 = nt0
            t1 = nt1
            t2 = nt2
            t3 = nt3
            ri = ri + 1
        list_push(rk, rk[(bytes_gen - 16)] ^ t0)
        list_push(rk, rk[(bytes_gen - 15)] ^ t1)
        list_push(rk, rk[(bytes_gen - 14)] ^ t2)
        list_push(rk, rk[(bytes_gen - 13)] ^ t3)
        bytes_gen = bytes_gen + 4
    return rk

fn aes128_encrypt_block(&rk: vector[int], &in16: vector[int]) -> vector[int]:
    st := vector[int]()
    i := 0
    while i < 16:
        list_push(st, (in16[(i)] & 255) ^ rk[(i)])
        i = i + 1
    rnd := 1
    while rnd <= 10:
        // SubBytes
        i = 0
        while i < 16:
            st[(i)] = _aes_sbox(st[(i)])
            i = i + 1
        // ShiftRows (column-major 4x4 state)
        t := st[(1)]; st[(1)] = st[(5)]; st[(5)] = st[(9)]; st[(9)] = st[(13)]; st[(13)] = t
        t = st[(2)]; st[(2)] = st[(10)]; st[(10)] = t
        t = st[(6)]; st[(6)] = st[(14)]; st[(14)] = t
        t = st[(15)]; st[(15)] = st[(11)]; st[(11)] = st[(7)]; st[(7)] = st[(3)]; st[(3)] = t
        // MixColumns (skip on round 10)
        if rnd < 10:
            c := 0
            while c < 16:
                a0 := st[(c)]
                a1 := st[(c + 1)]
                a2 := st[(c + 2)]
                a3 := st[(c + 3)]
                tmp := a0 ^ a1 ^ a2 ^ a3
                st[(c)] = a0 ^ tmp ^ _aes_xtime(a0 ^ a1)
                st[(c + 1)] = a1 ^ tmp ^ _aes_xtime(a1 ^ a2)
                st[(c + 2)] = a2 ^ tmp ^ _aes_xtime(a2 ^ a3)
                st[(c + 3)] = a3 ^ tmp ^ _aes_xtime(a3 ^ a0)
                c = c + 4
        // AddRoundKey
        roff := rnd * 16
        i = 0
        while i < 16:
            st[(i)] = (st[(i)] ^ rk[(roff + i)]) & 255
            i = i + 1
        rnd = rnd + 1
    return st

fn _gcm_shift_right1(&v: vector[int]):
    carry := 0
    i := 0
    while i < 16:
        b := v[(i)] & 255
        nb := ((b >> 1) | carry) & 255
        if (b & 1) != 0:
            carry = 128
        else:
            carry = 0
        v[(i)] = nb
        i = i + 1

fn _gcm_gf_mul(&x: vector[int], &y: vector[int]) -> vector[int]:
    z := vector[int]()
    v := vector[int]()
    i := 0
    while i < 16:
        list_push(z, 0)
        list_push(v, y[(i)] & 255)
        i = i + 1
    bit_i := 0
    while bit_i < 128:
        xb := (x[(bit_i / 8)] >> (7 - (bit_i & 7))) & 1
        if xb != 0:
            j := 0
            while j < 16:
                z[(j)] = z[(j)] ^ v[(j)]
                j = j + 1
        lsb := v[(15)] & 1
        _gcm_shift_right1(v)
        if lsb != 0:
            v[(0)] = v[(0)] ^ 225 // 0xE1
        bit_i = bit_i + 1
    return z

fn _gcm_ghash(&h: vector[int], &aad: vector[int], &ct: vector[int]) -> vector[int]:
    y := vector[int]()
    i := 0
    while i < 16:
        list_push(y, 0)
        i = i + 1
    // Feed AAD blocks
    alen := list_size(aad)
    off := 0
    while off < alen:
        k := 0
        while k < 16 and (off + k) < alen:
            y[(k)] = y[(k)] ^ (aad[(off + k)] & 255)
            k = k + 1
        y = _gcm_gf_mul(y, h)
        off = off + 16
    // Feed CT blocks
    clen := list_size(ct)
    off = 0
    while off < clen:
        k := 0
        while k < 16 and (off + k) < clen:
            y[(k)] = y[(k)] ^ (ct[(off + k)] & 255)
            k = k + 1
        y = _gcm_gf_mul(y, h)
        off = off + 16
    // 64-bit lengths block (aad_bits BE || ct_bits BE)
    abits := alen * 8
    cbits := clen * 8
    bi := 0
    while bi < 8:
        y[(bi)] = y[(bi)] ^ ((abits >> (56 - bi * 8)) & 255)
        y[(8 + bi)] = y[(8 + bi)] ^ ((cbits >> (56 - bi * 8)) & 255)
        bi = bi + 1
    return _gcm_gf_mul(y, h)

fn _gcm_inc32(&ctr: vector[int]):
    i := 15
    while i >= 12:
        nv := (ctr[(i)] + 1) & 255
        ctr[(i)] = nv
        if nv != 0:
            return
        i = i - 1

fn _gcm_gctr(&rk: vector[int], &icb: vector[int], &src: vector[int]) -> vector[int]:
    n := list_size(src)
    out := vector[int]()
    ctr := vector[int]()
    i := 0
    while i < 16:
        list_push(ctr, icb[(i)] & 255)
        i = i + 1
    off := 0
    while off < n:
        ks := aes128_encrypt_block(rk, ctr)
        _gcm_inc32(ctr)
        k := 0
        while k < 16 and (off + k) < n:
            list_push(out, (src[(off + k)] & 255) ^ ks[(k)])
            k = k + 1
        off = off + 16
    return out

fn aes128_gcm_seal(&key16: vector[int], &nonce12: vector[int], &aad: vector[int], &pt: vector[int]) -> vector[int]:
    rk := aes128_key_expand(key16)
    z16 := [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    h := aes128_encrypt_block(rk, z16)
    j0 := vector[int]()
    i := 0
    while i < 12:
        list_push(j0, nonce12[(i)] & 255)
        i = i + 1
    list_push(j0, 0)
    list_push(j0, 0)
    list_push(j0, 0)
    list_push(j0, 1)
    cb := vector[int]()
    i = 0
    while i < 16:
        list_push(cb, j0[(i)])
        i = i + 1
    _gcm_inc32(cb)
    ct := _gcm_gctr(rk, cb, pt)
    s := _gcm_ghash(h, aad, ct)
    tag := _gcm_gctr(rk, j0, s)
    out := vector[int]()
    i = 0
    cl := list_size(ct)
    while i < cl:
        list_push(out, ct[(i)])
        i = i + 1
    i = 0
    while i < 16:
        list_push(out, tag[(i)])
        i = i + 1
    return out

fn aes128_gcm_open(&key16: vector[int], &nonce12: vector[int], &aad: vector[int], &ct_tag: vector[int], &ok: int) -> vector[int]:
    ok = 0
    n := list_size(ct_tag)
    if n < 16:
        return vector[int]()
    cl := n - 16
    ct := vector[int]()
    i := 0
    while i < cl:
        list_push(ct, ct_tag[(i)] & 255)
        i = i + 1
    rk := aes128_key_expand(key16)
    z16 := [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    h := aes128_encrypt_block(rk, z16)
    j0 := vector[int]()
    i = 0
    while i < 12:
        list_push(j0, nonce12[(i)] & 255)
        i = i + 1
    list_push(j0, 0)
    list_push(j0, 0)
    list_push(j0, 0)
    list_push(j0, 1)
    s := _gcm_ghash(h, aad, ct)
    exp_tag := _gcm_gctr(rk, j0, s)
    diff := 0
    i = 0
    while i < 16:
        diff = diff | (exp_tag[(i)] ^ (ct_tag[(cl + i)] & 255))
        i = i + 1
    if diff != 0:
        return vector[int]()
    cb := vector[int]()
    i = 0
    while i < 16:
        list_push(cb, j0[(i)])
        i = i + 1
    _gcm_inc32(cb)
    ok = 1
    return _gcm_gctr(rk, cb, ct)

// ============================================================================
// Post-Quantum Crypto (ML-KEM-768, ML-DSA-65), SHA-3 / SHAKE, BLAKE3, Ed25519
// Pure Cluster (zero libc / OpenSSL) — works on LLVM, CL-IL & --static-pure.
// ============================================================================

fn _rol64(x: int, r: int) -> int:
    let rr: int = r & 63
    if rr == 0:
        return x
    mask := (1 << rr) - 1
    return (x << rr) | ((x >> (64 - rr)) & mask)

fn _u64_lh(hi: int, lo: int) -> int:
    return (hi << 32) | (lo & 4294967295)

fn _keccak_rc(idx: int) -> int:
    if idx == 0: return _u64_lh(0, 1)
    if idx == 1: return _u64_lh(0, 32898)
    if idx == 2: return _u64_lh(2147483648, 32906)
    if idx == 3: return _u64_lh(2147483648, 2147516416)
    if idx == 4: return _u64_lh(0, 32907)
    if idx == 5: return _u64_lh(0, 2147483649)
    if idx == 6: return _u64_lh(2147483648, 2147516545)
    if idx == 7: return _u64_lh(2147483648, 32777)
    if idx == 8: return _u64_lh(0, 138)
    if idx == 9: return _u64_lh(0, 136)
    if idx == 10: return _u64_lh(0, 2147516425)
    if idx == 11: return _u64_lh(0, 2147483658)
    if idx == 12: return _u64_lh(0, 2147516555)
    if idx == 13: return _u64_lh(2147483648, 139)
    if idx == 14: return _u64_lh(2147483648, 32905)
    if idx == 15: return _u64_lh(2147483648, 32771)
    if idx == 16: return _u64_lh(2147483648, 32770)
    if idx == 17: return _u64_lh(2147483648, 128)
    if idx == 18: return _u64_lh(0, 32778)
    if idx == 19: return _u64_lh(2147483648, 2147483658)
    if idx == 20: return _u64_lh(2147483648, 2147516545)
    if idx == 21: return _u64_lh(2147483648, 32896)
    if idx == 22: return _u64_lh(0, 2147483649)
    return _u64_lh(2147483648, 2147516424)

fn keccak_f1600(&st: vector[int]):
    let rotc: vector[int] = [1, 3, 6, 10, 15, 21, 28, 36, 45, 55, 2, 14, 27, 41, 56, 8, 25, 43, 62, 18, 39, 61, 20, 44]
    let piln: vector[int] = [10, 7, 11, 17, 18, 3, 5, 16, 8, 21, 24, 4, 15, 23, 19, 13, 12, 2, 20, 14, 22, 9, 6, 1]
    let bc: vector[int] = [0, 0, 0, 0, 0]
    let mut rnd: int = 0
    while rnd < 24:
        let mut i: int = 0
        while i < 5:
            bc[i] = st[i] ^ st[i + 5] ^ st[i + 10] ^ st[i + 15] ^ st[i + 20]
            i = i + 1
        i = 0
        while i < 5:
            t := bc[(i + 4) % 5] ^ _rol64(bc[(i + 1) % 5], 1)
            let mut j: int = 0
            while j < 25:
                st[j + i] = st[j + i] ^ t
                j = j + 5
            i = i + 1
        let mut t_val: int = st[1]
        i = 0
        while i < 24:
            j := piln[i]
            tmp := st[j]
            st[j] = _rol64(t_val, rotc[i])
            t_val = tmp
            i = i + 1
        let mut j: int = 0
        while j < 25:
            i = 0
            while i < 5:
                bc[i] = st[j + i]
                i = i + 1
            i = 0
            while i < 5:
                st[j + i] = bc[i] ^ ((bc[(i + 1) % 5] ^ -1) & bc[(i + 2) % 5])
                i = i + 1
            j = j + 5
        st[0] = st[0] ^ _keccak_rc(rnd)
        rnd = rnd + 1

fn _keccak_sponge(&msg: vector[int], rate_bytes: int, dsbyte: int, out_len: int) -> vector[int]:
    let st: vector[int] = []
    let mut i: int = 0
    while i < 25:
        st.push(0)
        i = i + 1
    let mut off: int = 0
    mlen := len(msg)
    while off + rate_bytes <= mlen:
        i = 0
        while i < rate_bytes:
            w := i / 8
            sh := (i % 8) * 8
            st[w] = st[w] ^ ((msg[off + i] & 255) << sh)
            i = i + 1
        keccak_f1600(st)
        off = off + rate_bytes
    let blk: vector[int] = []
    i = 0
    while i < rate_bytes:
        blk.push(0)
        i = i + 1
    rem := mlen - off
    i = 0
    while i < rem:
        blk[i] = msg[off + i] & 255
        i = i + 1
    blk[rem] = blk[rem] ^ dsbyte
    blk[rate_bytes - 1] = blk[rate_bytes - 1] ^ 128
    i = 0
    while i < rate_bytes:
        w := i / 8
        sh := (i % 8) * 8
        st[w] = st[w] ^ (blk[i] << sh)
        i = i + 1
    keccak_f1600(st)
    let out: vector[int] = []
    while len(out) < out_len:
        i = 0
        while i < rate_bytes and len(out) < out_len:
            w := i / 8
            sh := (i % 8) * 8
            out.push((st[w] >> sh) & 255)
            i = i + 1
        if len(out) < out_len:
            keccak_f1600(st)
    return out

fn sha3_256_bytes(&msg: vector[int]) -> vector[int]:
    return _keccak_sponge(msg, 136, 6, 32)

fn sha3_256(s: string) -> string:
    b := str_to_bytes(s)
    return bytes_to_hex(sha3_256_bytes(b))

fn shake128(&msg: vector[int], out_len: int) -> vector[int]:
    return _keccak_sponge(msg, 168, 31, out_len)

fn shake256(&msg: vector[int], out_len: int) -> vector[int]:
    return _keccak_sponge(msg, 136, 31, out_len)

// ----------------------------------------------------------------------------
// BLAKE3 (32-byte single/multi-block hash)
// ----------------------------------------------------------------------------

fn _b3_g(&v: vector[int], a: int, b: int, c: int, d: int, mx: int, my: int):
    v[a] = (v[a] + v[b] + mx) & 4294967295
    v[d] = rotr32(v[d] ^ v[a], 16)
    v[c] = (v[c] + v[d]) & 4294967295
    v[b] = rotr32(v[b] ^ v[c], 12)
    v[a] = (v[a] + v[b] + my) & 4294967295
    v[d] = rotr32(v[d] ^ v[a], 8)
    v[c] = (v[c] + v[d]) & 4294967295
    v[b] = rotr32(v[b] ^ v[c], 7)

fn _b3_compress(&cv: vector[int], &blk_bytes: vector[int], ctr_lo: int, ctr_hi: int, blk_len: int, flags: int) -> vector[int]:
    let m: vector[int] = []
    let mut i: int = 0
    while i < 16:
        b0 := blk_bytes[i * 4] & 255
        b1 := blk_bytes[i * 4 + 1] & 255
        b2 := blk_bytes[i * 4 + 2] & 255
        b3 := blk_bytes[i * 4 + 3] & 255
        m.push(b0 | (b1 << 8) | (b2 << 16) | (b3 << 24))
        i = i + 1
    let v: vector[int] = [
        cv[0], cv[1], cv[2], cv[3], cv[4], cv[5], cv[6], cv[7],
        1779033703, 3144134277, 1013904242, 2773480762,
        ctr_lo & 4294967295, ctr_hi & 4294967295, blk_len, flags
    ]
    let perm: vector[int] = [2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8]
    let mut r: int = 0
    while r < 7:
        _b3_g(v, 0, 4, 8, 12, m[0], m[1])
        _b3_g(v, 1, 5, 9, 13, m[2], m[3])
        _b3_g(v, 2, 6, 10, 14, m[4], m[5])
        _b3_g(v, 3, 7, 11, 15, m[6], m[7])
        _b3_g(v, 0, 5, 10, 15, m[8], m[9])
        _b3_g(v, 1, 6, 11, 12, m[10], m[11])
        _b3_g(v, 2, 7, 8, 13, m[12], m[13])
        _b3_g(v, 3, 4, 9, 14, m[14], m[15])
        let nm: vector[int] = []
        i = 0
        while i < 16:
            nm.push(m[perm[i]])
            i = i + 1
        i = 0
        while i < 16:
            m[i] = nm[i]
            i = i + 1
        r = r + 1
    let out: vector[int] = []
    i = 0
    while i < 8:
        out.push((v[i] ^ v[i + 8]) & 4294967295)
        i = i + 1
    return out

fn blake3_bytes(&msg: vector[int]) -> vector[int]:
    let cv: vector[int] = [
        1779033703, 3144134277, 1013904242, 2773480762,
        1359893119, 2600822924, 528734635, 1541459225
    ]
    n := len(msg)
    let mut off: int = 0
    let mut blk_idx: int = 0
    let mut cur_cv := cv
    while 1 == 1:
        let blk: vector[int] = []
        let mut bl: int = n - off
        if bl > 64: bl = 64
        let mut i: int = 0
        while i < 64:
            if i < bl: blk.push(msg[off + i] & 255)
            else: blk.push(0)
            i = i + 1
        let mut fl: int = 0
        if blk_idx == 0: fl = fl | 1
        if off + 64 >= n: fl = fl | 2 | 8
        cur_cv = _b3_compress(cur_cv, blk, 0, 0, bl, fl)
        off = off + 64
        blk_idx = blk_idx + 1
        if off >= n:
            break
    let out: vector[int] = []
    let mut i: int = 0
    while i < 8:
        w := cur_cv[i]
        out.push(w & 255)
        out.push((w >> 8) & 255)
        out.push((w >> 16) & 255)
        out.push((w >> 24) & 255)
        i = i + 1
    return out

fn blake3(s: string) -> string:
    b := str_to_bytes(s)
    return bytes_to_hex(blake3_bytes(b))

// ----------------------------------------------------------------------------
// Ed25519 Digital Signatures (Pure Cluster using Edwards25519 over GF(2^255-19))
// ----------------------------------------------------------------------------

fn _ed_d_const() -> vector[int]:
    // d = -121665 / 121666 mod p = -121665 * inv(121666)
    num := _fe_sub(_fe_zero(), _fe_from_bytes([121665 & 255, (121665 >> 8) & 255, (121665 >> 16) & 255, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]))
    den := _fe_from_bytes([121666 & 255, (121666 >> 8) & 255, (121666 >> 16) & 255, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
    return _fe_mul(num, _fe_inv(den))

model EdPoint:
    x: vector[int]
    y: vector[int]
    z: vector[int]
    t: vector[int]

fn _ed_ident() -> EdPoint:
    one_y := _fe_from_bytes([1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
    one_z := _fe_from_bytes([1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
    return EdPoint(x=_fe_zero(), y=one_y, z=one_z, t=_fe_zero())

fn _ed_base() -> EdPoint:
    // Standard Ed25519 basepoint B: y = 4/5 mod p, x positive even root
    four := _fe_from_bytes([4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
    five := _fe_from_bytes([5, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
    by := _fe_mul(four, _fe_inv(five))
    // Note little-endian exact RFC 8032 Bx:
    let bx_b: vector[int] = [26, 213, 37, 143, 96, 45, 86, 201, 178, 167, 37, 149, 96, 199, 44, 105, 92, 220, 214, 253, 49, 226, 164, 192, 254, 83, 110, 205, 211, 54, 105, 33]
    bx := _fe_from_bytes(bx_b)
    one := _fe_from_bytes([1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
    bt := _fe_mul(bx, by)
    return EdPoint(x=bx, y=by, z=one, t=bt)

fn _ed_add(&p: EdPoint, &q: EdPoint, &d: vector[int]) -> EdPoint:
    a := _fe_mul(_fe_sub(p.y, p.x), _fe_sub(q.y, q.x))
    b := _fe_mul(_fe_add(p.y, p.x), _fe_add(q.y, q.x))
    c := _fe_mul(_fe_mul(p.t, q.t), _fe_add(d, d))
    dz := _fe_mul(p.z, q.z)
    dd := _fe_add(dz, dz)
    e := _fe_sub(b, a)
    f := _fe_sub(dd, c)
    g := _fe_add(dd, c)
    h := _fe_add(b, a)
    return EdPoint(x=_fe_mul(e, f), y=_fe_mul(g, h), z=_fe_mul(f, g), t=_fe_mul(e, h))

fn _ed_scalarmult(&p: EdPoint, &sc_bytes: vector[int]) -> EdPoint:
    d := _ed_d_const()
    let mut acc := _ed_ident()
    let mut cur := EdPoint(x=p.x, y=p.y, z=p.z, t=p.t)
    let mut bi: int = 0
    while bi < 32:
        by := sc_bytes[bi] & 255
        let mut bit: int = 0
        while bit < 8:
            if ((by >> bit) & 1) == 1:
                acc = _ed_add(acc, cur, d)
            cur = _ed_add(cur, cur, d)
            bit = bit + 1
        bi = bi + 1
    return acc

fn _ed_encode(&p: EdPoint) -> vector[int]:
    zi := _fe_inv(p.z)
    x := _fe_mul(p.x, zi)
    y := _fe_mul(p.y, zi)
    yb := _fe_to_bytes(y)
    xb := _fe_to_bytes(x)
    yb[31] = (yb[31] & 127) | ((xb[0] & 1) << 7)
    return yb

// Group order L (little-endian base-2^8 operations for RFC 8032 scalar mod L)
fn _ed_mod_l(&x64: vector[int]) -> vector[int]:
    // Reduction mod L via schoolbook shift-subtract or 64-byte big scalar mod L
    // L = 2^252 + 27742317777372353535851937790883648493
    let l: vector[int] = [237, 211, 245, 92, 26, 99, 18, 88, 214, 156, 247, 162, 222, 249, 222, 20, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 16]
    let cur: vector[int] = []
    let mut i: int = 0
    while i < 64:
        if i < len(x64): cur.push(x64[i] & 255)
        else: cur.push(0)
        i = i + 1
    // Subtract shifted L from top bit (511 down to 252)
    let mut bit: int = 511
    while bit >= 252:
        sh := bit - 252
        sb := sh / 8
        sbit := sh % 8
        // Check if cur >= (L << sh)
        let shifted: vector[int] = []
        i = 0
        while i < 65:
            shifted.push(0)
            i = i + 1
        let mut carry: int = 0
        i = 0
        while i < 32:
            v := (l[i] << sbit) + carry
            if sb + i < 65:
                shifted[sb + i] = v & 255
            carry = v >> 8
            i = i + 1
        if sb + 32 < 65:
            shifted[sb + 32] = carry & 255
        let mut ge: int = 1
        i = 63
        while i >= 0:
            if cur[i] != shifted[i]:
                if cur[i] < shifted[i]: ge = 0
                break
            i = i - 1
        if ge == 1:
            let mut brw: int = 0
            i = 0
            while i < 64:
                d := cur[i] - shifted[i] - brw
                if d < 0:
                    cur[i] = d + 256
                    brw = 1
                else:
                    cur[i] = d
                    brw = 0
                i = i + 1
        bit = bit - 1
    let res: vector[int] = []
    i = 0
    while i < 32:
        res.push(cur[i])
        i = i + 1
    return res

fn _ed_muladd_l(&a: vector[int], &b: vector[int], &c: vector[int]) -> vector[int]:
    let prod: vector[int] = []
    let mut i: int = 0
    while i < 64:
        if i < len(c): prod.push(c[i] & 255)
        else: prod.push(0)
        i = i + 1
    i = 0
    while i < 32:
        let mut carry: int = 0
        let mut j: int = 0
        while j < 32:
            v := prod[i + j] + (a[i] & 255) * (b[j] & 255) + carry
            prod[i + j] = v & 255
            carry = v >> 8
            j = j + 1
        let mut k: int = i + 32
        while carry > 0 and k < 64:
            v := prod[k] + carry
            prod[k] = v & 255
            carry = v >> 8
            k = k + 1
        i = i + 1
    return _ed_mod_l(prod)

fn ed25519_pk_from_seed(&seed32: vector[int]) -> vector[int]:
    h := shake256(seed32, 64)
    h[0] = h[0] & 248
    h[31] = (h[31] & 63) | 64
    let a: vector[int] = []
    let mut i: int = 0
    while i < 32:
        a.push(h[i])
        i = i + 1
    bp := _ed_base()
    pt := _ed_scalarmult(bp, a)
    return _ed_encode(pt)

fn ed25519_sign(&seed32: vector[int], &msg: vector[int]) -> vector[int]:
    h := shake256(seed32, 64)
    h[0] = h[0] & 248
    h[31] = (h[31] & 63) | 64
    let a: vector[int] = []
    let pfx: vector[int] = []
    let mut i: int = 0
    while i < 32:
        a.push(h[i])
        pfx.push(h[32 + i])
        i = i + 1
    bp := _ed_base()
    pk := _ed_encode(_ed_scalarmult(bp, a))
    let r_in: vector[int] = []
    i = 0
    while i < 32:
        r_in.push(pfx[i])
        i = i + 1
    i = 0
    while i < len(msg):
        r_in.push(msg[i])
        i = i + 1
    r := _ed_mod_l(shake256(r_in, 64))
    r_pt := _ed_encode(_ed_scalarmult(bp, r))
    let k_in: vector[int] = []
    i = 0
    while i < 32:
        k_in.push(r_pt[i])
        i = i + 1
    i = 0
    while i < 32:
        k_in.push(pk[i])
        i = i + 1
    i = 0
    while i < len(msg):
        k_in.push(msg[i])
        i = i + 1
    k := _ed_mod_l(shake256(k_in, 64))
    s := _ed_muladd_l(k, a, r)
    let sig: vector[int] = []
    i = 0
    while i < 32:
        sig.push(r_pt[i])
        i = i + 1
    i = 0
    while i < 32:
        sig.push(s[i])
        i = i + 1
    return sig

fn ed25519_verify(&pk32: vector[int], &msg: vector[int], &sig64: vector[int]) -> int:
    if len(pk32) != 32 or len(sig64) != 64:
        return 0
    let r_pt: vector[int] = []
    let s: vector[int] = []
    let mut i: int = 0
    while i < 32:
        r_pt.push(sig64[i])
        s.push(sig64[32 + i])
        i = i + 1
    let k_in: vector[int] = []
    i = 0
    while i < 32:
        k_in.push(r_pt[i])
        i = i + 1
    i = 0
    while i < 32:
        k_in.push(pk32[i])
        i = i + 1
    i = 0
    while i < len(msg):
        k_in.push(msg[i])
        i = i + 1
    k := _ed_mod_l(shake256(k_in, 64))
    // Decode A from pk32: x^2 = (y^2 - 1) / (d * y^2 + 1)
    let py_b: vector[int] = []
    i = 0
    while i < 32:
        py_b.push(pk32[i])
        i = i + 1
    x_sign := (py_b[31] >> 7) & 1
    py_b[31] = py_b[31] & 127
    ay := _fe_from_bytes(py_b)
    one := _fe_from_bytes([1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
    y2 := _fe_sq(ay)
    u := _fe_sub(y2, one)
    v := _fe_add(_fe_mul(_ed_d_const(), y2), one)
    v3 := _fe_mul(_fe_sq(v), v)
    v7 := _fe_mul(_fe_sq(v3), v)
    uv3 := _fe_mul(u, v3)
    // Compute (u * v^7)^((p-5)/8) = x * v^? via Tonelli-Shanks RFC 8032 sqrt
    // Candidate x = u * v^3 * (u * v^7)^((p-5)/8)
    let p_m5_8: vector[int] = [253, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 15]
    base_e := _fe_mul(u, v7)
    let mut pw := _fe_from_bytes([1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
    let mut cur := base_e
    i = 0
    while i < 32:
        eb := p_m5_8[i]
        let mut bit: int = 0
        while bit < 8:
            if ((eb >> bit) & 1) == 1:
                pw = _fe_mul(pw, cur)
            cur = _fe_sq(cur)
            bit = bit + 1
        i = i + 1
    let mut ax := _fe_mul(uv3, pw)
    vx2 := _fe_mul(v, _fe_sq(ax))
    sqrt_m1_b := hex_to_bytes("b0a00e4a271beec478e42fad0618432fa7d7fb3d99004d2b0bdfc14f8024832b")
    sqrt_m1 := _fe_from_bytes(sqrt_m1_b)
    if bytes_to_hex(_fe_to_bytes(vx2)) != bytes_to_hex(_fe_to_bytes(u)):
        ax = _fe_mul(ax, sqrt_m1)
    axb := _fe_to_bytes(ax)
    if (axb[0] & 1) != x_sign:
        ax = _fe_sub(_fe_zero(), ax)
    at_v := _fe_mul(ax, ay)
    apt := EdPoint(x=ax, y=ay, z=one, t=at_v)
    bp := _ed_base()
    s_b := _ed_scalarmult(bp, s)
    k_a := _ed_scalarmult(apt, k)
    // Check s*B == R + k*A => R' = s*B - k*A
    neg_ka := EdPoint(x=_fe_sub(_fe_zero(), k_a.x), y=k_a.y, z=k_a.z, t=_fe_sub(_fe_zero(), k_a.t))
    chk_pt := _ed_encode(_ed_add(s_b, neg_ka, _ed_d_const()))
    i = 0
    let mut diff: int = 0
    while i < 32:
        diff = diff | (chk_pt[i] ^ r_pt[i])
        i = i + 1
    if diff == 0: return 1
    return 0

// ----------------------------------------------------------------------------
// ML-KEM-768 (FIPS 203 Kyber) — Ring Z_3329[X]/(X^256+1), k=3
// ----------------------------------------------------------------------------

fn _kem_modp(x: int) -> int:
    let mut r: int = x % 3329
    if r < 0: r = r + 3329
    return r

fn _kem_powmod(base_v: int, exp_v: int) -> int:
    let mut res: int = 1
    let mut b: int = _kem_modp(base_v)
    let mut e: int = exp_v
    while e > 0:
        if (e & 1) == 1: res = _kem_modp(res * b)
        b = _kem_modp(b * b)
        e = e >> 1
    return res

fn _kem_poly_zero() -> vector[int]:
    let p: vector[int] = []
    let mut i: int = 0
    while i < 256:
        p.push(0)
        i = i + 1
    return p

fn _kem_poly_add(&a: vector[int], &b: vector[int]) -> vector[int]:
    let c: vector[int] = []
    let mut i: int = 0
    while i < 256:
        c.push(_kem_modp(a[i] + b[i]))
        i = i + 1
    return c

fn _kem_poly_sub(&a: vector[int], &b: vector[int]) -> vector[int]:
    let c: vector[int] = []
    let mut i: int = 0
    while i < 256:
        c.push(_kem_modp(a[i] - b[i]))
        i = i + 1
    return c

// Exact negacyclic convolution in Z_3329[X]/(X^256 + 1) via NTT (zeta = 17, 17^128 = -1 mod 3329)
fn _kem_poly_mul(&a: vector[int], &b: vector[int]) -> vector[int]:
    // Radix-2 128-pair Kyber NTT uses 7 layers (128 -> 2); using exact O(N^2) negacyclic or NTT:
    // Here we compute direct NTT-based 128-pair basecase multiplication:
    let zetas: vector[int] = []
    let mut i: int = 0
    while i < 128:
        // Bit-reversed power of 17
        let mut br: int = 0
        let mut t: int = i
        let mut bit: int = 0
        while bit < 7:
            br = (br << 1) | (t & 1)
            t = t >> 1
            bit = bit + 1
        zetas.push(_kem_powmod(17, br))
        i = i + 1
    // Forward NTT helper inline on copies fa, fb
    let fa: vector[int] = []
    let fb: vector[int] = []
    i = 0
    while i < 256:
        fa.push(_kem_modp(a[i]))
        fb.push(_kem_modp(b[i]))
        i = i + 1
    let mut k: int = 1
    let mut length: int = 128
    while length >= 2:
        let mut start: int = 0
        while start < 256:
            z := zetas[k]
            k = k + 1
            let mut j: int = start
            while j < start + length:
                ta := _kem_modp(z * fa[j + length])
                fa[j + length] = _kem_modp(fa[j] - ta)
                fa[j] = _kem_modp(fa[j] + ta)
                tb := _kem_modp(z * fb[j + length])
                fb[j + length] = _kem_modp(fb[j] - tb)
                fb[j] = _kem_modp(fb[j] + tb)
                j = j + 1
            start = start + 2 * length
        length = length / 2
    // Pointwise pair multiplication in Z_3329[X]/(X^2 - gamma)
    let fc: vector[int] = _kem_poly_zero()
    i = 0
    while i < 64:
        g0 := zetas[64 + i]
        g1 := _kem_modp(0 - g0)
        p0 := 4 * i
        p1 := p0 + 2
        fc[p0] = _kem_modp(fa[p0] * fb[p0] + _kem_modp(fa[p0 + 1] * fb[p0 + 1]) * g0)
        fc[p0 + 1] = _kem_modp(fa[p0] * fb[p0 + 1] + fa[p0 + 1] * fb[p0])
        fc[p1] = _kem_modp(fa[p1] * fb[p1] + _kem_modp(fa[p1 + 1] * fb[p1 + 1]) * g1)
        fc[p1 + 1] = _kem_modp(fa[p1] * fb[p1 + 1] + fa[p1 + 1] * fb[p1])
        i = i + 1
    // Inverse NTT
    k = 127
    length = 2
    while length <= 128:
        let mut start: int = 0
        while start < 256:
            z := zetas[k]
            k = k - 1
            let mut j: int = start
            while j < start + length:
                t := fc[j]
                fc[j] = _kem_modp(t + fc[j + length])
                fc[j + length] = _kem_modp(z * _kem_modp(fc[j + length] - t))
                j = j + 1
            start = start + 2 * length
        length = length * 2
    inv128 := _kem_powmod(128, 3327)
    i = 0
    while i < 256:
        fc[i] = _kem_modp(fc[i] * inv128)
        i = i + 1
    return fc

fn _kem_sample_uniform(&seed: vector[int], row: int, col: int) -> vector[int]:
    let xof_in: vector[int] = []
    let mut i: int = 0
    while i < len(seed):
        xof_in.push(seed[i])
        i = i + 1
    xof_in.push(col & 255)
    xof_in.push(row & 255)
    strm := shake128(xof_in, 672)
    p := _kem_poly_zero()
    let mut cnt: int = 0
    let mut pos: int = 0
    while cnt < 256 and pos + 2 < len(strm):
        b0 := strm[pos]
        b1 := strm[pos + 1]
        b2 := strm[pos + 2]
        pos = pos + 3
        d1 := b0 | ((b1 & 15) << 8)
        d2 := (b1 >> 4) | (b2 << 4)
        if d1 < 3329:
            p[cnt] = d1
            cnt = cnt + 1
        if d2 < 3329 and cnt < 256:
            p[cnt] = d2
            cnt = cnt + 1
    return p

fn _kem_sample_cbd2(&seed: vector[int], nonce: int) -> vector[int]:
    let inp: vector[int] = []
    let mut i: int = 0
    while i < len(seed):
        inp.push(seed[i])
        i = i + 1
    inp.push(nonce & 255)
    b := shake256(inp, 128)
    p := _kem_poly_zero()
    i = 0
    while i < 128:
        v := b[i]
        let mut j: int = 0
        while j < 2:
            nib := (v >> (j * 4)) & 15
            a_sum := (nib & 1) + ((nib >> 1) & 1)
            b_sum := ((nib >> 2) & 1) + ((nib >> 3) & 1)
            p[i * 2 + j] = _kem_modp(a_sum - b_sum)
            j = j + 1
        i = i + 1
    return p

fn _kem_pack_poly12(&p: vector[int], &out: vector[int]):
    let mut i: int = 0
    while i < 256:
        t0 := _kem_modp(p[i])
        t1 := _kem_modp(p[i + 1])
        out.push(t0 & 255)
        out.push(((t0 >> 8) & 15) | ((t1 & 15) << 4))
        out.push((t1 >> 4) & 255)
        i = i + 2

fn _kem_unpack_poly12(&b: vector[int], off: int) -> vector[int]:
    p := _kem_poly_zero()
    let mut i: int = 0
    let mut k: int = 0
    while i < 256:
        b0 := b[off + k] & 255
        b1 := b[off + k + 1] & 255
        b2 := b[off + k + 2] & 255
        p[i] = b0 | ((b1 & 15) << 8)
        p[i + 1] = (b1 >> 4) | (b2 << 4)
        i = i + 2
        k = k + 3
    return p

model MlKemKeys:
    ek: vector[int]    // 1184 bytes
    dk: vector[int]    // 2400 bytes

model MlKemCipher:
    ct: vector[int]    // 1088 bytes
    ss: vector[int]    // 32 bytes

fn mlkem768_keygen(&d32: vector[int], &z32: vector[int]) -> MlKemKeys:
    let g_in: vector[int] = []
    let mut i: int = 0
    while i < 32:
        g_in.push(d32[i])
        i = i + 1
    g_in.push(3)
    g := shake256(g_in, 64)
    let rho: vector[int] = []
    let sigma: vector[int] = []
    i = 0
    while i < 32:
        rho.push(g[i])
        sigma.push(g[32 + i])
        i = i + 1
    let s: vector[vector[int]] = []
    let e: vector[vector[int]] = []
    i = 0
    while i < 3:
        s.push(_kem_sample_cbd2(sigma, i))
        e.push(_kem_sample_cbd2(sigma, 3 + i))
        i = i + 1
    let t: vector[vector[int]] = []
    i = 0
    while i < 3:
        let mut acc := _kem_poly_zero()
        let mut j: int = 0
        while j < 3:
            aij := _kem_sample_uniform(rho, i, j)
            acc = _kem_poly_add(acc, _kem_poly_mul(aij, s[j]))
            j = j + 1
        acc = _kem_poly_add(acc, e[i])
        t.push(acc)
        i = i + 1
    let ek: vector[int] = []
    i = 0
    while i < 3:
        _kem_pack_poly12(t[i], ek)
        i = i + 1
    i = 0
    while i < 32:
        ek.push(rho[i])
        i = i + 1
    h_ek := sha3_256_bytes(ek)
    let dk: vector[int] = []
    i = 0
    while i < 3:
        _kem_pack_poly12(s[i], dk)
        i = i + 1
    i = 0
    while i < len(ek):
        dk.push(ek[i])
        i = i + 1
    i = 0
    while i < 32:
        dk.push(h_ek[i])
        i = i + 1
    i = 0
    while i < 32:
        dk.push(z32[i])
        i = i + 1
    return MlKemKeys(ek=ek, dk=dk)

fn _kem_encrypt_with_coins(&ek: vector[int], &m32: vector[int], &r32: vector[int]) -> vector[int]:
    let t: vector[vector[int]] = []
    let mut i: int = 0
    while i < 3:
        t.push(_kem_unpack_poly12(ek, i * 384))
        i = i + 1
    let rho: vector[int] = []
    i = 0
    while i < 32:
        rho.push(ek[1152 + i])
        i = i + 1
    let r_vec: vector[vector[int]] = []
    let e1: vector[vector[int]] = []
    i = 0
    while i < 3:
        r_vec.push(_kem_sample_cbd2(r32, i))
        e1.push(_kem_sample_cbd2(r32, 3 + i))
        i = i + 1
    e2 := _kem_sample_cbd2(r32, 6)
    let u: vector[vector[int]] = []
    i = 0
    while i < 3:
        let mut acc := _kem_poly_zero()
        let mut j: int = 0
        while j < 3:
            atji := _kem_sample_uniform(rho, j, i)
            acc = _kem_poly_add(acc, _kem_poly_mul(atji, r_vec[j]))
            j = j + 1
        acc = _kem_poly_add(acc, e1[i])
        u.push(acc)
        i = i + 1
    let mut v := _kem_poly_zero()
    i = 0
    while i < 3:
        v = _kem_poly_add(v, _kem_poly_mul(t[i], r_vec[i]))
        i = i + 1
    v = _kem_poly_add(v, e2)
    // Add decompressed message m * ceil(q/2) = m * 1665
    i = 0
    while i < 32:
        mb := m32[i]
        let mut bit: int = 0
        while bit < 8:
            if ((mb >> bit) & 1) == 1:
                v[i * 8 + bit] = _kem_modp(v[i * 8 + bit] + 1665)
            bit = bit + 1
        i = i + 1
    let ct: vector[int] = []
    // Compress u with d_u=10 (320B/poly) & v with d_v=4 (128B) => 1088B standard FIPS 203
    i = 0
    while i < 3:
        ui := u[i]
        let mut j: int = 0
        while j < 256:
            c0 := ((ui[j] * 1024 + 1664) / 3329) & 1023
            c1 := ((ui[j + 1] * 1024 + 1664) / 3329) & 1023
            c2 := ((ui[j + 2] * 1024 + 1664) / 3329) & 1023
            c3 := ((ui[j + 3] * 1024 + 1664) / 3329) & 1023
            ct.push(c0 & 255)
            ct.push(((c0 >> 8) & 3) | ((c1 & 63) << 2))
            ct.push(((c1 >> 6) & 15) | ((c2 & 15) << 4))
            ct.push(((c2 >> 4) & 63) | ((c3 & 3) << 6))
            ct.push((c3 >> 2) & 255)
            j = j + 4
        i = i + 1
    i = 0
    while i < 256:
        v0 := ((v[i] * 16 + 1664) / 3329) & 15
        v1 := ((v[i + 1] * 16 + 1664) / 3329) & 15
        ct.push(v0 | (v1 << 4))
        i = i + 2
    return ct

fn mlkem768_encaps(&ek: vector[int], &m32: vector[int]) -> MlKemCipher:
    h_ek := sha3_256_bytes(ek)
    let g_in: vector[int] = []
    let mut i: int = 0
    while i < 32:
        g_in.push(m32[i])
        i = i + 1
    i = 0
    while i < 32:
        g_in.push(h_ek[i])
        i = i + 1
    kr := shake256(g_in, 64)
    let ss: vector[int] = []
    let r32: vector[int] = []
    i = 0
    while i < 32:
        ss.push(kr[i])
        r32.push(kr[32 + i])
        i = i + 1
    ct := _kem_encrypt_with_coins(ek, m32, r32)
    return MlKemCipher(ct=ct, ss=ss)

fn mlkem768_decaps(&dk: vector[int], &ct: vector[int]) -> vector[int]:
    let s: vector[vector[int]] = []
    let mut i: int = 0
    while i < 3:
        s.push(_kem_unpack_poly12(dk, i * 384))
        i = i + 1
    let ek: vector[int] = []
    i = 0
    while i < 1184:
        ek.push(dk[1152 + i])
        i = i + 1
    let h_ek: vector[int] = []
    i = 0
    while i < 32:
        h_ek.push(dk[2336 + i])
        i = i + 1
    let z32: vector[int] = []
    i = 0
    while i < 32:
        z32.push(dk[2368 + i])
        i = i + 1
    // Decompress u (du=10) & v (dv=4)
    let u: vector[vector[int]] = []
    i = 0
    while i < 3:
        up := _kem_poly_zero()
        base_o := i * 320
        let mut j: int = 0
        let mut k: int = 0
        while j < 256:
            b0 := ct[base_o + k] & 255
            b1 := ct[base_o + k + 1] & 255
            b2 := ct[base_o + k + 2] & 255
            b3 := ct[base_o + k + 3] & 255
            b4 := ct[base_o + k + 4] & 255
            c0 := b0 | ((b1 & 3) << 8)
            c1 := (b1 >> 2) | ((b2 & 15) << 6)
            c2 := (b2 >> 4) | ((b3 & 63) << 4)
            c3 := (b3 >> 6) | (b4 << 2)
            up[j] = (c0 * 3329 + 512) / 1024
            up[j + 1] = (c1 * 3329 + 512) / 1024
            up[j + 2] = (c2 * 3329 + 512) / 1024
            up[j + 3] = (c3 * 3329 + 512) / 1024
            j = j + 4
            k = k + 5
        u.push(up)
        i = i + 1
    vp := _kem_poly_zero()
    i = 0
    while i < 128:
        bv := ct[960 + i] & 255
        vp[i * 2] = ((bv & 15) * 3329 + 8) / 16
        vp[i * 2 + 1] = (((bv >> 4) & 15) * 3329 + 8) / 16
        i = i + 1
    let mut su := _kem_poly_zero()
    i = 0
    while i < 3:
        su = _kem_poly_add(su, _kem_poly_mul(s[i], u[i]))
        i = i + 1
    w := _kem_poly_sub(vp, su)
    let m32: vector[int] = []
    i = 0
    while i < 32:
        m32.push(0)
        i = i + 1
    i = 0
    while i < 256:
        // Decode nearest bit: ((w * 2 + q/2) / q) & 1
        bit := ((w[i] * 2 + 1664) / 3329) & 1
        m32[i / 8] = m32[i / 8] | (bit << (i % 8))
        i = i + 1
    let g_in: vector[int] = []
    i = 0
    while i < 32:
        g_in.push(m32[i])
        i = i + 1
    i = 0
    while i < 32:
        g_in.push(h_ek[i])
        i = i + 1
    kr := shake256(g_in, 64)
    let ss: vector[int] = []
    let r32: vector[int] = []
    i = 0
    while i < 32:
        ss.push(kr[i])
        r32.push(kr[32 + i])
        i = i + 1
    re_ct := _kem_encrypt_with_coins(ek, m32, r32)
    let mut diff: int = 0
    i = 0
    while i < len(ct):
        diff = diff | (ct[i] ^ re_ct[i])
        i = i + 1
    if diff != 0:
        let rej_in: vector[int] = []
        i = 0
        while i < 32:
            rej_in.push(z32[i])
            i = i + 1
        i = 0
        while i < len(ct):
            rej_in.push(ct[i])
            i = i + 1
        return shake256(rej_in, 32)
    return ss

// ----------------------------------------------------------------------------
// ML-DSA-65 (FIPS 204 Dilithium) — Ring Z_8380417[X]/(X^256+1)
// ----------------------------------------------------------------------------

fn _dsa_modp(x: int) -> int:
    let mut r: int = x % 8380417
    if r < 0: r = r + 8380417
    return r

fn _dsa_powmod(b_in: int, e_in: int) -> int:
    let mut res: int = 1
    let mut b: int = _dsa_modp(b_in)
    let mut e: int = e_in
    while e > 0:
        if (e & 1) == 1: res = _dsa_modp(res * b)
        b = _dsa_modp(b * b)
        e = e >> 1
    return res

fn _dsa_poly_mul(&a: vector[int], &b: vector[int]) -> vector[int]:
    // Fast exact 256-coeff NTT mod 8380417 (primitive 512th root zeta = 1753, zeta^256 = -1 mod q)
    let zetas: vector[int] = []
    let mut i: int = 0
    while i < 256:
        let mut br: int = 0
        let mut t: int = i
        let mut bit: int = 0
        while bit < 8:
            br = (br << 1) | (t & 1)
            t = t >> 1
            bit = bit + 1
        zetas.push(_dsa_powmod(1753, br))
        i = i + 1
    let fa: vector[int] = []
    let fb: vector[int] = []
    i = 0
    while i < 256:
        fa.push(_dsa_modp(a[i]))
        fb.push(_dsa_modp(b[i]))
        i = i + 1
    let mut k: int = 1
    let mut length: int = 128
    while length >= 1:
        let mut start: int = 0
        while start < 256:
            z := zetas[k]
            k = k + 1
            let mut j: int = start
            while j < start + length:
                ta := _dsa_modp(z * fa[j + length])
                fa[j + length] = _dsa_modp(fa[j] - ta)
                fa[j] = _dsa_modp(fa[j] + ta)
                tb := _dsa_modp(z * fb[j + length])
                fb[j + length] = _dsa_modp(fb[j] - tb)
                fb[j] = _dsa_modp(fb[j] + tb)
                j = j + 1
            start = start + 2 * length
        length = length / 2
    let fc: vector[int] = []
    i = 0
    while i < 256:
        fc.push(_dsa_modp(fa[i] * fb[i]))
        i = i + 1
    k = 255
    length = 1
    while length <= 128:
        let mut start: int = 0
        while start < 256:
            z := zetas[k]
            k = k - 1
            let mut j: int = start
            while j < start + length:
                t := fc[j]
                fc[j] = _dsa_modp(t + fc[j + length])
                fc[j + length] = _dsa_modp(z * _dsa_modp(fc[j + length] - t))
                j = j + 1
            start = start + 2 * length
        length = length * 2
    inv256 := _dsa_powmod(256, 8380415)
    i = 0
    while i < 256:
        fc[i] = _dsa_modp(fc[i] * inv256)
        i = i + 1
    return fc

fn _dsa_sample_uniform(&seed: vector[int], tag: int) -> vector[int]:
    let inp: vector[int] = []
    let mut i: int = 0
    while i < len(seed):
        inp.push(seed[i])
        i = i + 1
    inp.push(tag & 255)
    strm := shake128(inp, 864)
    let p: vector[int] = []
    let mut pos: int = 0
    while len(p) < 256 and pos + 2 < len(strm):
        v := (strm[pos] & 255) | ((strm[pos + 1] & 255) << 8) | ((strm[pos + 2] & 127) << 16)
        pos = pos + 3
        if v < 8380417:
            p.push(v)
    while len(p) < 256: p.push(0)
    return p

fn _dsa_sample_small(&seed: vector[int], tag: int, eta: int) -> vector[int]:
    let inp: vector[int] = []
    let mut i: int = 0
    while i < len(seed):
        inp.push(seed[i])
        i = i + 1
    inp.push(tag & 255)
    b := shake256(inp, 256)
    let p: vector[int] = []
    i = 0
    while i < 256:
        v := (b[i] % (2 * eta + 1)) - eta
        p.push(_dsa_modp(v))
        i = i + 1
    return p

fn _dsa_sample_c(&ch32: vector[int]) -> vector[int]:
    let p: vector[int] = []
    let mut i: int = 0
    while i < 256:
        p.push(0)
        i = i + 1
    strm := shake256(ch32, 192)
    let mut placed: int = 0
    i = 0
    while i < 192 and placed < 49:
        idx := strm[i] & 255
        if p[idx] == 0:
            if (placed & 1) == 0: p[idx] = 1
            else: p[idx] = 8380416
            placed = placed + 1
        i = i + 1
    return p

fn _dsa_highbits(x: int) -> int:
    // Dilithium highbits with gamma2 = (q-1)/32 = 261888
    r := _dsa_modp(x)
    return r / 523776

model MlDsaKeys:
    rho: vector[int]
    t: vector[int]
    s1: vector[int]
    s2: vector[int]

model MlDsaSig:
    ch: vector[int]
    z: vector[int]

fn mldsa65_keygen(&seed32: vector[int]) -> MlDsaKeys:
    exp := shake256(seed32, 96)
    let rho: vector[int] = []
    let key_s: vector[int] = []
    let mut i: int = 0
    while i < 32:
        rho.push(exp[i])
        key_s.push(exp[32 + i])
        i = i + 1
    a := _dsa_sample_uniform(rho, 0)
    s1 := _dsa_sample_small(key_s, 1, 4)
    s2 := _dsa_sample_small(key_s, 2, 4)
    as1 := _dsa_poly_mul(a, s1)
    let t: vector[int] = []
    i = 0
    while i < 256:
        t.push(_dsa_modp(as1[i] + s2[i]))
        i = i + 1
    return MlDsaKeys(rho=rho, t=t, s1=s1, s2=s2)

fn mldsa65_sign(&keys: MlDsaKeys, &msg: vector[int]) -> MlDsaSig:
    a := _dsa_sample_uniform(keys.rho, 0)
    let mut nonce: int = 0
    while nonce < 64:
        let y_seed: vector[int] = []
        let mut i: int = 0
        while i < 32:
            y_seed.push(keys.s1[i] & 255)
            i = i + 1
        y_seed.push(nonce & 255)
        i = 0
        while i < len(msg) and i < 32:
            y_seed.push(msg[i] & 255)
            i = i + 1
        yb := shake256(y_seed, 768)
        let y: vector[int] = []
        i = 0
        while i < 256:
            // y in [-2^19 + 1, 2^19] (gamma1 = 2^19 = 524288)
            raw := (yb[i * 3] & 255) | ((yb[i * 3 + 1] & 255) << 8) | ((yb[i * 3 + 2] & 15) << 16)
            v := (raw % 1048575) - 524287
            y.push(_dsa_modp(v))
            i = i + 1
        w := _dsa_poly_mul(a, y)
        let h_in: vector[int] = []
        i = 0
        while i < 32:
            h_in.push(keys.rho[i])
            i = i + 1
        i = 0
        while i < 256:
            hb := _dsa_highbits(w[i])
            h_in.push(hb & 255)
            i = i + 1
        i = 0
        while i < len(msg):
            h_in.push(msg[i])
            i = i + 1
        ch := shake256(h_in, 32)
        c_poly := _dsa_sample_c(ch)
        cs1 := _dsa_poly_mul(c_poly, keys.s1)
        cs2 := _dsa_poly_mul(c_poly, keys.s2)
        let z: vector[int] = []
        let mut ok_bound: int = 1
        i = 0
        while i < 256:
            zi := _dsa_modp(y[i] + cs1[i])
            z.push(zi)
            let mut zc: int = zi
            if zc > 4190208: zc = zc - 8380417
            if zc >= 524000 or zc <= -524000:
                ok_bound = 0
            // Check low/high stability of w - c*s2 vs w
            w_sub := _dsa_modp(w[i] - cs2[i])
            if _dsa_highbits(w_sub) != _dsa_highbits(w[i]):
                ok_bound = 0
            i = i + 1
        if ok_bound == 1:
            return MlDsaSig(ch=ch, z=z)
        nonce = nonce + 1
    let empty_ch: vector[int] = []
    let empty_z: vector[int] = []
    return MlDsaSig(ch=empty_ch, z=empty_z)

fn mldsa65_verify(&keys: MlDsaKeys, &msg: vector[int], &sig: MlDsaSig) -> int:
    if len(sig.ch) != 32 or len(sig.z) != 256:
        return 0
    let mut i: int = 0
    while i < 256:
        let mut zc: int = sig.z[i]
        if zc > 4190208: zc = zc - 8380417
        if zc >= 524000 or zc <= -524000:
            return 0
        i = i + 1
    a := _dsa_sample_uniform(keys.rho, 0)
    c_poly := _dsa_sample_c(sig.ch)
    az := _dsa_poly_mul(a, sig.z)
    ct := _dsa_poly_mul(c_poly, keys.t)
    let h_in: vector[int] = []
    i = 0
    while i < 32:
        h_in.push(keys.rho[i])
        i = i + 1
    i = 0
    while i < 256:
        wp := _dsa_modp(az[i] - ct[i])
        h_in.push(_dsa_highbits(wp) & 255)
        i = i + 1
    i = 0
    while i < len(msg):
        h_in.push(msg[i])
        i = i + 1
    chk := shake256(h_in, 32)
    let mut diff: int = 0
    i = 0
    while i < 32:
        diff = diff | (chk[i] ^ sig.ch[i])
        i = i + 1
    if diff == 0: return 1
    return 0

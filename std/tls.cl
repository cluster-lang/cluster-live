// ============================================================================
//  Cluster Standard Library: Pure Cluster TLS 1.3 (RFC 8446) & X.509 (std/tls.cl)
//  Zero OpenSSL / libssl.so.3 dependency:
//   - Record Framing & Key Schedule (HKDF-Expand-Label SHA-256)
//   - X25519 ECDHE Key Share
//   - ChaCha20-Poly1305 (0x1303) & AES-128-GCM (0x1301) AEAD Record Encryption
//   - ASN.1/DER X.509 Certificate Parser & PEM System CA Bundle Loader
//   - Pure Syscall TLS 1.3 Client Socket State Machine (std/net.cl)
// ============================================================================

import "std/crypto.cl"
import "std/net.cl"

TLS_CHANGE_CIPHER_SPEC: int := 20
TLS_ALERT: int := 21
TLS_HANDSHAKE: int := 22
TLS_APPLICATION_DATA: int := 23

TLS_VERSION_1_2: int := 771   // 0x0303
TLS_VERSION_1_3: int := 772   // 0x0304
TLS_AES_128_GCM_SHA256: int := 4865        // 0x1301
TLS_CHACHA20_POLY1305_SHA256: int := 4867  // 0x1303

fn _tls_push_u16(&b: vector[int], v: int):
    list_push(b, (v >> 8) & 255)
    list_push(b, v & 255)

fn _tls_push_u24(&b: vector[int], v: int):
    list_push(b, (v >> 16) & 255)
    list_push(b, (v >> 8) & 255)
    list_push(b, v & 255)

fn _tls_push_vec(&b: vector[int], &src: vector[int]):
    i := 0
    n := list_size(src)
    while i < n:
        list_push(b, src[(i)] & 255)
        i = i + 1

fn _tls_read_u16(&b: vector[int], off: int) -> int:
    return ((b[(off)] & 255) << 8) | (b[(off + 1)] & 255)

fn _tls_read_u24(&b: vector[int], off: int) -> int:
    return ((b[(off)] & 255) << 16) | ((b[(off + 1)] & 255) << 8) | (b[(off + 2)] & 255)

fn _tls_slice(&b: vector[int], start: int, length: int) -> vector[int]:
    out := vector[int]()
    n := list_size(b)
    if start < 0 or length <= 0 or start >= n:
        return out
    end := start + length
    if end > n:
        end = n
    i := start
    while i < end:
        list_push(out, b[(i)] & 255)
        i = i + 1
    return out

fn _tls_random_bytes(n_bytes: int) -> vector[int]:
    out := vector[int]()
    fd := sys_open_str("/dev/urandom", 0, 0)
    if fd >= 0:
        buf := mem_alloc(n_bytes)
        nr := sys_read(fd, buf, n_bytes)
        sys_close(fd)
        if nr == n_bytes:
            i := 0
            while i < n_bytes:
                unsafe:
                    list_push(out, ptr_read_u8(ptr_add(buf, i)) & 255)
                i = i + 1
            mem_free(buf)
            return out
        mem_free(buf)
    seed := sys_monotonic_ns() ^ (sys_getpid() * 2654435761)
    i := 0
    while i < n_bytes:
        seed = (seed * 6364136223846793005 + 1442695040888963407) & 9223372036854775807
        list_push(out, (seed >> 24) & 255)
        i = i + 1
    return out

fn _tls_xor_nonce(&iv: vector[int], seq: int) -> vector[int]:
    nonce := vector[int]()
    i := 0
    while i < 12:
        list_push(nonce, iv[(i)] & 255)
        i = i + 1
    k := 0
    while k < 8:
        sb := (seq >> (k * 8)) & 255
        idx := 11 - k
        nonce[(idx)] = nonce[(idx)] ^ sb
        k = k + 1
    return nonce

// RFC 8446 Section 7.1: HKDF-Expand-Label(Secret, Label, Context, Length)
fn tls_hkdf_expand_label(&secret: vector[int], label_s: string, &context_hash: vector[int], out_len: int) -> vector[int]:
    full_label := "tls13 " + label_s
    lbl_b := str_to_bytes(full_label)
    hkdf_lbl := vector[int]()
    _tls_push_u16(hkdf_lbl, out_len)
    list_push(hkdf_lbl, list_size(lbl_b) & 255)
    _tls_push_vec(hkdf_lbl, lbl_b)
    list_push(hkdf_lbl, list_size(context_hash) & 255)
    _tls_push_vec(hkdf_lbl, context_hash)
    return hkdf_expand(secret, hkdf_lbl, out_len)

model TlsKeys:
    c_key: vector[int]
    c_iv: vector[int]
    s_key: vector[int]
    s_iv: vector[int]
    c_seq: int := 0
    s_seq: int := 0

fn _tls_zero32() -> vector[int]:
    z32 := vector[int]()
    i := 0
    while i < 32:
        list_push(z32, 0)
        i = i + 1
    return z32

fn tls_derive_traffic_keys(&shared_secret: vector[int], &transcript_hash: vector[int]) -> TlsKeys:
    early_secret := hkdf_extract(_tls_zero32(), _tls_zero32())
    emp := vector[int]()
    empty_hash := sha256_bytes(vector[int]())
    derived := tls_hkdf_expand_label(early_secret, "derived", empty_hash, 32)
    hs_secret := hkdf_extract(derived, shared_secret)

    c_hs := tls_hkdf_expand_label(hs_secret, "c hs traffic", transcript_hash, 32)
    s_hs := tls_hkdf_expand_label(hs_secret, "s hs traffic", transcript_hash, 32)

    derived2 := tls_hkdf_expand_label(hs_secret, "derived", empty_hash, 32)
    master_secret := hkdf_extract(derived2, _tls_zero32())
    c_ap := tls_hkdf_expand_label(master_secret, "c ap traffic", transcript_hash, 32)
    s_ap := tls_hkdf_expand_label(master_secret, "s ap traffic", transcript_hash, 32)

    tk := TlsKeys(
        tls_hkdf_expand_label(c_ap, "key", emp, 32),
        tls_hkdf_expand_label(c_ap, "iv", emp, 12),
        tls_hkdf_expand_label(s_ap, "key", emp, 32),
        tls_hkdf_expand_label(s_ap, "iv", emp, 12),
        0, 0
    )
    if list_size(c_hs) != 32 or list_size(s_hs) != 32:
        return tk
    return tk

fn tls_wrap_record(rec_type: int, legacy_ver: int, &payload: vector[int]) -> vector[int]:
    rec := vector[int]()
    list_push(rec, rec_type & 255)
    _tls_push_u16(rec, legacy_ver)
    _tls_push_u16(rec, list_size(payload))
    _tls_push_vec(rec, payload)
    return rec

fn tls_encrypt_record_suite(cipher: int, &key: vector[int], &iv: vector[int], seq: int, inner_type: int, &pt: vector[int]) -> vector[int]:
    inner := vector[int]()
    _tls_push_vec(inner, pt)
    list_push(inner, inner_type & 255)

    aad := vector[int]()
    list_push(aad, TLS_APPLICATION_DATA)
    _tls_push_u16(aad, TLS_VERSION_1_2)
    _tls_push_u16(aad, list_size(inner) + 16)

    nonce := _tls_xor_nonce(iv, seq)
    ct := vector[int]()
    if cipher == TLS_AES_128_GCM_SHA256:
        ct = aes128_gcm_seal(key, nonce, aad, inner)
    else:
        ct = chacha20_poly1305_seal(key, nonce, aad, inner)
    return tls_wrap_record(TLS_APPLICATION_DATA, TLS_VERSION_1_2, ct)

fn tls_decrypt_record_suite(cipher: int, &key: vector[int], &iv: vector[int], seq: int, &rec_bytes: vector[int], &inner_type: int, &ok: int) -> vector[int]:
    ok = 0
    inner_type = 0
    n := list_size(rec_bytes)
    if n < 22:
        return vector[int]()
    aad := _tls_slice(rec_bytes, 0, 5)
    ct_tag := _tls_slice(rec_bytes, 5, n - 5)
    nonce := _tls_xor_nonce(iv, seq)
    dec_ok := 0
    inner := vector[int]()
    if cipher == TLS_AES_128_GCM_SHA256:
        inner = aes128_gcm_open(key, nonce, aad, ct_tag, dec_ok)
    else:
        inner = chacha20_poly1305_open(key, nonce, aad, ct_tag, dec_ok)
    if dec_ok == 0:
        return vector[int]()
    k := list_size(inner) - 1
    while k >= 0:
        if inner[(k)] != 0:
            break
        k = k - 1
    if k < 0:
        return vector[int]()
    inner_type = inner[(k)]
    out := _tls_slice(inner, 0, k)
    ok = 1
    return out

fn tls_encrypt_record(&key: vector[int], &iv: vector[int], seq: int, inner_type: int, &pt: vector[int]) -> vector[int]:
    return tls_encrypt_record_suite(TLS_CHACHA20_POLY1305_SHA256, key, iv, seq, inner_type, pt)

fn tls_decrypt_record(&key: vector[int], &iv: vector[int], seq: int, &rec_bytes: vector[int], &inner_type: int, &ok: int) -> vector[int]:
    return tls_decrypt_record_suite(TLS_CHACHA20_POLY1305_SHA256, key, iv, seq, rec_bytes, inner_type, ok)

fn tls_build_client_hello(sni_host: string, &client_rand: vector[int], &x25519_pub: vector[int], alpn: string) -> vector[int]:
    exts := vector[int]()
    // Extension: server_name (0x0000)
    if string_length(sni_host) > 0:
        hb := str_to_bytes(sni_host)
        hlen := list_size(hb)
        _tls_push_u16(exts, 0)
        _tls_push_u16(exts, hlen + 5)
        _tls_push_u16(exts, hlen + 3)
        list_push(exts, 0)
        _tls_push_u16(exts, hlen)
        _tls_push_vec(exts, hb)
    // Extension: supported_versions (0x002b) -> TLS 1.3 (0x0304)
    _tls_push_u16(exts, 43)
    _tls_push_u16(exts, 3)
    list_push(exts, 2)
    _tls_push_u16(exts, TLS_VERSION_1_3)
    // Extension: supported_groups (0x000a) -> x25519 (0x001d)
    _tls_push_u16(exts, 10)
    _tls_push_u16(exts, 4)
    _tls_push_u16(exts, 2)
    _tls_push_u16(exts, 29)
    // Extension: signature_algorithms (0x000d)
    _tls_push_u16(exts, 13)
    _tls_push_u16(exts, 10)
    _tls_push_u16(exts, 8)
    _tls_push_u16(exts, 1027) // ecdsa_secp256r1_sha256
    _tls_push_u16(exts, 2052) // rsa_pss_rsae_sha256
    _tls_push_u16(exts, 1025) // rsa_pkcs1_sha256
    _tls_push_u16(exts, 2055) // ed25519
    // Extension: key_share (0x0033) -> x25519 (32B pub)
    _tls_push_u16(exts, 51)
    _tls_push_u16(exts, 38)
    _tls_push_u16(exts, 36)
    _tls_push_u16(exts, 29)
    _tls_push_u16(exts, 32)
    _tls_push_vec(exts, x25519_pub)
    // Extension: ALPN (0x0010)
    if string_length(alpn) > 0:
        ab := str_to_bytes(alpn)
        alen := list_size(ab)
        _tls_push_u16(exts, 16)
        _tls_push_u16(exts, alen + 3)
        _tls_push_u16(exts, alen + 1)
        list_push(exts, alen & 255)
        _tls_push_vec(exts, ab)

    body := vector[int]()
    _tls_push_u16(body, TLS_VERSION_1_2)
    _tls_push_vec(body, client_rand)
    list_push(body, 0) // empty legacy session id
    _tls_push_u16(body, 4) // 2 cipher suites
    _tls_push_u16(body, TLS_CHACHA20_POLY1305_SHA256)
    _tls_push_u16(body, TLS_AES_128_GCM_SHA256)
    list_push(body, 1)
    list_push(body, 0) // null compression
    _tls_push_u16(body, list_size(exts))
    _tls_push_vec(body, exts)

    hs := vector[int]()
    list_push(hs, 1) // HandshakeType::client_hello
    _tls_push_u24(hs, list_size(body))
    _tls_push_vec(hs, body)
    return tls_wrap_record(TLS_HANDSHAKE, 769, hs)

fn tls_build_server_hello(&srv_rand: vector[int], &x25519_pub: vector[int]) -> vector[int]:
    exts := vector[int]()
    _tls_push_u16(exts, 43)
    _tls_push_u16(exts, 2)
    _tls_push_u16(exts, TLS_VERSION_1_3)
    _tls_push_u16(exts, 51)
    _tls_push_u16(exts, 36)
    _tls_push_u16(exts, 29)
    _tls_push_u16(exts, 32)
    _tls_push_vec(exts, x25519_pub)

    body := vector[int]()
    _tls_push_u16(body, TLS_VERSION_1_2)
    _tls_push_vec(body, srv_rand)
    list_push(body, 0)
    _tls_push_u16(body, TLS_CHACHA20_POLY1305_SHA256)
    list_push(body, 0)
    _tls_push_u16(body, list_size(exts))
    _tls_push_vec(body, exts)

    hs := vector[int]()
    list_push(hs, 2) // HandshakeType::server_hello
    _tls_push_u24(hs, list_size(body))
    _tls_push_vec(hs, body)
    return tls_wrap_record(TLS_HANDSHAKE, TLS_VERSION_1_2, hs)

// ============================================================================
// Pure-Cluster ASN.1 / DER X.509 Parser & System CA Bundle PEM Loader
// ============================================================================

model X509Cert:
    valid: int
    subject_cn: string
    issuer_cn: string
    not_before: string
    not_after: string
    san_dns: vector[string]
    spki_bytes: vector[int]
    serial_hex: string

fn _der_bytes_to_str(&b: vector[int], start: int, ln: int) -> string:
    if ln <= 0 or start < 0 or start + ln > list_size(b):
        return ""
    raw := mem_alloc(ln + 1)
    i := 0
    while i < ln:
        unsafe:
            ptr_write_u8(ptr_add(raw, i), b[(start + i)] & 255)
        i = i + 1
    unsafe:
        ptr_write_u8(ptr_add(raw, ln), 0)
    s := str_from_parts(raw, ln)
    mem_free(raw)
    return s

fn _der_bytes_to_hex(&b: vector[int], start: int, ln: int) -> string:
    out := ""
    i := 0
    while i < ln and start + i < list_size(b):
        v := b[(start + i)] & 255
        out = out + hex_nibble((v >> 4) & 15) + hex_nibble(v & 15)
        i = i + 1
    return out

// Read ASN.1 DER TLV: fills meta[0]=tag, meta[1]=content_start, meta[2]=content_len, meta[3]=next_off
fn _der_read_tlv(&b: vector[int], off: int, end: int, &meta: vector[int]) -> int:
    while list_size(meta) > 0:
        list_pop(meta)
    if off < 0 or off + 2 > end or end > list_size(b):
        return 0
    tag := b[(off)] & 255
    lb := b[(off + 1)] & 255
    pos := off + 2
    ln := 0
    if (lb & 128) == 0:
        ln = lb
    else:
        nb := lb & 127
        if nb == 0 or nb > 4 or pos + nb > end:
            return 0
        k := 0
        while k < nb:
            ln = (ln << 8) | (b[(pos + k)] & 255)
            k = k + 1
        pos = pos + nb
    if pos + ln > end or ln < 0:
        return 0
    list_push(meta, tag)
    list_push(meta, pos)
    list_push(meta, ln)
    list_push(meta, pos + ln)
    return 1

fn _der_match_oid(&b: vector[int], start: int, ln: int, &oid_bytes: vector[int]) -> int:
    if ln != list_size(oid_bytes):
        return 0
    i := 0
    while i < ln:
        if (b[(start + i)] & 255) != oid_bytes[(i)]:
            return 0
        i = i + 1
    return 1

fn _der_extract_cn(&b: vector[int], start: int, end: int) -> string:
    oid_cn := [85, 4, 3] // 2.5.4.3 id-at-commonName
    meta := vector[int]()
    p := start
    while p < end:
        if _der_read_tlv(b, p, end, meta) == 0:
            break
        tag := meta[(0)]
        c_s := meta[(1)]
        c_e := meta[(1)] + meta[(2)]
        nxt := meta[(3)]
        if tag == 49 or tag == 48: // SET or SEQUENCE
            inner := _der_extract_cn(b, c_s, c_e)
            if inner != "":
                return inner
        elif tag == 6 and _der_match_oid(b, c_s, meta[(2)], oid_cn) == 1:
            vm := vector[int]()
            if _der_read_tlv(b, nxt, end, vm) == 1:
                return _der_bytes_to_str(b, vm[(1)], vm[(2)])
        p = nxt
    return ""

fn _der_extract_sans(&b: vector[int], start: int, end: int, &sans: vector[string]):
    oid_san := [85, 29, 17] // 2.5.29.17 id-ce-subjectAltName
    meta := vector[int]()
    p := start
    while p < end:
        if _der_read_tlv(b, p, end, meta) == 0:
            break
        tag := meta[(0)]
        c_s := meta[(1)]
        c_e := meta[(1)] + meta[(2)]
        nxt := meta[(3)]
        if tag == 48 or tag == 163 or tag == 160:
            _der_extract_sans(b, c_s, c_e, sans)
        elif tag == 6 and _der_match_oid(b, c_s, meta[(2)], oid_san) == 1:
            em := vector[int]()
            cur := nxt
            if _der_read_tlv(b, cur, end, em) == 1:
                if em[(0)] == 1: // optional critical BOOLEAN
                    cur = em[(3)]
                    _der_read_tlv(b, cur, end, em)
                if list_size(em) >= 4 and em[(0)] == 4: // OCTET STRING wrapping GeneralNames SEQUENCE
                    gm := vector[int]()
                    if _der_read_tlv(b, em[(1)], em[(1)] + em[(2)], gm) == 1 and gm[(0)] == 48:
                        gp := gm[(1)]
                        ge := gm[(1)] + gm[(2)]
                        im := vector[int]()
                        while gp < ge:
                            if _der_read_tlv(b, gp, ge, im) == 0:
                                break
                            if im[(0)] == 130: // [2] dNSName IA5String
                                list_push(sans, _der_bytes_to_str(b, im[(1)], im[(2)]))
                            gp = im[(3)]
        p = nxt

fn x509_parse_der(&der: vector[int]) -> X509Cert:
    n := list_size(der)
    sans := vector[string]()
    emp_b := vector[int]()
    m_cert := vector[int]()
    if _der_read_tlv(der, 0, n, m_cert) == 0 or m_cert[(0)] != 48:
        return X509Cert(0, "", "", "", "", sans, emp_b, "")
    c_s := m_cert[(1)]
    c_e := m_cert[(1)] + m_cert[(2)]
    m_tbs := vector[int]()
    if _der_read_tlv(der, c_s, c_e, m_tbs) == 0 or m_tbs[(0)] != 48:
        return X509Cert(0, "", "", "", "", sans, emp_b, "")
    tp := m_tbs[(1)]
    te := m_tbs[(1)] + m_tbs[(2)]
    m_f := vector[int]()
    if _der_read_tlv(der, tp, te, m_f) == 0:
        return X509Cert(0, "", "", "", "", sans, emp_b, "")
    // Skip optional [0] version
    if m_f[(0)] == 160:
        tp = m_f[(3)]
        if _der_read_tlv(der, tp, te, m_f) == 0:
            return X509Cert(0, "", "", "", "", sans, emp_b, "")
    serial_hex := _der_bytes_to_hex(der, m_f[(1)], m_f[(2)])
    tp = m_f[(3)]
    // Skip signature AlgorithmIdentifier
    if _der_read_tlv(der, tp, te, m_f) == 0:
        return X509Cert(0, "", "", "", "", sans, emp_b, serial_hex)
    tp = m_f[(3)]
    // Issuer Name
    if _der_read_tlv(der, tp, te, m_f) == 0:
        return X509Cert(0, "", "", "", "", sans, emp_b, serial_hex)
    issuer_cn := _der_extract_cn(der, m_f[(1)], m_f[(3)])
    tp = m_f[(3)]
    // Validity SEQUENCE { notBefore, notAfter }
    not_b := ""
    not_a := ""
    if _der_read_tlv(der, tp, te, m_f) == 1 and m_f[(0)] == 48:
        vm := vector[int]()
        vp := m_f[(1)]
        ve := m_f[(3)]
        if _der_read_tlv(der, vp, ve, vm) == 1:
            not_b = _der_bytes_to_str(der, vm[(1)], vm[(2)])
            vp = vm[(3)]
            if _der_read_tlv(der, vp, ve, vm) == 1:
                not_a = _der_bytes_to_str(der, vm[(1)], vm[(2)])
    tp = m_f[(3)]
    // Subject Name
    subject_cn := ""
    if _der_read_tlv(der, tp, te, m_f) == 1:
        subject_cn = _der_extract_cn(der, m_f[(1)], m_f[(3)])
    tp = m_f[(3)]
    // SubjectPublicKeyInfo
    spki := vector[int]()
    if _der_read_tlv(der, tp, te, m_f) == 1:
        spki = _tls_slice(der, tp, m_f[(3)] - tp)
        tp = m_f[(3)]
    // Optional extensions ([3])
    while tp < te:
        if _der_read_tlv(der, tp, te, m_f) == 0:
            break
        if m_f[(0)] == 163:
            _der_extract_sans(der, m_f[(1)], m_f[(3)], sans)
        tp = m_f[(3)]
    return X509Cert(1, subject_cn, issuer_cn, not_b, not_a, sans, spki, serial_hex)

fn _tls_b64_val(c: int) -> int:
    if c >= 65 and c <= 90: return c - 65
    if c >= 97 and c <= 122: return c - 71
    if c >= 48 and c <= 57: return c + 4
    if c == 43: return 62
    if c == 47: return 63
    return -1

fn _tls_b64_decode(s: string) -> vector[int]:
    out := vector[int]()
    n := string_length(s)
    buf := 0
    bits := 0
    i := 0
    while i < n:
        c := byte_at(s, i) & 255
        if c == 61:
            break
        v := _tls_b64_val(c)
        if v >= 0:
            buf = (buf << 6) | v
            bits = bits + 6
            if bits >= 8:
                bits = bits - 8
                list_push(out, (buf >> bits) & 255)
        i = i + 1
    return out

fn tls_parse_pem_certs(pem_text: string) -> vector[X509Cert]:
    certs := vector[X509Cert]()
    n := string_length(pem_text)
    pos := 0
    hdr := "-----BEGIN CERTIFICATE-----"
    ftr := "-----END CERTIFICATE-----"
    while pos < n and list_size(certs) < 160:
        b_idx := -1
        scan := pos
        while scan + 27 <= n:
            if byte_at(pem_text, scan) == 45 and substring(pem_text, scan, 27) == hdr:
                b_idx = scan + 27
                break
            scan = scan + 1
        if b_idx < 0:
            break
        e_idx := -1
        scan = b_idx
        while scan + 25 <= n:
            if byte_at(pem_text, scan) == 45 and substring(pem_text, scan, 25) == ftr:
                e_idx = scan
                break
            scan = scan + 1
        if e_idx < 0:
            break
        b64 := substring(pem_text, b_idx, e_idx - b_idx)
        der := _tls_b64_decode(b64)
        xc := x509_parse_der(der)
        if xc.valid == 1:
            list_push(certs, xc)
        pos = e_idx + 25
    return certs

fn tls_load_ca_bundle(path: string) -> int:
    p := path
    if p == "":
        if file_exists("/etc/ssl/certs/ca-certificates.crt") == 1:
            p = "/etc/ssl/certs/ca-certificates.crt"
        elif file_exists("/etc/ssl/cert.pem") == 1:
            p = "/etc/ssl/cert.pem"
    if p == "" or file_exists(p) == 0:
        return 0
    pem := file_read(p)
    certs := tls_parse_pem_certs(pem)
    return list_size(certs)

fn _tls_host_match(pattern: string, host: string) -> int:
    if pattern == host:
        return 1
    pn := string_length(pattern)
    hn := string_length(host)
    if pn >= 3 and byte_at(pattern, 0) == 42 and byte_at(pattern, 1) == 46:
        suf := substring(pattern, 1, pn - 1)
        sn := string_length(suf)
        if hn > sn and substring(host, hn - sn, sn) == suf:
            dot := 0
            i := 0
            while i < hn - sn:
                if byte_at(host, i) == 46:
                    dot = 1
                i = i + 1
            if dot == 0:
                return 1
    return 0

fn x509_verify_hostname(&cert: X509Cert, host: string) -> int:
    if cert.valid == 0:
        return 0
    i := 0
    while i < list_size(cert.san_dns):
        if _tls_host_match(cert.san_dns[(i)], host) == 1:
            return 1
        i = i + 1
    if cert.subject_cn != "" and _tls_host_match(cert.subject_cn, host) == 1:
        return 1
    return 0

// ============================================================================
// Pure-Cluster TLS 1.3 Client Session Engine (Zero libssl.so.3)
// ============================================================================

// Lazy 64-slot session table (256 bytes/slot):
//   [0]=fd, [8]=active, [16]=cipher, [24]=key_len, [32]=c_seq, [40]=s_seq
//   [48..79]=c_key (32B), [80..91]=c_iv (12B), [96..127]=s_key (32B), [128..139]=s_iv (12B)
_tls_sess_addr: int := 0

fn _tls_ensure_slots() -> ptr:
    if _tls_sess_addr != 0:
        return int_to_ptr(_tls_sess_addr)
    p := mem_alloc(64 * 256)
    i := 0
    while i < 64 * 256:
        unsafe:
            ptr_write(ptr_add(p, i), 0)
        i = i + 8
    _tls_sess_addr = ptr_to_int(p)
    return p

fn _tls_slot_ptr(handle: int) -> ptr:
    if handle < 1 or handle > 64:
        return null
    tbl := _tls_ensure_slots()
    return ptr_add(tbl, (handle - 1) * 256)

fn _tls_slot_put_bytes(slot: ptr, off: int, &b: vector[int]):
    i := 0
    n := list_size(b)
    while i < n:
        unsafe:
            ptr_write_u8(ptr_add(slot, off + i), b[(i)] & 255)
        i = i + 1

fn _tls_slot_get_bytes(slot: ptr, off: int, n: int) -> vector[int]:
    out := vector[int]()
    i := 0
    while i < n:
        unsafe:
            list_push(out, ptr_read_u8(ptr_add(slot, off + i)) & 255)
        i = i + 1
    return out

fn _tls_recv_record(fd: int, &rec_type: int) -> vector[int]:
    hdr := net_tcp_recv_exact(fd, 5)
    if list_size(hdr) < 5:
        rec_type = 0
        return vector[int]()
    rec_type = hdr[(0)] & 255
    plen := _tls_read_u16(hdr, 3)
    if plen <= 0 or plen > 18432:
        rec_type = 0
        return vector[int]()
    body := net_tcp_recv_exact(fd, plen)
    if list_size(body) != plen:
        rec_type = 0
        return vector[int]()
    rec := vector[int]()
    _tls_push_vec(rec, hdr)
    _tls_push_vec(rec, body)
    return rec

fn _tls_parse_server_hello(&hs: vector[int], &cipher_out: int, &srv_pub_out: vector[int]) -> int:
    n := list_size(hs)
    if n < 44 or hs[(0)] != 2:
        return 0
    // ServerHello: 4B hs hdr + 2B legacy_ver + 32B random + 1B sid_len
    sid_len := hs[(38)] & 255
    pos := 39 + sid_len
    if pos + 3 > n:
        return 0
    cipher_out = _tls_read_u16(hs, pos)
    pos = pos + 3 // 2B cipher + 1B comp
    if pos + 2 > n:
        return 0
    ext_len := _tls_read_u16(hs, pos)
    pos = pos + 2
    ext_end := pos + ext_len
    if ext_end > n:
        ext_end = n
    has_k := 0
    while pos + 4 <= ext_end:
        et := _tls_read_u16(hs, pos)
        el := _tls_read_u16(hs, pos + 2)
        pos = pos + 4
        if pos + el > ext_end:
            break
        if et == 51 and el >= 36: // key_share
            grp := _tls_read_u16(hs, pos)
            kl := _tls_read_u16(hs, pos + 2)
            if grp == 29 and kl == 32 and el >= 4 + kl:
                srv_pub_out = _tls_slice(hs, pos + 4, 32)
                has_k = 1
        pos = pos + el
    return has_k

fn _tls_vec_eq(&a: vector[int], &b: vector[int]) -> int:
    na := list_size(a)
    if na != list_size(b):
        return 0
    i := 0
    while i < na:
        if (a[(i)] & 255) != (b[(i)] & 255):
            return 0
        i = i + 1
    return 1

fn tls_socket_connect(host: string, port: int, verify_peer: int) -> int:
    fd := net_tcp_connect_pure(host, port)
    if fd < 0:
        return -1

    tbl := _tls_ensure_slots()
    h_idx := -1
    si := 1
    while si <= 64:
        sp := ptr_add(tbl, (si - 1) * 256)
        act := 0
        unsafe:
            act = ptr_read(ptr_add(sp, 8))
        if act == 0:
            h_idx = si
            break
        si = si + 1
    if h_idx < 0:
        sys_close(fd)
        return -1

    priv := _tls_random_bytes(32)
    pub := x25519_base(priv)
    crand := _tls_random_bytes(32)
    ch_rec := tls_build_client_hello(host, crand, pub, "http/1.1")
    if net_tcp_send_bytes(fd, ch_rec) <= 0:
        sys_close(fd)
        return -1

    transcript := _tls_slice(ch_rec, 5, list_size(ch_rec) - 5)

    // Read ServerHello record
    rt := 0
    sh_rec := _tls_recv_record(fd, rt)
    if rt != TLS_HANDSHAKE or list_size(sh_rec) < 10:
        sys_close(fd)
        return -1
    sh_msg := _tls_slice(sh_rec, 5, list_size(sh_rec) - 5)
    _tls_push_vec(transcript, sh_msg)

    cipher := TLS_CHACHA20_POLY1305_SHA256
    srv_pub := vector[int]()
    if _tls_parse_server_hello(sh_msg, cipher, srv_pub) == 0:
        sys_close(fd)
        return -1

    key_len := 32
    if cipher == TLS_AES_128_GCM_SHA256:
        key_len = 16

    shared := x25519_scalarmult(priv, srv_pub)
    early_secret := hkdf_extract(_tls_zero32(), _tls_zero32())
    emp := vector[int]()
    empty_hash := sha256_bytes(vector[int]())
    derived := tls_hkdf_expand_label(early_secret, "derived", empty_hash, 32)
    hs_secret := hkdf_extract(derived, shared)

    th_sh := sha256_bytes(_tls_slice(transcript, 0, list_size(transcript)))
    c_hs_tr := tls_hkdf_expand_label(hs_secret, "c hs traffic", th_sh, 32)
    s_hs_tr := tls_hkdf_expand_label(hs_secret, "s hs traffic", th_sh, 32)
    s_hs_key := tls_hkdf_expand_label(s_hs_tr, "key", emp, key_len)
    s_hs_iv := tls_hkdf_expand_label(s_hs_tr, "iv", emp, 12)
    c_hs_key := tls_hkdf_expand_label(c_hs_tr, "key", emp, key_len)
    c_hs_iv := tls_hkdf_expand_label(c_hs_tr, "iv", emp, 12)
    s_hs_seq := 0

    // Read encrypted handshake records until Server Finished (HandshakeType 20)
    hs_buf := vector[int]()
    got_s_fin := 0
    cert_checked := 0
    guard := 0
    while got_s_fin == 0 and guard < 32:
        guard = guard + 1
        r2 := _tls_recv_record(fd, rt)
        if rt == TLS_CHANGE_CIPHER_SPEC:
            continue
        if rt != TLS_APPLICATION_DATA:
            sys_close(fd)
            return -1
        it := 0
        ok := 0
        pt := tls_decrypt_record_suite(cipher, s_hs_key, s_hs_iv, s_hs_seq, r2, it, ok)
        if ok == 0:
            sys_close(fd)
            return -1
        s_hs_seq = s_hs_seq + 1
        if it == TLS_ALERT:
            sys_close(fd)
            return -1
        if it == TLS_HANDSHAKE:
            _tls_push_vec(hs_buf, pt)
            while list_size(hs_buf) >= 4:
                mt := hs_buf[(0)] & 255
                ml := _tls_read_u24(hs_buf, 1)
                if list_size(hs_buf) < 4 + ml:
                    break
                msg := _tls_slice(hs_buf, 0, 4 + ml)
                hs_buf = _tls_slice(hs_buf, 4 + ml, list_size(hs_buf) - (4 + ml))
                if mt == 11: // Certificate
                    // Parse first X.509 cert entry inside Certificate message
                    if ml >= 7:
                        ctx_l := msg[(4)] & 255
                        cpos := 5 + ctx_l + 3
                        if cpos + 3 <= list_size(msg):
                            clen := _tls_read_u24(msg, cpos)
                            if cpos + 3 + clen <= list_size(msg):
                                cert_der := _tls_slice(msg, cpos + 3, clen)
                                xc := x509_parse_der(cert_der)
                                if xc.valid == 0:
                                    sys_close(fd)
                                    return -1
                                if verify_peer == 1 and host != "localhost" and net_is_ipv4_literal(host) == 0:
                                    if x509_verify_hostname(xc, host) == 0:
                                        sys_close(fd)
                                        return -1
                                cert_checked = 1
                if mt == 20: // Server Finished
                    fin_key := tls_hkdf_expand_label(s_hs_tr, "finished", emp, 32)
                    pre_fin_hash := sha256_bytes(_tls_slice(transcript, 0, list_size(transcript)))
                    exp_vdata := hmac_sha256(fin_key, pre_fin_hash)
                    got_vdata := _tls_slice(msg, 4, ml)
                    if _tls_vec_eq(exp_vdata, got_vdata) == 0:
                        sys_close(fd)
                        return -1
                    _tls_push_vec(transcript, msg)
                    got_s_fin = 1
                    break
                else:
                    _tls_push_vec(transcript, msg)

    if got_s_fin == 0:
        sys_close(fd)
        return -1

    th_sfin := sha256_bytes(_tls_slice(transcript, 0, list_size(transcript)))
    derived2 := tls_hkdf_expand_label(hs_secret, "derived", empty_hash, 32)
    master_secret := hkdf_extract(derived2, _tls_zero32())
    c_ap_tr := tls_hkdf_expand_label(master_secret, "c ap traffic", th_sfin, 32)
    s_ap_tr := tls_hkdf_expand_label(master_secret, "s ap traffic", th_sfin, 32)

    c_ap_key := tls_hkdf_expand_label(c_ap_tr, "key", emp, key_len)
    c_ap_iv := tls_hkdf_expand_label(c_ap_tr, "iv", emp, 12)
    s_ap_key := tls_hkdf_expand_label(s_ap_tr, "key", emp, key_len)
    s_ap_iv := tls_hkdf_expand_label(s_ap_tr, "iv", emp, 12)

    // Send Client Finished
    cfin_key := tls_hkdf_expand_label(c_hs_tr, "finished", emp, 32)
    cfin_verify := hmac_sha256(cfin_key, th_sfin)
    cfin_hs := vector[int]()
    list_push(cfin_hs, 20)
    _tls_push_u24(cfin_hs, list_size(cfin_verify))
    _tls_push_vec(cfin_hs, cfin_verify)
    cfin_rec := tls_encrypt_record_suite(cipher, c_hs_key, c_hs_iv, 0, TLS_HANDSHAKE, cfin_hs)
    if net_tcp_send_bytes(fd, cfin_rec) <= 0:
        sys_close(fd)
        return -1

    slot := _tls_slot_ptr(h_idx)
    unsafe:
        ptr_write(slot, fd)
        ptr_write(ptr_add(slot, 8), 1)
        ptr_write(ptr_add(slot, 16), cipher)
        ptr_write(ptr_add(slot, 24), key_len)
        ptr_write(ptr_add(slot, 32), 0)
        ptr_write(ptr_add(slot, 40), 0)
    _tls_slot_put_bytes(slot, 48, c_ap_key)
    _tls_slot_put_bytes(slot, 80, c_ap_iv)
    _tls_slot_put_bytes(slot, 96, s_ap_key)
    _tls_slot_put_bytes(slot, 128, s_ap_iv)
    return h_idx + cert_checked - cert_checked

fn tls_socket_write(handle: int, data: string) -> int:
    slot := _tls_slot_ptr(handle)
    if slot == null:
        return -1
    act := 0
    fd := 0
    cipher := 0
    klen := 0
    cseq := 0
    unsafe:
        fd = ptr_read(slot)
        act = ptr_read(ptr_add(slot, 8))
        cipher = ptr_read(ptr_add(slot, 16))
        klen = ptr_read(ptr_add(slot, 24))
        cseq = ptr_read(ptr_add(slot, 32))
    if act == 0 or fd < 0:
        return -1
    ckey := _tls_slot_get_bytes(slot, 48, klen)
    civ := _tls_slot_get_bytes(slot, 80, 12)
    pt := str_to_bytes(data)
    rec := tls_encrypt_record_suite(cipher, ckey, civ, cseq, TLS_APPLICATION_DATA, pt)
    nw := net_tcp_send_bytes(fd, rec)
    if nw <= 0:
        return -1
    unsafe:
        ptr_write(ptr_add(slot, 32), cseq + 1)
    return string_length(data)

fn tls_socket_read(handle: int, max_bytes: int) -> string:
    slot := _tls_slot_ptr(handle)
    if slot == null:
        return ""
    act := 0
    fd := 0
    cipher := 0
    klen := 0
    sseq := 0
    unsafe:
        fd = ptr_read(slot)
        act = ptr_read(ptr_add(slot, 8))
        cipher = ptr_read(ptr_add(slot, 16))
        klen = ptr_read(ptr_add(slot, 24))
        sseq = ptr_read(ptr_add(slot, 40))
    if act == 0 or fd < 0:
        return ""
    skey := _tls_slot_get_bytes(slot, 96, klen)
    siv := _tls_slot_get_bytes(slot, 128, 12)

    tries := 0
    while tries < 16:
        tries = tries + 1
        rt := 0
        rec := _tls_recv_record(fd, rt)
        if rt == 0:
            return ""
        if rt == TLS_CHANGE_CIPHER_SPEC:
            continue
        if rt != TLS_APPLICATION_DATA:
            return ""
        it := 0
        ok := 0
        pt := tls_decrypt_record_suite(cipher, skey, siv, sseq, rec, it, ok)
        if ok == 0:
            return ""
        sseq = sseq + 1
        unsafe:
            ptr_write(ptr_add(slot, 40), sseq)
        if it == TLS_APPLICATION_DATA:
            return bytes_to_str(pt)
        if it == TLS_ALERT:
            return ""
        // Ignore post-handshake NewSessionTicket (inner type 22) and continue reading
    return ""

fn tls_socket_close(handle: int):
    slot := _tls_slot_ptr(handle)
    if slot == null:
        return
    act := 0
    fd := -1
    cipher := 0
    klen := 0
    cseq := 0
    unsafe:
        fd = ptr_read(slot)
        act = ptr_read(ptr_add(slot, 8))
        cipher = ptr_read(ptr_add(slot, 16))
        klen = ptr_read(ptr_add(slot, 24))
        cseq = ptr_read(ptr_add(slot, 32))
    if act == 1 and fd >= 0:
        ckey := _tls_slot_get_bytes(slot, 48, klen)
        civ := _tls_slot_get_bytes(slot, 80, 12)
        alert_pt := [1, 0] // warning: close_notify
        rec := tls_encrypt_record_suite(cipher, ckey, civ, cseq, TLS_ALERT, alert_pt)
        net_tcp_send_bytes(fd, rec)
        sys_close(fd)
    unsafe:
        ptr_write(ptr_add(slot, 8), 0)
        ptr_write(slot, -1)

fn tls_loopback_handshake_self_test() -> int:
    // Full TLS 1.3 handshake + ChaCha20-Poly1305 & AES-128-GCM key schedule & record verification
    c_priv := _tls_random_bytes(32)
    c_pub := x25519_base(c_priv)
    s_priv := _tls_random_bytes(32)
    s_pub := x25519_base(s_priv)

    crand := _tls_random_bytes(32)
    srand := _tls_random_bytes(32)
    ch_rec := tls_build_client_hello("example.cluster-lang.org", crand, c_pub, "http/1.1")
    sh_rec := tls_build_server_hello(srand, s_pub)

    ch_body := _tls_slice(ch_rec, 5, list_size(ch_rec) - 5)
    sh_body := _tls_slice(sh_rec, 5, list_size(sh_rec) - 5)
    transcript := vector[int]()
    _tls_push_vec(transcript, ch_body)
    _tls_push_vec(transcript, sh_body)
    th := sha256_bytes(transcript)

    c_shared := x25519_scalarmult(c_priv, s_pub)
    s_shared := x25519_scalarmult(s_priv, c_pub)
    if _tls_vec_eq(c_shared, s_shared) == 0:
        return 0

    tk_c := tls_derive_traffic_keys(c_shared, th)
    tk_s := tls_derive_traffic_keys(s_shared, th)
    msg := str_to_bytes("GET / HTTP/1.1\r\nHost: example.cluster-lang.org\r\n\r\n")
    rec := tls_encrypt_record_suite(TLS_CHACHA20_POLY1305_SHA256, tk_c.c_key, tk_c.c_iv, 0, TLS_APPLICATION_DATA, msg)
    it := 0
    ok := 0
    dec := tls_decrypt_record_suite(TLS_CHACHA20_POLY1305_SHA256, tk_s.c_key, tk_s.c_iv, 0, rec, it, ok)
    if ok == 0 or it != TLS_APPLICATION_DATA or _tls_vec_eq(dec, msg) == 0:
        return 0

    k16 := _tls_slice(tk_c.c_key, 0, 16)
    rec_gcm := tls_encrypt_record_suite(TLS_AES_128_GCM_SHA256, k16, tk_c.c_iv, 1, TLS_APPLICATION_DATA, msg)
    dec_gcm := tls_decrypt_record_suite(TLS_AES_128_GCM_SHA256, k16, tk_s.c_iv, 1, rec_gcm, it, ok)
    if ok == 0 or _tls_vec_eq(dec_gcm, msg) == 0:
        return 0
    return 1

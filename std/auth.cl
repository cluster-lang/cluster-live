// ============================================================================
// Cluster Standard Library: JWT, OAuth2 PKCE & RBAC Security (std/auth.cl)
// Pure Cluster — HS256 & EdDSA JWTs, Base64URL, PKCE S256, RBAC Evaluator.
// Works on --llvm, cl run (cl-il), and --static-pure.
// ============================================================================

import "std/crypto.cl"
import "std/json.cl"

fn _auth_b64url_char(idx: int) -> string:
    alpha := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
    if idx < 0 or idx >= 64: return "A"
    return chr(byte_at(alpha, idx))

fn _auth_b64url_val(c: int) -> int:
    if c >= 65 and c <= 90: return c - 65
    if c >= 97 and c <= 122: return (c - 97) + 26
    if c >= 48 and c <= 57: return (c - 48) + 52
    if c == 45 or c == 43: return 62
    if c == 95 or c == 47: return 63
    return -1

fn b64url_encode(&raw: vector[int]) -> string:
    n := len(raw)
    let mut out: string = ""
    let mut i: int = 0
    while i < n:
        b0 := raw[i] & 255
        let mut b1: int = 0
        let mut b2: int = 0
        has1 := 0
        has2 := 0
        if i + 1 < n:
            b1 = raw[i + 1] & 255
            has1 = 1
        if i + 2 < n:
            b2 = raw[i + 2] & 255
            has2 = 1
        trip := (b0 << 16) | (b1 << 8) | b2
        out = out + _auth_b64url_char((trip >> 18) & 63)
        out = out + _auth_b64url_char((trip >> 12) & 63)
        if has1 == 1:
            out = out + _auth_b64url_char((trip >> 6) & 63)
        if has2 == 1:
            out = out + _auth_b64url_char(trip & 63)
        i = i + 3
    return out

fn b64url_encode_str(s: string) -> string:
    b := str_to_bytes(s)
    return b64url_encode(b)

fn b64url_decode(s: string) -> vector[int]:
    let out: vector[int] = []
    let vals: vector[int] = []
    let mut i: int = 0
    n := string_length(s)
    while i < n:
        c := byte_at(s, i)
        if c != 61:
            v := _auth_b64url_val(c)
            if v >= 0: vals.push(v)
        i = i + 1
    m := len(vals)
    i = 0
    while i + 1 < m:
        v0 := vals[i]
        v1 := vals[i + 1]
        out.push(((v0 << 2) | (v1 >> 4)) & 255)
        if i + 2 < m:
            v2 := vals[i + 2]
            out.push((((v1 & 15) << 4) | (v2 >> 2)) & 255)
            if i + 3 < m:
                v3 := vals[i + 3]
                out.push((((v2 & 3) << 6) | v3) & 255)
        i = i + 4
    return out

fn b64url_decode_str(s: string) -> string:
    b := b64url_decode(s)
    let mut out: string = ""
    let mut i: int = 0
    while i < len(b):
        out = out + chr(b[i] & 255)
        i = i + 1
    return out

fn _auth_split_dot(s: string) -> vector[string]:
    let parts: vector[string] = []
    let mut cur: string = ""
    let mut i: int = 0
    n := string_length(s)
    while i < n:
        c := byte_at(s, i)
        if c == 46:
            parts.push(cur)
            cur = ""
        else:
            cur = cur + chr(c)
        i = i + 1
    parts.push(cur)
    return parts

fn jwt_sign_hs256(sub: string, iss: string, exp_ts: int, secret: string, role: string = "user") -> string:
    q := chr(34)
    lb := chr(123)
    rb := chr(125)
    hdr := lb + q + "alg" + q + ":" + q + "HS256" + q + "," + q + "typ" + q + ":" + q + "JWT" + q + rb
    pay := lb + q + "sub" + q + ":" + q + sub + q + "," + q + "iss" + q + ":" + q + iss + q + "," + q + "role" + q + ":" + q + role + q + "," + q + "exp" + q + ":" + str(exp_ts) + rb
    signing_in := b64url_encode_str(hdr) + "." + b64url_encode_str(pay)
    sig := hmac_sha256(str_to_bytes(secret), str_to_bytes(signing_in))
    return signing_in + "." + b64url_encode(sig)

fn jwt_verify_hs256(token: string, secret: string, now_ts: int) -> int:
    parts := _auth_split_dot(token)
    if len(parts) != 3:
        return 0
    signing_in := parts[0] + "." + parts[1]
    exp_sig := hmac_sha256(str_to_bytes(secret), str_to_bytes(signing_in))
    got_sig := b64url_decode(parts[2])
    if len(exp_sig) != len(got_sig):
        return 0
    let mut diff: int = 0
    let mut i: int = 0
    while i < len(exp_sig):
        diff = diff | (exp_sig[i] ^ got_sig[i])
        i = i + 1
    if diff != 0:
        return 0
    pay_str := b64url_decode_str(parts[1])
    doc := json_parse(pay_str)
    if doc.ok == 0 or doc.root < 0:
        return 0
    exp_v := doc.get_int(doc.root, "exp", 0)
    if exp_v > 0 and now_ts > exp_v:
        return 0
    return 1

fn jwt_sign_eddsa(sub: string, iss: string, exp_ts: int, &seed32: vector[int], role: string = "user") -> string:
    q := chr(34)
    lb := chr(123)
    rb := chr(125)
    hdr := lb + q + "alg" + q + ":" + q + "EdDSA" + q + "," + q + "typ" + q + ":" + q + "JWT" + q + rb
    pay := lb + q + "sub" + q + ":" + q + sub + q + "," + q + "iss" + q + ":" + q + iss + q + "," + q + "role" + q + ":" + q + role + q + "," + q + "exp" + q + ":" + str(exp_ts) + rb
    signing_in := b64url_encode_str(hdr) + "." + b64url_encode_str(pay)
    msg := str_to_bytes(signing_in)
    sig := ed25519_sign(seed32, msg)
    return signing_in + "." + b64url_encode(sig)

fn jwt_verify_eddsa(token: string, &pk32: vector[int], now_ts: int) -> int:
    parts := _auth_split_dot(token)
    if len(parts) != 3:
        return 0
    signing_in := parts[0] + "." + parts[1]
    msg := str_to_bytes(signing_in)
    sig := b64url_decode(parts[2])
    if ed25519_verify(pk32, msg, sig) == 0:
        return 0
    pay_str := b64url_decode_str(parts[1])
    doc := json_parse(pay_str)
    if doc.ok == 0 or doc.root < 0:
        return 0
    exp_v := doc.get_int(doc.root, "exp", 0)
    if exp_v > 0 and now_ts > exp_v:
        return 0
    return 1

fn jwt_claim_str(token: string, key: string) -> string:
    parts := _auth_split_dot(token)
    if len(parts) < 2: return ""
    doc := json_parse(b64url_decode_str(parts[1]))
    if doc.ok == 0 or doc.root < 0: return ""
    return doc.get_str(doc.root, key, "")

fn oauth2_pkce_challenge_s256(verifier: string) -> string:
    d := sha256_bytes(str_to_bytes(verifier))
    return b64url_encode(d)

fn oauth2_authorize_url(auth_endpoint: string, client_id: string, redirect_uri: string, scope: string, state: string, code_challenge: string) -> string:
    return auth_endpoint + "?response_type=code&client_id=" + client_id + "&redirect_uri=" + redirect_uri + "&scope=" + scope + "&state=" + state + "&code_challenge=" + code_challenge + "&code_challenge_method=S256"

model RbacPolicy:
    roles: vector[string]
    perms: vector[string]

fn rbac_new() -> RbacPolicy:
    let rs: vector[string] = []
    let ps: vector[string] = []
    return RbacPolicy(roles=rs, perms=ps)

fn rbac_allow(&p: RbacPolicy, role: string, perm: string):
    p.roles.push(role)
    p.perms.push(perm)

fn rbac_check(&p: RbacPolicy, role: string, perm: string) -> int:
    let mut i: int = 0
    while i < len(p.roles):
        if p.roles[i] == role and (p.perms[i] == perm or p.perms[i] == "*"):
            return 1
        i = i + 1
    return 0

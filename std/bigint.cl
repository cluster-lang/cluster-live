// Cluster Standard Library: Arbitrary Precision, Complex & Quaternions (std/bigint.cl)
// Pure Cluster (zero libc): BigInt (Karatsuba + binary modexp), BigRational,
// BigDecimal, Complex64, and Quaternion.

import "std/fmath.cl"

// ----------------------------------------------------------------------------
// 1. BigInt (Base 10^9 limbs stored little-endian: limbs[0] = least sig)
// ----------------------------------------------------------------------------

model BigInt:
    limbs: vector[int]
    neg: int := 0

fn _bi_trim(&a: BigInt):
    while len(a.limbs) > 1 and a.limbs[len(a.limbs) - 1] == 0:
        a.limbs.pop()
    if len(a.limbs) == 0:
        a.limbs.push(0)
        a.neg = 0
    elif len(a.limbs) == 1 and a.limbs[0] == 0:
        a.neg = 0

fn bigint_zero() -> BigInt:
    let l: vector[int] = [0]
    return BigInt(limbs=l, neg=0)

fn bigint_from_int(v: int) -> BigInt:
    if v == 0:
        return bigint_zero()
    let mut neg: int = 0
    let mut x: int = v
    if x < 0:
        neg = 1
        x = 0 - x
    let base: int = 1000000000
    let l: vector[int] = []
    while x > 0:
        l.push(x % base)
        x = x / base
    return BigInt(limbs=l, neg=neg)

fn bigint_from_str(s: string) -> BigInt:
    n := string_length(s)
    if n == 0:
        return bigint_zero()
    let mut start: int = 0
    let mut neg: int = 0
    if byte_at(s, 0) == 45:
        neg = 1
        start = 1
    elif byte_at(s, 0) == 43:
        start = 1
    while start < n and byte_at(s, start) == 48:
        start = start + 1
    if start >= n:
        return bigint_zero()
    let l: vector[int] = []
    let mut pos: int = n
    while pos > start:
        let mut st: int = pos - 9
        if st < start:
            st = start
        let mut val: int = 0
        let mut k: int = st
        while k < pos:
            b := byte_at(s, k)
            if b >= 48 and b <= 57:
                val = val * 10 + (b - 48)
            k = k + 1
        l.push(val)
        pos = st
    out := BigInt(limbs=l, neg=neg)
    _bi_trim(out)
    return out

fn bigint_to_str(&a: BigInt) -> string:
    _bi_trim(a)
    if len(a.limbs) == 1 and a.limbs[0] == 0:
        return "0"
    let mut out: string = ""
    if a.neg == 1:
        out = "-"
    top := a.limbs[len(a.limbs) - 1]
    out = out + str(top)
    let mut i: int = len(a.limbs) - 2
    while i >= 0:
        chunk := str(a.limbs[i])
        let mut pad: int = 9 - string_length(chunk)
        while pad > 0:
            out = out + "0"
            pad = pad - 1
        out = out + chunk
        i = i - 1
    return out

fn bigint_clone(&a: BigInt) -> BigInt:
    let l: vector[int] = []
    let mut i: int = 0
    while i < len(a.limbs):
        l.push(a.limbs[i])
        i = i + 1
    return BigInt(limbs=l, neg=a.neg)

fn bigint_cmp_abs(&a: BigInt, &b: BigInt) -> int:
    _bi_trim(a)
    _bi_trim(b)
    na := len(a.limbs)
    nb := len(b.limbs)
    if na != nb:
        if na < nb: return -1
        return 1
    let mut i: int = na - 1
    while i >= 0:
        if a.limbs[i] != b.limbs[i]:
            if a.limbs[i] < b.limbs[i]: return -1
            return 1
        i = i - 1
    return 0

fn bigint_cmp(&a: BigInt, &b: BigInt) -> int:
    _bi_trim(a)
    _bi_trim(b)
    if a.neg != b.neg:
        if a.neg == 1: return -1
        return 1
    c := bigint_cmp_abs(a, b)
    if a.neg == 1:
        return 0 - c
    return c

fn _bi_add_abs(&a: BigInt, &b: BigInt) -> BigInt:
    base := 1000000000
    na := len(a.limbs)
    nb := len(b.limbs)
    let mut nmax: int = na
    if nb > nmax: nmax = nb
    let res: vector[int] = []
    let mut carry: int = 0
    let mut i: int = 0
    while i < nmax or carry > 0:
        let mut s: int = carry
        if i < na: s = s + a.limbs[i]
        if i < nb: s = s + b.limbs[i]
        if s >= base:
            res.push(s - base)
            carry = 1
        else:
            res.push(s)
            carry = 0
        i = i + 1
    out := BigInt(limbs=res, neg=0)
    _bi_trim(out)
    return out

fn _bi_sub_abs(&a: BigInt, &b: BigInt) -> BigInt:
    // Assumes |a| >= |b|
    base := 1000000000
    na := len(a.limbs)
    nb := len(b.limbs)
    let res: vector[int] = []
    let mut brw: int = 0
    let mut i: int = 0
    while i < na:
        let mut d: int = a.limbs[i] - brw
        if i < nb: d = d - b.limbs[i]
        if d < 0:
            d = d + base
            brw = 1
        else:
            brw = 0
        res.push(d)
        i = i + 1
    out := BigInt(limbs=res, neg=0)
    _bi_trim(out)
    return out

fn bigint_neg(&a: BigInt) -> BigInt:
    out := bigint_clone(a)
    if not (len(out.limbs) == 1 and out.limbs[0] == 0):
        out.neg = 1 - out.neg
    return out

fn bigint_add(&a: BigInt, &b: BigInt) -> BigInt:
    if a.neg == b.neg:
        out := _bi_add_abs(a, b)
        out.neg = a.neg
        _bi_trim(out)
        return out
    c := bigint_cmp_abs(a, b)
    if c == 0:
        return bigint_zero()
    if c > 0:
        out := _bi_sub_abs(a, b)
        out.neg = a.neg
        return out
    out := _bi_sub_abs(b, a)
    out.neg = b.neg
    return out

fn bigint_sub(&a: BigInt, &b: BigInt) -> BigInt:
    nb := bigint_neg(b)
    return bigint_add(a, nb)

fn _bi_shift_limbs(&a: BigInt, k: int) -> BigInt:
    if len(a.limbs) == 1 and a.limbs[0] == 0:
        return bigint_zero()
    let l: vector[int] = []
    let mut i: int = 0
    while i < k:
        l.push(0)
        i = i + 1
    i = 0
    while i < len(a.limbs):
        l.push(a.limbs[i])
        i = i + 1
    return BigInt(limbs=l, neg=0)

fn _bi_slice_limbs(&a: BigInt, lo: int, hi: int) -> BigInt:
    let l: vector[int] = []
    let mut i: int = lo
    na := len(a.limbs)
    while i < hi and i < na:
        l.push(a.limbs[i])
        i = i + 1
    if len(l) == 0:
        l.push(0)
    out := BigInt(limbs=l, neg=0)
    _bi_trim(out)
    return out

fn _bi_mul_schoolbook(&a: BigInt, &b: BigInt) -> BigInt:
    base := 1000000000
    na := len(a.limbs)
    nb := len(b.limbs)
    let res: vector[int] = []
    let mut i: int = 0
    while i < na + nb + 1:
        res.push(0)
        i = i + 1
    i = 0
    while i < na:
        let mut carry: int = 0
        let mut j: int = 0
        while j < nb:
            prod := a.limbs[i] * b.limbs[j] + res[i + j] + carry
            res[i + j] = prod % base
            carry = prod / base
            j = j + 1
        res[i + nb] = res[i + nb] + carry
        i = i + 1
    out := BigInt(limbs=res, neg=0)
    _bi_trim(out)
    return out

fn _bi_mul_karatsuba(&a: BigInt, &b: BigInt) -> BigInt:
    na := len(a.limbs)
    nb := len(b.limbs)
    if na < 24 or nb < 24:
        return _bi_mul_schoolbook(a, b)
    let mut n: int = na
    if nb > n: n = nb
    m := n / 2
    lo_a := _bi_slice_limbs(a, 0, m)
    hi_a := _bi_slice_limbs(a, m, na)
    lo_b := _bi_slice_limbs(b, 0, m)
    hi_b := _bi_slice_limbs(b, m, nb)
    z0 := _bi_mul_karatsuba(lo_a, lo_b)
    z2 := _bi_mul_karatsuba(hi_a, hi_b)
    sa := _bi_add_abs(lo_a, hi_a)
    sb := _bi_add_abs(lo_b, hi_b)
    z1 := _bi_mul_karatsuba(sa, sb)
    z1 = _bi_sub_abs(z1, z0)
    z1 = _bi_sub_abs(z1, z2)
    z2s := _bi_shift_limbs(z2, 2 * m)
    z1s := _bi_shift_limbs(z1, m)
    tmp := _bi_add_abs(z2s, z1s)
    return _bi_add_abs(tmp, z0)

fn bigint_mul(&a: BigInt, &b: BigInt) -> BigInt:
    _bi_trim(a)
    _bi_trim(b)
    out := _bi_mul_karatsuba(a, b)
    if a.neg != b.neg and not (len(out.limbs) == 1 and out.limbs[0] == 0):
        out.neg = 1
    return out

fn _bi_mul_small(&a: BigInt, m: int) -> BigInt:
    if m == 0: return bigint_zero()
    base := 1000000000
    let res: vector[int] = []
    let mut carry: int = 0
    let mut i: int = 0
    while i < len(a.limbs):
        prod := a.limbs[i] * m + carry
        res.push(prod % base)
        carry = prod / base
        i = i + 1
    if carry > 0:
        res.push(carry)
    out := BigInt(limbs=res, neg=0)
    _bi_trim(out)
    return out

fn _bi_copy_into(&dst: BigInt, &src: BigInt):
    dst.limbs = src.limbs
    dst.neg = src.neg

fn bigint_divmod(&a: BigInt, &b: BigInt, &rem_out: BigInt) -> BigInt:
    _bi_trim(a)
    _bi_trim(b)
    if len(b.limbs) == 1 and b.limbs[0] == 0:
        z := bigint_zero()
        _bi_copy_into(rem_out, z)
        return bigint_zero()
    if bigint_cmp_abs(a, b) < 0:
        c := bigint_clone(a)
        _bi_copy_into(rem_out, c)
        return bigint_zero()
    base := 1000000000
    let mut cur := bigint_zero()
    na := len(a.limbs)
    let q_rev: vector[int] = []
    let mut i: int = na - 1
    while i >= 0:
        // cur = cur * base + a.limbs[i]
        cur = _bi_shift_limbs(cur, 1)
        cur.limbs[0] = a.limbs[i]
        _bi_trim(cur)
        // Binary search q_limb in [0, base - 1]
        let mut lo: int = 0
        let mut hi: int = base - 1
        let mut qd: int = 0
        while lo <= hi:
            mid := (lo + hi) / 2
            cand := _bi_mul_small(b, mid)
            if bigint_cmp_abs(cand, cur) <= 0:
                qd = mid
                lo = mid + 1
            else:
                hi = mid - 1
        if qd > 0:
            sub_v := _bi_mul_small(b, qd)
            cur = _bi_sub_abs(cur, sub_v)
        q_rev.push(qd)
        i = i - 1
    let ql: vector[int] = []
    let mut k: int = len(q_rev) - 1
    while k >= 0:
        ql.push(q_rev[k])
        k = k - 1
    q := BigInt(limbs=ql, neg=0)
    if a.neg != b.neg and not (len(q.limbs) == 1 and q.limbs[0] == 0):
        q.neg = 1
    _bi_trim(q)
    cur.neg = a.neg
    _bi_trim(cur)
    _bi_copy_into(rem_out, cur)
    return q

fn bigint_div(&a: BigInt, &b: BigInt) -> BigInt:
    r := bigint_zero()
    return bigint_divmod(a, b, r)

fn bigint_mod(&a: BigInt, &b: BigInt) -> BigInt:
    let mut r := bigint_zero()
    bigint_divmod(a, b, r)
    if r.neg == 1:
        r = bigint_add(r, b)
    return r

fn bigint_gcd(&a: BigInt, &b: BigInt) -> BigInt:
    let mut x := bigint_clone(a)
    x.neg = 0
    let mut y := bigint_clone(b)
    y.neg = 0
    while not (len(y.limbs) == 1 and y.limbs[0] == 0):
        r := bigint_mod(x, y)
        x = y
        y = r
    return x

fn bigint_powmod(&base_v: BigInt, &exp_v: BigInt, &mod_v: BigInt) -> BigInt:
    let mut res := bigint_from_int(1)
    let mut b := bigint_mod(base_v, mod_v)
    let mut e := bigint_clone(exp_v)
    two := bigint_from_int(2)
    while not (len(e.limbs) == 1 and e.limbs[0] == 0):
        if (e.limbs[0] & 1) == 1:
            prod := bigint_mul(res, b)
            res = bigint_mod(prod, mod_v)
        b2 := bigint_mul(b, b)
        b = bigint_mod(b2, mod_v)
        e = bigint_div(e, two)
    return res

// ----------------------------------------------------------------------------
// 2. BigRational & BigDecimal
// ----------------------------------------------------------------------------

model BigRational:
    num: BigInt
    den: BigInt

fn bigrat_new(&n: BigInt, &d: BigInt) -> BigRational:
    let mut nn := bigint_clone(n)
    let mut dd := bigint_clone(d)
    if dd.neg == 1:
        nn = bigint_neg(nn)
        dd = bigint_neg(dd)
    g := bigint_gcd(nn, dd)
    if not (len(g.limbs) == 1 and g.limbs[0] == 1):
        nn = bigint_div(nn, g)
        dd = bigint_div(dd, g)
    return BigRational(num=nn, den=dd)

fn bigrat_add(&a: BigRational, &b: BigRational) -> BigRational:
    t1 := bigint_mul(a.num, b.den)
    t2 := bigint_mul(b.num, a.den)
    return bigrat_new(bigint_add(t1, t2), bigint_mul(a.den, b.den))

fn bigrat_sub(&a: BigRational, &b: BigRational) -> BigRational:
    t1 := bigint_mul(a.num, b.den)
    t2 := bigint_mul(b.num, a.den)
    return bigrat_new(bigint_sub(t1, t2), bigint_mul(a.den, b.den))

fn bigrat_mul(&a: BigRational, &b: BigRational) -> BigRational:
    return bigrat_new(bigint_mul(a.num, b.num), bigint_mul(a.den, b.den))

fn bigrat_div(&a: BigRational, &b: BigRational) -> BigRational:
    return bigrat_new(bigint_mul(a.num, b.den), bigint_mul(a.den, b.num))

fn bigrat_to_str(&r: BigRational) -> string:
    return bigint_to_str(r.num) + "/" + bigint_to_str(r.den)

model BigDecimal:
    mant: BigInt
    scale: int

fn bigdec_from_str(s: string) -> BigDecimal:
    n := string_length(s)
    let mut dot_pos: int = -1
    let mut clean: string = ""
    let mut i: int = 0
    while i < n:
        b := byte_at(s, i)
        if b == 46:
            dot_pos = i
        else:
            clean = clean + str_from_parts(ptr_add(str_cstr(s), i), 1)
        i = i + 1
    let mut sc: int = 0
    if dot_pos >= 0:
        sc = (n - 1) - dot_pos
    return BigDecimal(mant=bigint_from_str(clean), scale=sc)

fn _bi_pow10(k: int) -> BigInt:
    let mut out := bigint_from_int(1)
    ten := bigint_from_int(10)
    let mut i: int = 0
    while i < k:
        out = bigint_mul(out, ten)
        i = i + 1
    return out

fn bigdec_add(&a: BigDecimal, &b: BigDecimal) -> BigDecimal:
    if a.scale == b.scale:
        return BigDecimal(mant=bigint_add(a.mant, b.mant), scale=a.scale)
    if a.scale < b.scale:
        am := bigint_mul(a.mant, _bi_pow10(b.scale - a.scale))
        return BigDecimal(mant=bigint_add(am, b.mant), scale=b.scale)
    bm := bigint_mul(b.mant, _bi_pow10(a.scale - b.scale))
    return BigDecimal(mant=bigint_add(a.mant, bm), scale=a.scale)

fn bigdec_mul(&a: BigDecimal, &b: BigDecimal) -> BigDecimal:
    return BigDecimal(mant=bigint_mul(a.mant, b.mant), scale=a.scale + b.scale)

fn bigdec_to_str(&d: BigDecimal) -> string:
    let mut raw: string = bigint_to_str(d.mant)
    if d.scale <= 0:
        return raw
    let mut prefix: string = ""
    if string_length(raw) > 0 and byte_at(raw, 0) == 45:
        prefix = "-"
        raw = substring(raw, 1, string_length(raw) - 1)
    while string_length(raw) <= d.scale:
        raw = "0" + raw
    split_pt := string_length(raw) - d.scale
    return prefix + substring(raw, 0, split_pt) + "." + substring(raw, split_pt, d.scale)

// ----------------------------------------------------------------------------
// 3. Complex[f64] (Complex64) & Quaternion
// ----------------------------------------------------------------------------

model Complex:
    re: float
    im: float

fn c_new(re: float, im: float) -> Complex:
    return Complex(re=re, im=im)

fn c_add(&a: Complex, &b: Complex) -> Complex:
    return Complex(re=a.re + b.re, im=a.im + b.im)

fn c_sub(&a: Complex, &b: Complex) -> Complex:
    return Complex(re=a.re - b.re, im=a.im - b.im)

fn c_mul(&a: Complex, &b: Complex) -> Complex:
    return Complex(re=a.re * b.re - a.im * b.im, im=a.re * b.im + a.im * b.re)

fn c_div(&a: Complex, &b: Complex) -> Complex:
    den := b.re * b.re + b.im * b.im
    return Complex(re=(a.re * b.re + a.im * b.im) / den, im=(a.im * b.re - a.re * b.im) / den)

fn c_abs(&a: Complex) -> float:
    return fmath_sqrt(a.re * a.re + a.im * a.im)

fn c_conj(&a: Complex) -> Complex:
    return Complex(re=a.re, im=0.0 - a.im)

fn c_exp(&a: Complex) -> Complex:
    ea := fmath_exp(a.re)
    return Complex(re=ea * fmath_cos(a.im), im=ea * fmath_sin(a.im))

model Quaternion:
    w: float
    x: float
    y: float
    z: float

fn quat_new(w: float, x: float, y: float, z: float) -> Quaternion:
    return Quaternion(w=w, x=x, y=y, z=z)

fn quat_mul(&a: Quaternion, &b: Quaternion) -> Quaternion:
    return Quaternion(
        w=a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z,
        x=a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
        y=a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
        z=a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w
    )

fn quat_norm(&q: Quaternion) -> float:
    return fmath_sqrt(q.w * q.w + q.x * q.x + q.y * q.y + q.z * q.z)

fn quat_normalize(&q: Quaternion) -> Quaternion:
    n := quat_norm(q)
    if n <= 0.0:
        return Quaternion(w=1.0, x=0.0, y=0.0, z=0.0)
    return Quaternion(w=q.w / n, x=q.x / n, y=q.y / n, z=q.z / n)

fn quat_conj(&q: Quaternion) -> Quaternion:
    return Quaternion(w=q.w, x=0.0 - q.x, y=0.0 - q.y, z=0.0 - q.z)

fn quat_rotate_vec3(&q: Quaternion, vx: float, vy: float, vz: float) -> Quaternion:
    qn := quat_normalize(q)
    qc := quat_conj(qn)
    pv := Quaternion(w=0.0, x=vx, y=vy, z=vz)
    t := quat_mul(qn, pv)
    return quat_mul(t, qc)

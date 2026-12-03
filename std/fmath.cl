// Cluster Standard Library: Pure-Cluster IEEE-754 Math Engine (std/fmath.cl)
// Zero libm.so.6 / libc calls — implemented purely in Cluster float64 arithmetic.

FMATH_PI: float := 3.14159265358979323846
FMATH_TAU: float := 6.28318530717958647692
FMATH_HALF_PI: float := 1.57079632679489661923
FMATH_E: float := 2.71828182845904523536
FMATH_LN2: float := 0.69314718055994530942
FMATH_LN10: float := 2.30258509299404568402
FMATH_LOG2E: float := 1.44269504088896340736
FMATH_LOG10E: float := 0.43429448190325182765

_fmath_slot_addr: int := 0

fn _fmath_slot() -> ptr:
    if _fmath_slot_addr == 0:
        _fmath_slot_addr = ptr_to_int(mem_alloc(8))
    return int_to_ptr(_fmath_slot_addr)

fn fmath_bits(x: float) -> int:
    p := _fmath_slot()
    unsafe:
        ptr_write_f64(p, x)
        return ptr_read(p)

fn fmath_from_bits(b: int) -> float:
    p := _fmath_slot()
    unsafe:
        ptr_write(p, b)
        return ptr_read_f64(p)

fn fmath_fabs(x: float) -> float:
    return fmath_from_bits(fmath_bits(x) & 9223372036854775807)

fn fmath_isnan(x: float) -> int:
    b := fmath_bits(x) & 9223372036854775807
    if b > 9218868437227405312:
        return 1
    return 0

fn fmath_isinf(x: float) -> int:
    b := fmath_bits(x) & 9223372036854775807
    if b == 9218868437227405312:
        return 1
    return 0

fn fmath_floor(x: float) -> float:
    if fmath_fabs(x) >= 4503599627370496.0:
        return x
    t := to_int(x)
    tf := to_float(t)
    if tf > x:
        return tf - 1.0
    return tf

fn fmath_ceil(x: float) -> float:
    if fmath_fabs(x) >= 4503599627370496.0:
        return x
    t := to_int(x)
    tf := to_float(t)
    if tf < x:
        return tf + 1.0
    return tf

fn fmath_round(x: float) -> float:
    if x >= 0.0:
        return fmath_floor(x + 0.5)
    return fmath_ceil(x - 0.5)

fn fmath_fmod(x: float, y: float) -> float:
    if y == 0.0:
        return 0.0
    q := to_int(x / y)
    return x - to_float(q) * y

fn fmath_sqrt(x: float) -> float:
    if x < 0.0:
        return 0.0 / 0.0
    if x == 0.0:
        return 0.0
    if fmath_isinf(x) == 1 or fmath_isnan(x) == 1:
        return x
    xb := fmath_bits(x)
    y := fmath_from_bits((xb >> 1) + 2303591009911537664)
    i := 0
    while i < 8:
        y = 0.5 * (y + (x / y))
        i = i + 1
    return y

fn fmath_exp(x: float) -> float:
    log2e := 1.44269504088896340736
    ln2 := 0.69314718055994530942
    if x > 709.782712893384:
        return 1.0e308 * 10.0
    if x < -745.1332191019412:
        return 0.0
    kd := fmath_round(x * log2e)
    k := to_int(kd)
    r := x - kd * ln2
    // Degree-14 Taylor series for exp(r), |r| <= ln(2)/2
    sum := 1.0
    term := 1.0
    i := 1
    while i <= 14:
        term = (term * r) / to_float(i)
        sum = sum + term
        i = i + 1
    if k >= -1022 and k <= 1023:
        scale := fmath_from_bits((k + 1023) << 52)
        return sum * scale
    // Subnormal or very small k (-1074..-1023)
    s1 := fmath_from_bits((-1022 + 1023) << 52)
    rem := k + 1022
    v := sum * s1
    while rem < 0:
        v = v * 0.5
        rem = rem + 1
    return v

fn fmath_log(x: float) -> float:
    if x < 0.0:
        return 0.0 / 0.0
    if x == 0.0:
        return -1.0e308 * 10.0
    if fmath_isinf(x) == 1 or fmath_isnan(x) == 1:
        return x
    xb := fmath_bits(x)
    ep := (xb >> 52) & 2047
    e := ep - 1023
    mant := xb & 4503599627370495
    if ep == 0:
        // Subnormal: normalize by multiplying by 2^54
        x = x * 18014398509481984.0
        xb = fmath_bits(x)
        ep = (xb >> 52) & 2047
        e = ep - 1023 - 54
        mant = xb & 4503599627370495
    m := fmath_from_bits(mant | 4607182418800017408)
    if m > 1.4142135623730951:
        m = m * 0.5
        e = e + 1
    u := (m - 1.0) / (m + 1.0)
    u2 := u * u
    sum := 0.0
    pw := u
    k := 0
    while k < 11:
        sum = sum + pw / to_float(2 * k + 1)
        pw = pw * u2
        k = k + 1
    return 2.0 * sum + to_float(e) * 0.69314718055994530942

fn fmath_log2(x: float) -> float:
    return fmath_log(x) * 1.44269504088896340736

fn fmath_log10(x: float) -> float:
    return fmath_log(x) * 0.43429448190325182765

fn fmath_pow(a: float, b: float) -> float:
    if b == 0.0:
        return 1.0
    if a == 1.0:
        return 1.0
    if a == 0.0:
        if b < 0.0:
            return 1.0e308 * 10.0
        return 0.0
    if a < 0.0:
        bi := to_int(b)
        if to_float(bi) != b:
            return 0.0 / 0.0
        v := fmath_exp(b * fmath_log(-a))
        if (bi & 1) == 1:
            return -v
        return v
    return fmath_exp(b * fmath_log(a))

fn _fmath_reduce_trig(x: float) -> float:
    tau := 6.28318530717958647692
    k := fmath_round(x / tau)
    return x - k * tau

fn fmath_sin(x: float) -> float:
    r := _fmath_reduce_trig(x)
    r2 := -(r * r)
    term := r
    sum := r
    k := 1
    while k <= 10:
        den := to_float((2 * k) * (2 * k + 1))
        term = (term * r2) / den
        sum = sum + term
        k = k + 1
    return sum

fn fmath_cos(x: float) -> float:
    r := _fmath_reduce_trig(x)
    r2 := -(r * r)
    term := 1.0
    sum := 1.0
    k := 1
    while k <= 10:
        den := to_float((2 * k - 1) * (2 * k))
        term = (term * r2) / den
        sum = sum + term
        k = k + 1
    return sum

fn fmath_tan(x: float) -> float:
    return fmath_sin(x) / fmath_cos(x)

fn fmath_atan(x: float) -> float:
    if fmath_isnan(x) == 1:
        return x
    neg := 0
    ax := x
    if ax < 0.0:
        neg = 1
        ax = -ax
    if ax == 0.0:
        return 0.0
    gt1 := 0
    if ax > 1.0:
        gt1 = 1
        ax = 1.0 / ax
    // Transform for better convergence on [0, 1] -> tan(pi/8) ~ 0.4142
    hi := 0
    if ax > 0.2679491924311227:
        hi = 1
        ax = (ax * 1.7320508075688772 - 1.0) / (1.7320508075688772 + ax)
    x2 := -(ax * ax)
    sum := ax
    pw := ax
    k := 1
    while k <= 14:
        pw = pw * x2
        sum = sum + pw / to_float(2 * k + 1)
        k = k + 1
    if hi == 1:
        sum = sum + 0.5235987755982989
    if gt1 == 1:
        sum = 1.57079632679489661923 - sum
    if neg == 1:
        return -sum
    return sum

fn fmath_atan2(y: float, x: float) -> float:
    pi := 3.14159265358979323846
    hpi := 1.57079632679489661923
    if x > 0.0:
        return fmath_atan(y / x)
    if x < 0.0:
        a := fmath_atan(y / x)
        if y >= 0.0:
            return a + pi
        return a - pi
    if y > 0.0:
        return hpi
    if y < 0.0:
        return -hpi
    return 0.0

fn fmath_asin(x: float) -> float:
    hpi := 1.57079632679489661923
    if x < -1.0 or x > 1.0:
        return 0.0 / 0.0
    if x == 1.0:
        return hpi
    if x == -1.0:
        return -hpi
    return fmath_atan2(x, fmath_sqrt(1.0 - x * x))

fn fmath_acos(x: float) -> float:
    return 1.57079632679489661923 - fmath_asin(x)

fn fmath_sinh(x: float) -> float:
    ep := fmath_exp(x)
    em := fmath_exp(-x)
    return 0.5 * (ep - em)

fn fmath_cosh(x: float) -> float:
    ep := fmath_exp(x)
    em := fmath_exp(-x)
    return 0.5 * (ep + em)

fn fmath_tanh(x: float) -> float:
    if x > 20.0: return 1.0
    if x < -20.0: return -1.0
    e2 := fmath_exp(2.0 * x)
    return (e2 - 1.0) / (e2 + 1.0)

fn fmath_erf(x: float) -> float:
    // Abramowitz & Stegun 7.1.26 (max error <= 1.5e-7)
    sgn := 1.0
    ax := x
    if ax < 0.0:
        sgn = -1.0
        ax = -ax
    t := 1.0 / (1.0 + 0.3275911 * ax)
    y := 1.0 - (((((1.061405429 * t - 1.453152027) * t) + 1.421413741) * t - 0.284496736) * t + 0.254829592) * t * fmath_exp(-(ax * ax))
    return sgn * y

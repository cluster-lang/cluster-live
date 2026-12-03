// Cluster Standard Library: PRNG, Probability Distributions & Statistics (std/stats.cl)
// Pure Cluster (zero libc): PCG64, ChaCha20 DRBG, Normal/Gamma/Poisson/Chi2 PDF/CDF/Sampling,
// Descriptive Statistics, t-test, Chi2 Goodness-of-Fit, OLS Regression & Monte Carlo.

import "std/fmath.cl"

// ----------------------------------------------------------------------------
// 1. PCG64 & ChaCha20-DRBG Generators
// ----------------------------------------------------------------------------

model Pcg64:
    state: int
    inc: int

fn pcg64_seed(seed: int, seq: int = 1) -> Pcg64:
    p := Pcg64(state=0, inc=(seq << 1) | 1)
    p.state = p.state * 6364136223846793005 + p.inc
    p.state = p.state + seed
    p.state = p.state * 6364136223846793005 + p.inc
    return p

fn pcg64_next_u32(&p: Pcg64) -> int:
    old := p.state
    p.state = old * 6364136223846793005 + p.inc
    xsh := ((old >> 18) ^ old) >> 27
    rot := (old >> 59) & 31
    x32 := xsh & 4294967295
    neg_rot := (0 - rot) & 31
    return ((x32 >> rot) | (x32 << neg_rot)) & 4294967295

fn pcg64_next_float(&p: Pcg64) -> float:
    u := pcg64_next_u32(p)
    return (to_float(u) + 0.5) / 4294967296.0

fn pcg64_next_range(&p: Pcg64, lo: int, hi: int) -> int:
    span := hi - lo
    if span <= 0:
        return lo
    return lo + (pcg64_next_u32(p) % span)

model ChaChaDrbg:
    st: vector[int]
    buf: vector[int]
    pos: int := 16

fn _cc_rotl32(v: int, c: int) -> int:
    x := v & 4294967295
    return ((x << c) | (x >> (32 - c))) & 4294967295

fn _st_cc_qr(&s: vector[int], a: int, b: int, c: int, d: int):
    s[a] = (s[a] + s[b]) & 4294967295
    s[d] = _cc_rotl32(s[d] ^ s[a], 16)
    s[c] = (s[c] + s[d]) & 4294967295
    s[b] = _cc_rotl32(s[b] ^ s[c], 12)
    s[a] = (s[a] + s[b]) & 4294967295
    s[d] = _cc_rotl32(s[d] ^ s[a], 8)
    s[c] = (s[c] + s[d]) & 4294967295
    s[b] = _cc_rotl32(s[b] ^ s[c], 7)

fn chacha_drbg_new(seed0: int, seed1: int = 0) -> ChaChaDrbg:
    let st: vector[int] = [
        1634760805, 857760878, 2036477234, 1797285236,
        seed0 & 4294967295, (seed0 >> 32) & 4294967295, seed1 & 4294967295, (seed1 >> 32) & 4294967295,
        2654435769, 2246822519, 3266489917, 668265263,
        0, 0, 0, 0
    ]
    let buf: vector[int] = []
    let mut i: int = 0
    while i < 16:
        buf.push(0)
        i = i + 1
    return ChaChaDrbg(st=st, buf=buf, pos=16)

fn chacha_drbg_next_u32(&dr: ChaChaDrbg) -> int:
    if dr.pos >= 16:
        let x: vector[int] = []
        let mut i: int = 0
        while i < 16:
            x.push(dr.st[i])
            i = i + 1
        let mut r: int = 0
        while r < 10:
            _st_cc_qr(x, 0, 4, 8, 12)
            _st_cc_qr(x, 1, 5, 9, 13)
            _st_cc_qr(x, 2, 6, 10, 14)
            _st_cc_qr(x, 3, 7, 11, 15)
            _st_cc_qr(x, 0, 5, 10, 15)
            _st_cc_qr(x, 1, 6, 11, 12)
            _st_cc_qr(x, 2, 7, 8, 13)
            _st_cc_qr(x, 3, 4, 9, 14)
            r = r + 1
        i = 0
        while i < 16:
            dr.buf[i] = (x[i] + dr.st[i]) & 4294967295
            i = i + 1
        dr.st[12] = (dr.st[12] + 1) & 4294967295
        if dr.st[12] == 0:
            dr.st[13] = (dr.st[13] + 1) & 4294967295
        dr.pos = 0
    v := dr.buf[dr.pos]
    dr.pos = dr.pos + 1
    return v

// ----------------------------------------------------------------------------
// 2. Descriptive Statistics
// ----------------------------------------------------------------------------

fn stat_mean(&xs: vector[float]) -> float:
    n := len(xs)
    if n == 0: return 0.0
    let mut s: float = 0.0
    let mut i: int = 0
    while i < n:
        s = s + xs[i]
        i = i + 1
    return s / to_float(n)

fn stat_var(&xs: vector[float], ddof: int = 1) -> float:
    n := len(xs)
    if n <= ddof: return 0.0
    mu := stat_mean(xs)
    let mut ss: float = 0.0
    let mut i: int = 0
    while i < n:
        d := xs[i] - mu
        ss = ss + d * d
        i = i + 1
    return ss / to_float(n - ddof)

fn stat_std(&xs: vector[float], ddof: int = 1) -> float:
    return fmath_sqrt(stat_var(xs, ddof))

fn stat_median(&xs: vector[float]) -> float:
    n := len(xs)
    if n == 0: return 0.0
    let c: vector[float] = []
    let mut i: int = 0
    while i < n:
        c.push(xs[i])
        i = i + 1
    i = 1
    while i < n:
        kv := c[i]
        let mut j: int = i - 1
        while j >= 0 and c[j] > kv:
            c[j + 1] = c[j]
            j = j - 1
        c[j + 1] = kv
        i = i + 1
    if (n & 1) == 1:
        return c[n / 2]
    return 0.5 * (c[n / 2 - 1] + c[n / 2])

fn stat_corr(&xs: vector[float], &ys: vector[float]) -> float:
    n := len(xs)
    if n < 2 or len(ys) != n: return 0.0
    mx := stat_mean(xs)
    my := stat_mean(ys)
    let mut num: float = 0.0
    let mut dx2: float = 0.0
    let mut dy2: float = 0.0
    let mut i: int = 0
    while i < n:
        dx := xs[i] - mx
        dy := ys[i] - my
        num = num + dx * dy
        dx2 = dx2 + dx * dx
        dy2 = dy2 + dy * dy
        i = i + 1
    den := fmath_sqrt(dx2 * dy2)
    if den <= 0.0: return 0.0
    return num / den

// ----------------------------------------------------------------------------
// 3. Probability Distributions (Normal, Poisson, Gamma, Chi-Squared)
// ----------------------------------------------------------------------------

fn norm_pdf(x: float, mu: float = 0.0, sigma: float = 1.0) -> float:
    pi := 3.14159265358979323846
    z := (x - mu) / sigma
    return fmath_exp(-0.5 * z * z) / (sigma * fmath_sqrt(2.0 * pi))

fn norm_cdf(x: float, mu: float = 0.0, sigma: float = 1.0) -> float:
    z := (x - mu) / (sigma * fmath_sqrt(2.0))
    return 0.5 * (1.0 + fmath_erf(z))

fn norm_sample(&rng: Pcg64, mu: float = 0.0, sigma: float = 1.0) -> float:
    pi := 3.14159265358979323846
    u1 := pcg64_next_float(rng)
    u2 := pcg64_next_float(rng)
    r := fmath_sqrt(-2.0 * fmath_log(u1))
    z := r * fmath_cos(2.0 * pi * u2)
    return mu + sigma * z

fn stat_lgamma(z: float) -> float:
    // Lanczos approximation for ln(Gamma(z)) (accurate to ~1e-12 for z > 0)
    pi := 3.14159265358979323846
    let mut x: float = z
    if x < 0.5:
        return fmath_log(pi / fmath_sin(pi * x)) - stat_lgamma(1.0 - x)
    x = x - 1.0
    let mut a: float = 0.99999999999980993
    a = a + 676.5203681218851 / (x + 1.0)
    a = a - 1259.1392167224028 / (x + 2.0)
    a = a + 771.32342877765313 / (x + 3.0)
    a = a - 176.61502916214059 / (x + 4.0)
    a = a + 12.507343278686905 / (x + 5.0)
    a = a - 0.13857109526572012 / (x + 6.0)
    a = a + 0.0000099843695780195716 / (x + 7.0)
    a = a + 0.00000015056327351493116 / (x + 8.0)
    t := x + 7.5
    return 0.5 * fmath_log(2.0 * pi) + (x + 0.5) * fmath_log(t) - t + fmath_log(a)

fn poisson_pmf(k: int, lam: float) -> float:
    if k < 0 or lam <= 0.0: return 0.0
    log_p := to_float(k) * fmath_log(lam) - lam - stat_lgamma(to_float(k) + 1.0)
    return fmath_exp(log_p)

fn poisson_sample(&rng: Pcg64, lam: float) -> int:
    l := fmath_exp(0.0 - lam)
    let mut k: int = 0
    let mut p: float = 1.0
    while 1 == 1:
        k = k + 1
        p = p * pcg64_next_float(rng)
        if p <= l:
            break
    return k - 1

fn gamma_pdf(x: float, alpha: float, beta: float = 1.0) -> float:
    if x <= 0.0 or alpha <= 0.0 or beta <= 0.0: return 0.0
    log_p := alpha * fmath_log(beta) + (alpha - 1.0) * fmath_log(x) - beta * x - stat_lgamma(alpha)
    return fmath_exp(log_p)

fn gamma_sample(&rng: Pcg64, alpha: float, beta: float = 1.0) -> float:
    // Marsaglia-Tsang method for alpha >= 1 (with boost for alpha < 1)
    if alpha < 1.0:
        u := pcg64_next_float(rng)
        return gamma_sample(rng, alpha + 1.0, beta) * fmath_pow(u, 1.0 / alpha)
    d := alpha - (1.0 / 3.0)
    c := 1.0 / fmath_sqrt(9.0 * d)
    while 1 == 1:
        let mut x: float = 0.0
        let mut v: float = -1.0
        while v <= 0.0:
            x = norm_sample(rng, 0.0, 1.0)
            v = 1.0 + c * x
        v = v * v * v
        u := pcg64_next_float(rng)
        if u < 1.0 - 0.0331 * (x * x) * (x * x):
            return (d * v) / beta
        if fmath_log(u) < 0.5 * x * x + d * (1.0 - v + fmath_log(v)):
            return (d * v) / beta
    return 0.0

fn chi2_pdf(x: float, k_df: float) -> float:
    return gamma_pdf(x, k_df * 0.5, 0.5)

fn chi2_sample(&rng: Pcg64, k_df: float) -> float:
    return gamma_sample(rng, k_df * 0.5, 0.5)

// ----------------------------------------------------------------------------
// 4. Hypothesis Tests, OLS Regression & Monte Carlo Integration
// ----------------------------------------------------------------------------

fn ttest_one_sample(&xs: vector[float], pop_mean: float) -> float:
    n := len(xs)
    if n < 2: return 0.0
    mu := stat_mean(xs)
    sd := stat_std(xs, 1)
    if sd <= 0.0: return 0.0
    return (mu - pop_mean) / (sd / fmath_sqrt(to_float(n)))

fn chi2_goodness_of_fit(&obs: vector[float], &exp: vector[float]) -> float:
    n := len(obs)
    let mut stat: float = 0.0
    let mut i: int = 0
    while i < n and i < len(exp):
        if exp[i] > 0.0:
            d := obs[i] - exp[i]
            stat = stat + (d * d) / exp[i]
        i = i + 1
    return stat

model OlsFit:
    slope: float
    intercept: float
    r2: float

fn ols_linear_fit(&xs: vector[float], &ys: vector[float]) -> OlsFit:
    n := len(xs)
    if n < 2:
        return OlsFit(slope=0.0, intercept=0.0, r2=0.0)
    mx := stat_mean(xs)
    my := stat_mean(ys)
    let mut sxy: float = 0.0
    let mut sxx: float = 0.0
    let mut i: int = 0
    while i < n:
        dx := xs[i] - mx
        dy := ys[i] - my
        sxy = sxy + dx * dy
        sxx = sxx + dx * dx
        i = i + 1
    let mut slope: float = 0.0
    if sxx > 0.0: slope = sxy / sxx
    intercept := my - slope * mx
    r := stat_corr(xs, ys)
    return OlsFit(slope=slope, intercept=intercept, r2=r * r)

fn monte_carlo_pi(&rng: Pcg64, samples: int) -> float:
    let mut inside: int = 0
    let mut i: int = 0
    while i < samples:
        x := pcg64_next_float(rng)
        y := pcg64_next_float(rng)
        if x * x + y * y <= 1.0:
            inside = inside + 1
        i = i + 1
    return 4.0 * to_float(inside) / to_float(samples)

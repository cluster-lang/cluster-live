// Cluster Standard Library: FFT, DCT, Wavelets & Digital Filters (std/fft.cl)
// Pure Cluster (zero libc): Cooley-Tukey Radix-2 FFT/IFFT, DCT-II/IDCT,
// Haar Wavelet DWT/IDWT, Hann Window, FIR/IIR Biquad Filters & Convolution.

import "std/fmath.cl"

fn fft_transform(&re: vector[float], &im: vector[float], invert: int):
    n := len(re)
    if n <= 1:
        return
    // Bit-reversal permutation
    let mut i: int = 1
    let mut j: int = 0
    while i < n:
        let mut bit: int = n >> 1
        while (j & bit) != 0:
            j = j ^ bit
            bit = bit >> 1
        j = j ^ bit
        if i < j:
            tr := re[i]
            ti := im[i]
            re[i] = re[j]
            im[i] = im[j]
            re[j] = tr
            im[j] = ti
        i = i + 1

    pi := 3.14159265358979323846
    let mut length: int = 2
    while length <= n:
        let mut ang: float = (2.0 * pi) / to_float(length)
        if invert == 0:
            ang = 0.0 - ang
        wlen_re := fmath_cos(ang)
        wlen_im := fmath_sin(ang)
        i = 0
        while i < n:
            let mut w_re: float = 1.0
            let mut w_im: float = 0.0
            let mut k: int = 0
            half := length / 2
            while k < half:
                u_re := re[i + k]
                u_im := im[i + k]
                v_re := re[i + k + half] * w_re - im[i + k + half] * w_im
                v_im := re[i + k + half] * w_im + im[i + k + half] * w_re
                re[i + k] = u_re + v_re
                im[i + k] = u_im + v_im
                re[i + k + half] = u_re - v_re
                im[i + k + half] = u_im - v_im
                nw_re := w_re * wlen_re - w_im * wlen_im
                nw_im := w_re * wlen_im + w_im * wlen_re
                w_re = nw_re
                w_im = nw_im
                k = k + 1
            i = i + length
        length = length * 2

    if invert == 1:
        inv_n := 1.0 / to_float(n)
        i = 0
        while i < n:
            re[i] = re[i] * inv_n
            im[i] = im[i] * inv_n
            i = i + 1

fn fft_forward(&re: vector[float], &im: vector[float]):
    fft_transform(re, im, 0)

fn fft_inverse(&re: vector[float], &im: vector[float]):
    fft_transform(re, im, 1)

// Orthonormal DCT-II & IDCT-II
fn dct2_forward(&x: vector[float]) -> vector[float]:
    n := len(x)
    let y: vector[float] = []
    if n == 0:
        return y
    pi := 3.14159265358979323846
    nf := to_float(n)
    let mut k: int = 0
    while k < n:
        let mut s: float = 0.0
        let mut i: int = 0
        while i < n:
            ang := pi * (to_float(i) + 0.5) * to_float(k) / nf
            s = s + x[i] * fmath_cos(ang)
            i = i + 1
        let mut scale: float = fmath_sqrt(2.0 / nf)
        if k == 0:
            scale = fmath_sqrt(1.0 / nf)
        y.push(s * scale)
        k = k + 1
    return y

fn dct2_inverse(&y: vector[float]) -> vector[float]:
    n := len(y)
    let x: vector[float] = []
    if n == 0:
        return x
    pi := 3.14159265358979323846
    nf := to_float(n)
    c0 := fmath_sqrt(1.0 / nf)
    ck := fmath_sqrt(2.0 / nf)
    let mut i: int = 0
    while i < n:
        let mut s: float = y[0] * c0
        let mut k: int = 1
        while k < n:
            ang := pi * (to_float(i) + 0.5) * to_float(k) / nf
            s = s + y[k] * ck * fmath_cos(ang)
            k = k + 1
        x.push(s)
        i = i + 1
    return x

// Haar Discrete Wavelet Transform (Orthonormal 1/sqrt(2))
fn haar_dwt(&data: vector[float]):
    inv_sq2 := 1.0 / fmath_sqrt(2.0)
    let mut length: int = len(data)
    let tmp: vector[float] = []
    let mut i: int = 0
    while i < length:
        tmp.push(0.0)
        i = i + 1
    while length >= 2:
        half := length / 2
        i = 0
        while i < half:
            a := data[2 * i]
            b := data[2 * i + 1]
            tmp[i] = (a + b) * inv_sq2
            tmp[half + i] = (a - b) * inv_sq2
            i = i + 1
        i = 0
        while i < length:
            data[i] = tmp[i]
            i = i + 1
        length = half

fn haar_idwt(&data: vector[float]):
    inv_sq2 := 1.0 / fmath_sqrt(2.0)
    n := len(data)
    let tmp: vector[float] = []
    let mut i: int = 0
    while i < n:
        tmp.push(0.0)
        i = i + 1
    let mut length: int = 2
    while length <= n:
        half := length / 2
        i = 0
        while i < half:
            a := data[i]
            d := data[half + i]
            tmp[2 * i] = (a + d) * inv_sq2
            tmp[2 * i + 1] = (a - d) * inv_sq2
            i = i + 1
        i = 0
        while i < length:
            data[i] = tmp[i]
            i = i + 1
        length = length * 2

fn dsp_hann_window(n: int) -> vector[float]:
    let w: vector[float] = []
    if n <= 1:
        w.push(1.0)
        return w
    pi := 3.14159265358979323846
    denom := to_float(n - 1)
    let mut i: int = 0
    while i < n:
        w.push(0.5 * (1.0 - fmath_cos(2.0 * pi * to_float(i) / denom)))
        i = i + 1
    return w

fn dsp_fir_filter(&x: vector[float], &coeffs: vector[float]) -> vector[float]:
    nx := len(x)
    nc := len(coeffs)
    let y: vector[float] = []
    let mut i: int = 0
    while i < nx:
        let mut s: float = 0.0
        let mut k: int = 0
        while k < nc:
            if i - k >= 0:
                s = s + coeffs[k] * x[i - k]
            k = k + 1
        y.push(s)
        i = i + 1
    return y

fn dsp_iir_biquad(&x: vector[float], b0: float, b1: float, b2: float, a1: float, a2: float) -> vector[float]:
    nx := len(x)
    let y: vector[float] = []
    let mut x1: float = 0.0
    let mut x2: float = 0.0
    let mut y1: float = 0.0
    let mut y2: float = 0.0
    let mut i: int = 0
    while i < nx:
        x0 := x[i]
        y0 := b0 * x0 + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        y.push(y0)
        x2 = x1
        x1 = x0
        y2 = y1
        y1 = y0
        i = i + 1
    return y

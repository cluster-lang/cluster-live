// Cluster Standard Library: High-Performance Multi-Dimensional Tensors (std::tensor)
// SIMD Cache-Optimized Linear Algebra, GEMM, & AI Attention Primitives

fn zeros(rows: int, cols: int) -> tensor:
    return tensor_zeros(rows, cols)

fn ones(rows: int, cols: int) -> tensor:
    return tensor_ones(rows, cols)

fn fill(rows: int, cols: int, val: float) -> tensor:
    return tensor_fill(rows, cols, val)

fn eye(n: int) -> tensor:
    t := tensor_zeros(n, n)
    let mut i: int = 0
    while i < n:
        t.set(i, i, 1.0)
        i = i + 1
    return t

fn from_vector(rows: int, cols: int, &v: vector[float]) -> tensor:
    t := tensor_zeros(rows, cols)
    let mut r: int = 0
    let mut idx: int = 0
    while r < rows:
        let mut c: int = 0
        while c < cols:
            if idx < list_size(v):
                t.set(r, c, v[idx])
                idx = idx + 1
            c = c + 1
        r = r + 1
    return t

fn to_vector(t: tensor) -> vector[float]:
    v: vector[float] = []
    let mut r: int = 0
    rows := t.rows()
    cols := t.cols()
    while r < rows:
        let mut c: int = 0
        while c < cols:
            list_push(v, t.get(r, c))
            c = c + 1
        r = r + 1
    return v

fn matmul(a: tensor, b: tensor) -> tensor:
    return a @ b

fn transpose(t: tensor) -> tensor:
    return t.transpose()

fn sum(t: tensor) -> float:
    return t.sum()

fn dot(a: tensor, b: tensor) -> float:
    return a.dot(b)

fn relu(t: tensor) -> tensor:
    return tensor_relu(t)

fn gelu(t: tensor) -> tensor:
    return tensor_gelu(t)

fn softmax(t: tensor) -> tensor:
    return tensor_softmax(t)

// Modern Transformer & LLM AI Primitives

fn silu(t: tensor) -> tensor:
    rows := t.rows()
    cols := t.cols()
    out := tensor_zeros(rows, cols)
    let mut r: int = 0
    let mut c: int = 0
    while r < rows:
        c = 0
        while c < cols:
            val := t.get(r, c)
            out.set(r, c, val / (1.0 + exp(-val)))
            c = c + 1
        r = r + 1
    return out

fn swiglu(gate: tensor, up: tensor) -> tensor:
    rows := gate.rows()
    cols := gate.cols()
    out := tensor_zeros(rows, cols)
    let mut r: int = 0
    let mut c: int = 0
    while r < rows:
        c = 0
        while c < cols:
            g := gate.get(r, c)
            silu_g := g / (1.0 + exp(-g))
            out.set(r, c, silu_g * up.get(r, c))
            c = c + 1
        r = r + 1
    return out

fn rmsnorm(x: tensor, weight: tensor, eps: float) -> tensor:
    rows := x.rows()
    cols := x.cols()
    out := tensor_zeros(rows, cols)
    let mut r: int = 0
    let mut c: int = 0
    while r < rows:
        let mut sum_sq: float = 0.0
        c = 0
        while c < cols:
            v := x.get(r, c)
            sum_sq = sum_sq + (v * v)
            c = c + 1
        rms := sqrt((sum_sq / to_float(cols)) + eps)
        inv_rms := 1.0 / rms
        c = 0
        while c < cols:
            w := weight.get(0, c)
            out.set(r, c, x.get(r, c) * inv_rms * w)
            c = c + 1
        r = r + 1
    return out

fn rope(t: tensor, head_dim: int, base_freq: float) -> tensor:
    rows := t.rows()
    cols := t.cols()
    out := t.clone()
    half_dim := head_dim / 2
    let mut pos: int = 0
    while pos < rows:
        let mut i: int = 0
        while i < half_dim:
            if (2 * i + 1) < cols:
                theta := 1.0 / pow(base_freq, to_float(2 * i) / to_float(head_dim))
                angle := to_float(pos) * theta
                cos_a := cos(angle)
                sin_a := sin(angle)
                x0 := t.get(pos, 2 * i)
                x1 := t.get(pos, 2 * i + 1)
                out.set(pos, 2 * i, (x0 * cos_a) - (x1 * sin_a))
                out.set(pos, 2 * i + 1, (x0 * sin_a) + (x1 * cos_a))
            i = i + 1
        pos = pos + 1
    return out

fn flash_attention(q: tensor, k: tensor, v: tensor, scale: float, is_causal: int) -> tensor:
    S := q.rows()
    D := q.cols()
    V_dim := v.cols()
    out := tensor_zeros(S, V_dim)
    
    let mut i: int = 0
    while i < S:
        let mut m_prev: float = -1000000.0
        let mut l_prev: float = 0.0
        
        let mut j: int = 0
        while j < S:
            if is_causal == 1 and j > i:
                j = S
            else:
                let mut score: float = 0.0
                let mut d: int = 0
                while d < D:
                    score = score + (q.get(i, d) * k.get(j, d))
                    d = d + 1
                score = score * scale
                
                let mut m_curr: float = m_prev
                if score > m_curr:
                    m_curr = score
                
                exp_prev := exp(m_prev - m_curr)
                exp_score := exp(score - m_curr)
                l_curr := (l_prev * exp_prev) + exp_score
                
                let mut vd: int = 0
                while vd < V_dim:
                    cur_val := out.get(i, vd)
                    new_val := (cur_val * exp_prev) + (exp_score * v.get(j, vd))
                    out.set(i, vd, new_val)
                    vd = vd + 1
                
                m_prev = m_curr
                l_prev = l_curr
                j = j + 1
        
        if l_prev > 0.000001:
            inv_l := 1.0 / l_prev
            let mut vd: int = 0
            while vd < V_dim:
                out.set(i, vd, out.get(i, vd) * inv_l)
                vd = vd + 1
        i = i + 1
    return out

// Fused Low-Bit Quantized Matrix Multiplication (Zero Memory Decompression)
fn gemm_q8_0(act: tensor, n_cols: int, &q_weights: vector[int], &scales: vector[float]) -> tensor:
    M := act.rows()
    K := act.cols()
    out := tensor_zeros(M, n_cols)
    blocks_per_col := (K + 31) / 32
    
    let mut r: int = 0
    while r < M:
        let mut c: int = 0
        while c < n_cols:
            let mut acc: float = 0.0
            let mut b: int = 0
            while b < blocks_per_col:
                blk_idx := (c * blocks_per_col) + b
                scale := scales[blk_idx]
                let mut bsum: float = 0.0
                let mut e: int = 0
                w_start := blk_idx * 32
                while e < 32:
                    k_idx := (b * 32) + e
                    if k_idx < K:
                        w := to_float(q_weights[w_start + e])
                        bsum = bsum + (act.get(r, k_idx) * w)
                    e = e + 1
                acc = acc + (bsum * scale)
                b = b + 1
            out.set(r, c, acc)
            c = c + 1
        r = r + 1
    return out

fn gemm_q4_0(act: tensor, n_cols: int, &qnibbles: vector[int], &scales: vector[float]) -> tensor:
    M := act.rows()
    K := act.cols()
    out := tensor_zeros(M, n_cols)
    blocks_per_col := (K + 31) / 32
    
    let mut r: int = 0
    while r < M:
        let mut c: int = 0
        while c < n_cols:
            let mut acc: float = 0.0
            let mut b: int = 0
            while b < blocks_per_col:
                blk_idx := (c * blocks_per_col) + b
                scale := scales[blk_idx]
                let mut bsum: float = 0.0
                let mut b_byte: int = 0
                byte_start := blk_idx * 16
                while b_byte < 16:
                    byte_val := qnibbles[byte_start + b_byte]
                    low := (byte_val % 16) - 8
                    high := (byte_val / 16) - 8
                    k0 := (b * 32) + (b_byte * 2)
                    k1 := k0 + 1
                    if k0 < K:
                        bsum = bsum + (act.get(r, k0) * to_float(low))
                    if k1 < K:
                        bsum = bsum + (act.get(r, k1) * to_float(high))
                    b_byte = b_byte + 1
                acc = acc + (bsum * scale)
                b = b + 1
            out.set(r, c, acc)
            c = c + 1
        r = r + 1
    return out

// ----------------------------------------------------------------------------
// Day 9 (H6.1/H6.2): Packed DType Conversions (f16, bf16, f8_e4m3, q8_0, q4_0)
// and Cache-Tiled GEMM Fallback
// ----------------------------------------------------------------------------

fn float_to_f32_bits(x: float) -> int:
    if x == 0.0:
        return 0
    let mut sign: int = 0
    let mut ax: float = x
    if ax < 0.0:
        sign = 1
        ax = -ax
    // Normalize into [1.0, 2.0) via power-of-2 scaling
    let mut e: int = 127
    while ax >= 2.0 and e < 254:
        ax = ax * 0.5
        e = e + 1
    while ax < 1.0 and e > 1:
        ax = ax * 2.0
        e = e - 1
    if ax < 1.0:
        sub := to_int(ax * 8388608.0 + 0.5) & 8388607
        return (sign << 31) | sub
    mant := to_int((ax - 1.0) * 8388608.0 + 0.5) & 8388607
    return (sign << 31) | ((e & 255) << 23) | mant

fn f32_bits_to_float(bits: int) -> float:
    b := bits & 4294967295
    if (b & 2147483647) == 0:
        return 0.0
    sign := (b >> 31) & 1
    exp_b := (b >> 23) & 255
    mant := b & 8388607
    let mut val: float = 0.0
    if exp_b == 0:
        val = to_float(mant) / 8388608.0
        val = val * pow(2.0, -126.0)
    else:
        val = 1.0 + (to_float(mant) / 8388608.0)
        val = val * pow(2.0, to_float(exp_b - 127))
    if sign == 1:
        return -val
    return val

fn f32_to_bf16(x: float) -> int:
    b := float_to_f32_bits(x)
    // Round-to-nearest-even upper 16 bits
    rnd := ((b >> 16) & 1) + 32767
    return ((b + rnd) >> 16) & 65535

fn bf16_to_f32(h: int) -> float:
    return f32_bits_to_float((h & 65535) << 16)

fn f32_to_f16(x: float) -> int:
    b := float_to_f32_bits(x)
    sign := (b >> 16) & 32768
    exp_f := (b >> 23) & 255
    mant := b & 8388607
    if exp_f == 0:
        return sign
    e16 := exp_f - 127 + 15
    if e16 >= 31:
        return sign | 31744
    if e16 <= 0:
        return sign
    return sign | ((e16 & 31) << 10) | ((mant >> 13) & 1023)

fn f16_to_f32(h: int) -> float:
    sign := (h >> 15) & 1
    exp16 := (h >> 10) & 31
    mant16 := h & 1023
    if exp16 == 0 and mant16 == 0:
        return 0.0
    let mut val: float = 0.0
    if exp16 == 0:
        val = (to_float(mant16) / 1024.0) * pow(2.0, -14.0)
    else:
        val = (1.0 + to_float(mant16) / 1024.0) * pow(2.0, to_float(exp16 - 15))
    if sign == 1:
        return -val
    return val

fn f32_to_f8_e4m3(x: float) -> int:
    if x == 0.0:
        return 0
    let mut sign: int = 0
    let mut ax: float = x
    if ax < 0.0:
        sign = 128
        ax = -ax
    if ax > 448.0:
        ax = 448.0
    let mut e: int = 7
    while ax >= 2.0 and e < 15:
        ax = ax * 0.5
        e = e + 1
    while ax < 1.0 and e > 1:
        ax = ax * 2.0
        e = e - 1
    if ax < 1.0:
        sub := to_int(ax * 8.0 + 0.5) & 7
        return sign | sub
    m := to_int((ax - 1.0) * 8.0 + 0.5) & 7
    return sign | ((e & 15) << 3) | m

fn f8_e4m3_to_f32(b: int) -> float:
    v := b & 255
    if (v & 127) == 0:
        return 0.0
    sign := (v >> 7) & 1
    exp4 := (v >> 3) & 15
    mant3 := v & 7
    let mut val: float = 0.0
    if exp4 == 0:
        val = (to_float(mant3) / 8.0) * pow(2.0, -6.0)
    else:
        val = (1.0 + to_float(mant3) / 8.0) * pow(2.0, to_float(exp4 - 7))
    if sign == 1:
        return -val
    return val

fn quantize_q8_0(w: tensor, &q_out: vector[int], &scales_out: vector[float]):
    // Quantizes NxK weight matrix W(K rows x N cols or C cols) column-major blocks of 32
    K := w.rows()
    N := w.cols()
    blocks_per_col := (K + 31) / 32
    let mut c: int = 0
    while c < N:
        let mut b: int = 0
        while b < blocks_per_col:
            let mut max_abs: float = 0.0
            let mut e: int = 0
            while e < 32:
                k := b * 32 + e
                if k < K:
                    v := fabs(w.get(k, c))
                    if v > max_abs: max_abs = v
                e = e + 1
            let mut scale: float = max_abs / 127.0
            if scale < 0.00000001: scale = 1.0
            list_push(scales_out, scale)
            inv_s := 1.0 / scale
            e = 0
            while e < 32:
                k := b * 32 + e
                if k < K:
                    let mut qv: int = to_int(round(w.get(k, c) * inv_s))
                    if qv > 127: qv = 127
                    if qv < -127: qv = -127
                    list_push(q_out, qv)
                else:
                    list_push(q_out, 0)
                e = e + 1
            b = b + 1
        c = c + 1

fn quantize_q4_0(w: tensor, &qnibbles_out: vector[int], &scales_out: vector[float]):
    K := w.rows()
    N := w.cols()
    blocks_per_col := (K + 31) / 32
    let mut c: int = 0
    while c < N:
        let mut b: int = 0
        while b < blocks_per_col:
            let mut max_abs: float = 0.0
            let mut e: int = 0
            while e < 32:
                k := b * 32 + e
                if k < K:
                    v := fabs(w.get(k, c))
                    if v > max_abs: max_abs = v
                e = e + 1
            let mut scale: float = max_abs / 7.0
            if scale < 0.00000001: scale = 1.0
            list_push(scales_out, scale)
            inv_s := 1.0 / scale
            let mut bi: int = 0
            while bi < 16:
                k0 := b * 32 + bi * 2
                k1 := k0 + 1
                let mut q0: int = 8
                let mut q1: int = 8
                if k0 < K:
                    q0 = to_int(round(w.get(k0, c) * inv_s)) + 8
                    if q0 < 0: q0 = 0
                    if q0 > 15: q0 = 15
                if k1 < K:
                    q1 = to_int(round(w.get(k1, c) * inv_s)) + 8
                    if q1 < 0: q1 = 0
                    if q1 > 15: q1 = 15
                list_push(qnibbles_out, (q0 & 15) | ((q1 & 15) << 4))
                bi = bi + 1
            b = b + 1
        c = c + 1

fn gemm_tiled(a: tensor, b: tensor, tile: int = 16) -> tensor:
    M := a.rows()
    K := a.cols()
    N := b.cols()
    out := tensor_zeros(M, N)
    let mut ii: int = 0
    while ii < M:
        let mut kk: int = 0
        while kk < K:
            let mut jj: int = 0
            while jj < N:
                i_end := ii + tile
                if i_end > M: i_end = M
                k_end := kk + tile
                if k_end > K: k_end = K
                j_end := jj + tile
                if j_end > N: j_end = N
                let mut i: int = ii
                while i < i_end:
                    let mut k: int = kk
                    while k < k_end:
                        av := a.get(i, k)
                        let mut j: int = jj
                        while j < j_end:
                            out.set(i, j, out.get(i, j) + av * b.get(k, j))
                            j = j + 1
                        k = k + 1
                    i = i + 1
                jj = jj + tile
            kk = kk + tile
        ii = ii + tile
    return out

// ============================================================================
//  cl-ai-attention: Multi-Head Self-Attention Module
// ----------------------------------------------------------------------------
//  Scaled dot-product multi-head attention with causal autoregressive masking:
//    * Query, Key, Value, Output linear projection transformations
//    * Numerically stable softmax attention matrix with optional causal triangle mask
//    * Exact analytical backward pass computing dW_q, dW_k, dW_v, dW_o, and dX
//    * Zero C++ headers, zero .cl_cache, zero foreign dependencies
// ============================================================================

struct MultiHeadAttention:
    dim: int
    heads: int
    head_dim: int
    scale: float
    w_q: Tensor
    w_k: Tensor
    w_v: Tensor
    w_o: Tensor
    gw_q: Tensor
    gw_k: Tensor
    gw_v: Tensor
    gw_o: Tensor
    cached_x: Tensor
    cached_q: Tensor
    cached_k: Tensor
    cached_v: Tensor
    cached_attn: Tensor
    cached_context: Tensor

fn mha_new(dim: int, heads: int) -> MultiHeadAttention:
    head_dim := dim / heads
    bound := 1.0 / sqrt(to_float(dim))
    wq := tensor_random(dim, dim, -bound, bound)
    wk := tensor_random(dim, dim, -bound, bound)
    wv := tensor_random(dim, dim, -bound, bound)
    wo := tensor_random(dim, dim, -bound, bound)
    gwq := tensor_zeros(dim, dim)
    gwk := tensor_zeros(dim, dim)
    gwv := tensor_zeros(dim, dim)
    gwo := tensor_zeros(dim, dim)
    scale := 1.0 / sqrt(to_float(head_dim))
    cx := tensor_zeros(1, 1)
    cq := tensor_zeros(1, 1)
    ck := tensor_zeros(1, 1)
    cv := tensor_zeros(1, 1)
    ca := tensor_zeros(1, 1)
    cctx := tensor_zeros(1, 1)
    return MultiHeadAttention(dim, heads, head_dim, scale, wq, wk, wv, wo, gwq, gwk, gwv, gwo, cx, cq, ck, cv, ca, cctx)

fn mha_forward(mha: MultiHeadAttention, x: Tensor, is_causal: int) -> Tensor:
    mha.cached_x = x.clone()
    q := x @ mha.w_q
    k := x @ mha.w_k
    v := x @ mha.w_v
    mha.cached_q = q
    mha.cached_k = k
    mha.cached_v = v
    
    kt := k.transpose()
    scores := (q @ kt) * mha.scale
    seq_len := x.rows()
    if is_causal == 1:
        r := 0
        while r < seq_len:
            c := r + 1
            while c < seq_len:
                tensor_set(scores, r, c, -10000.0)
                c = c + 1
            r = r + 1
            
    attn := scores.softmax()
    mha.cached_attn = attn
    context := attn @ v
    mha.cached_context = context
    out := context @ mha.w_o
    return out

fn mha_backward(mha: MultiHeadAttention, grad_out: Tensor) -> Tensor:
    // 1. Gradients for W_o
    ctx_t := mha.cached_context.transpose()
    g_wo := ctx_t @ grad_out
    mha.gw_o = mha.gw_o + g_wo
    
    // 2. Gradients for Context
    wo_t := mha.w_o.transpose()
    g_context := grad_out @ wo_t
    
    // 3. Gradients for V and Attn
    attn_t := mha.cached_attn.transpose()
    g_v := attn_t @ g_context
    vt := mha.cached_v.transpose()
    g_attn := g_context @ vt
    
    // 4. Backward through row-wise Softmax
    seq_len := mha.cached_x.rows()
    g_scores := tensor_zeros(seq_len, seq_len)
    r := 0
    while r < seq_len:
        dot_sum := 0.0
        c := 0
        while c < seq_len:
            dot_sum = dot_sum + g_attn.get(r, c) * mha.cached_attn.get(r, c)
            c = c + 1
        c = 0
        while c < seq_len:
            a_val := mha.cached_attn.get(r, c)
            gs := a_val * (g_attn.get(r, c) - dot_sum) * mha.scale
            tensor_set(g_scores, r, c, gs)
            c = c + 1
        r = r + 1
        
    // 5. Gradients for Q and K
    g_q := g_scores @ mha.cached_k
    gst := g_scores.transpose()
    g_k := gst @ mha.cached_q
    
    // 6. Gradients for projection weights W_q, W_k, W_v
    xt := mha.cached_x.transpose()
    mha.gw_q = mha.gw_q + (xt @ g_q)
    mha.gw_k = mha.gw_k + (xt @ g_k)
    mha.gw_v = mha.gw_v + (xt @ g_v)
    
    // 7. Gradients for input X
    wqt := mha.w_q.transpose()
    wkt := mha.w_k.transpose()
    wvt := mha.w_v.transpose()
    gx := (g_q @ wqt) + (g_k @ wkt) + (g_v @ wvt)
    return gx

fn mha_zero_grad(mha: MultiHeadAttention) -> void:
    tensor_free(mha.gw_q)
    tensor_free(mha.gw_k)
    tensor_free(mha.gw_v)
    tensor_free(mha.gw_o)
    mha.gw_q = tensor_zeros(mha.dim, mha.dim)
    mha.gw_k = tensor_zeros(mha.dim, mha.dim)
    mha.gw_v = tensor_zeros(mha.dim, mha.dim)
    mha.gw_o = tensor_zeros(mha.dim, mha.dim)

// ============================================================================
// Day 9 (H6.3): FlashAttention-2 (Online-Softmax Tiled Forward + Backward)
// & Paged KV-Cache (vLLM-style Block Table Memory Allocator)
// Pure vector[float] API — zero C deps, works on --llvm, cl run, --static-pure
// ============================================================================

model FlashAttnOut:
    out: vector[float]
    lse: vector[float]

fn flash_attention2_forward(&q: vector[float], &k: vector[float], &v: vector[float], seq_len: int, head_dim: int, scale: float, is_causal: int, block_n: int = 16) -> FlashAttnOut:
    let out: vector[float] = []
    let lse: vector[float] = []
    let mut i: int = 0
    while i < seq_len * head_dim:
        out.push(0.0)
        i = i + 1
    i = 0
    while i < seq_len:
        lse.push(0.0)
        i = i + 1

    i = 0
    while i < seq_len:
        let mut m_i: float = -1000000000.0
        let mut l_i: float = 0.0
        let mut j_start: int = 0
        while j_start < seq_len:
            let mut j_end: int = j_start + block_n
            if j_end > seq_len: j_end = seq_len
            let mut m_blk: float = -1000000000.0
            let scores: vector[float] = []
            let mut j: int = j_start
            while j < j_end:
                if is_causal == 1 and j > i:
                    scores.push(-1000000000.0)
                else:
                    let mut s: float = 0.0
                    let mut d: int = 0
                    while d < head_dim:
                        s = s + q[i * head_dim + d] * k[j * head_dim + d]
                        d = d + 1
                    s = s * scale
                    scores.push(s)
                    if s > m_blk: m_blk = s
                j = j + 1
            let mut m_new: float = m_i
            if m_blk > m_new: m_new = m_blk
            if m_new > -500000000.0:
                alpha := exp(m_i - m_new)
                let mut l_blk: float = 0.0
                let probs: vector[float] = []
                let mut bj: int = 0
                while bj < len(scores):
                    if scores[bj] < -500000000.0:
                        probs.push(0.0)
                    else:
                        p := exp(scores[bj] - m_new)
                        probs.push(p)
                        l_blk = l_blk + p
                    bj = bj + 1
                l_new := alpha * l_i + l_blk
                let mut d: int = 0
                while d < head_dim:
                    let mut pv: float = 0.0
                    bj = 0
                    while bj < len(probs):
                        jj := j_start + bj
                        pv = pv + probs[bj] * v[jj * head_dim + d]
                        bj = bj + 1
                    out[i * head_dim + d] = out[i * head_dim + d] * alpha + pv
                    d = d + 1
                m_i = m_new
                l_i = l_new
            j_start = j_start + block_n
        if l_i > 0.000000001:
            inv_l := 1.0 / l_i
            let mut d: int = 0
            while d < head_dim:
                out[i * head_dim + d] = out[i * head_dim + d] * inv_l
                d = d + 1
            lse[i] = m_i + log(l_i)
        i = i + 1
    return FlashAttnOut(out=out, lse=lse)

model FlashAttnGrads:
    dq: vector[float]
    dk: vector[float]
    dv: vector[float]

fn flash_attention2_backward(&q: vector[float], &k: vector[float], &v: vector[float], &out: vector[float], &lse: vector[float], &dout: vector[float], seq_len: int, head_dim: int, scale: float, is_causal: int) -> FlashAttnGrads:
    n := seq_len * head_dim
    let dq: vector[float] = []
    let dk: vector[float] = []
    let dv: vector[float] = []
    let mut z: int = 0
    while z < n:
        dq.push(0.0)
        dk.push(0.0)
        dv.push(0.0)
        z = z + 1
    let mut i: int = 0
    while i < seq_len:
        let mut d_i: float = 0.0
        let mut d: int = 0
        while d < head_dim:
            d_i = d_i + dout[i * head_dim + d] * out[i * head_dim + d]
            d = d + 1
        let mut j: int = 0
        while j < seq_len:
            if not (is_causal == 1 and j > i):
                let mut s: float = 0.0
                d = 0
                while d < head_dim:
                    s = s + q[i * head_dim + d] * k[j * head_dim + d]
                    d = d + 1
                p := exp(s * scale - lse[i])
                let mut dp: float = 0.0
                d = 0
                while d < head_dim:
                    dp = dp + dout[i * head_dim + d] * v[j * head_dim + d]
                    dv[j * head_dim + d] = dv[j * head_dim + d] + p * dout[i * head_dim + d]
                    d = d + 1
                ds := p * (dp - d_i) * scale
                d = 0
                while d < head_dim:
                    dq[i * head_dim + d] = dq[i * head_dim + d] + ds * k[j * head_dim + d]
                    dk[j * head_dim + d] = dk[j * head_dim + d] + ds * q[i * head_dim + d]
                    d = d + 1
            j = j + 1
        i = i + 1
    return FlashAttnGrads(dq=dq, dk=dk, dv=dv)

model PagedKvSeq:
    block_ids: vector[int]
    len_tokens: int

model PagedKvCache:
    max_blocks: int
    block_size: int
    head_dim: int
    k_pool: vector[float]
    v_pool: vector[float]
    free_blocks: vector[int]
    seqs: vector[PagedKvSeq]

fn paged_kv_new(max_blocks: int, block_size: int, head_dim: int) -> PagedKvCache:
    pool_len := max_blocks * block_size * head_dim
    let kp: vector[float] = []
    let vp: vector[float] = []
    let mut i: int = 0
    while i < pool_len:
        kp.push(0.0)
        vp.push(0.0)
        i = i + 1
    let fb: vector[int] = []
    i = max_blocks - 1
    while i >= 0:
        fb.push(i)
        i = i - 1
    let sq: vector[PagedKvSeq] = []
    return PagedKvCache(max_blocks=max_blocks, block_size=block_size, head_dim=head_dim, k_pool=kp, v_pool=vp, free_blocks=fb, seqs=sq)

fn paged_kv_alloc_seq(&cache: PagedKvCache) -> int:
    sid := len(cache.seqs)
    let bids: vector[int] = []
    cache.seqs.push(PagedKvSeq(block_ids=bids, len_tokens=0))
    return sid

fn paged_kv_append(&cache: PagedKvCache, seq_id: int, &k_tok: vector[float], &v_tok: vector[float]) -> int:
    pos := cache.seqs[seq_id].len_tokens
    blk_ord := pos / cache.block_size
    blk_off := pos % cache.block_size
    while blk_ord >= len(cache.seqs[seq_id].block_ids):
        if len(cache.free_blocks) == 0:
            return 0
        nb := cache.free_blocks[len(cache.free_blocks) - 1]
        list_pop(cache.free_blocks)
        cache.seqs[seq_id].block_ids.push(nb)
    phys_blk := cache.seqs[seq_id].block_ids[blk_ord]
    base := (phys_blk * cache.block_size + blk_off) * cache.head_dim
    let mut d: int = 0
    while d < cache.head_dim:
        cache.k_pool[base + d] = k_tok[d]
        cache.v_pool[base + d] = v_tok[d]
        d = d + 1
    cache.seqs[seq_id].len_tokens = pos + 1
    return 1

fn paged_kv_attend(&cache: PagedKvCache, seq_id: int, &q_tok: vector[float], scale: float) -> vector[float]:
    n := cache.seqs[seq_id].len_tokens
    let logits: vector[float] = []
    let mut mx: float = -1000000000.0
    let mut pos: int = 0
    while pos < n:
        blk_ord := pos / cache.block_size
        blk_off := pos % cache.block_size
        phys := cache.seqs[seq_id].block_ids[blk_ord]
        base := (phys * cache.block_size + blk_off) * cache.head_dim
        let mut s: float = 0.0
        let mut d: int = 0
        while d < cache.head_dim:
            s = s + q_tok[d] * cache.k_pool[base + d]
            d = d + 1
        s = s * scale
        logits.push(s)
        if s > mx: mx = s
        pos = pos + 1
    let mut se: float = 0.0
    let probs: vector[float] = []
    pos = 0
    while pos < n:
        p := exp(logits[pos] - mx)
        probs.push(p)
        se = se + p
        pos = pos + 1
    let out: vector[float] = []
    let mut d: int = 0
    while d < cache.head_dim:
        out.push(0.0)
        d = d + 1
    inv_se := 1.0 / (se + 0.000000001)
    pos = 0
    while pos < n:
        w := probs[pos] * inv_se
        blk_ord := pos / cache.block_size
        blk_off := pos % cache.block_size
        phys := cache.seqs[seq_id].block_ids[blk_ord]
        base := (phys * cache.block_size + blk_off) * cache.head_dim
        d = 0
        while d < cache.head_dim:
            out[d] = out[d] + w * cache.v_pool[base + d]
            d = d + 1
        pos = pos + 1
    return out

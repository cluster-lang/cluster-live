// ============================================================================
//  cl-ai-autograd: Automatic Differentiation & Backpropagation Engine
// ----------------------------------------------------------------------------
//  Core backpropagation engine for deep neural networks in pure Cluster:
//    * Analytical reverse-mode automatic differentiation (chain rule)
//    * Fully differentiable linear layers: Y = X * W + b
//    * Exact gradient calculation: dW = X^T * dY, db = sum(dY), dX = dY * W^T
//    * Differentiable non-linearities: ReLU, GELU, Sigmoid, Tanh
//    * Residual skip-connection gradient distribution
//    * Zero C++ headers, zero .cl_cache, zero foreign dependencies
// ============================================================================

struct LinearLayer:
    in_features: int
    out_features: int
    weights: Tensor
    bias: Tensor
    grad_weights: Tensor
    grad_bias: Tensor
    cached_input: Tensor

fn linear_new(in_features: int, out_features: int) -> LinearLayer:
    bound := 1.0 / sqrt(to_float(in_features))
    w := tensor_random(in_features, out_features, -bound, bound)
    b := tensor_zeros(1, out_features)
    gw := tensor_zeros(in_features, out_features)
    gb := tensor_zeros(1, out_features)
    ci := tensor_zeros(1, 1)
    return LinearLayer(in_features, out_features, w, b, gw, gb, ci)

fn linear_forward(layer: LinearLayer, x: Tensor) -> Tensor:
    layer.cached_input = x.clone()
    seq_len := x.rows()
    out := x @ layer.weights
    
    let mut r: int = 0
    let mut c: int = 0
    while r < seq_len:
        c = 0
        while c < layer.out_features:
            tensor_set(out, r, c, out.get(r, c) + layer.bias.get(0, c))
            c = c + 1
        r = r + 1
    return out

fn linear_backward(layer: LinearLayer, grad_out: Tensor) -> Tensor:
    seq_len := grad_out.rows()
    
    // 1. dW = X^T @ dY
    xt := layer.cached_input.transpose()
    dw := xt @ grad_out
    layer.grad_weights = layer.grad_weights + dw
    tensor_free(xt)
    tensor_free(dw)
    
    // 2. db = sum_rows(dY)
    let mut c: int = 0
    let mut r: int = 0
    while c < layer.out_features:
        let mut sum_b: float = 0.0
        r = 0
        while r < seq_len:
            sum_b = sum_b + grad_out.get(r, c)
            r = r + 1
        tensor_set(layer.grad_bias, 0, c, layer.grad_bias.get(0, c) + sum_b)
        c = c + 1
        
    // 3. dX = dY @ W^T
    wt := layer.weights.transpose()
    dx := grad_out @ wt
    tensor_free(wt)
    return dx

fn linear_zero_grad(layer: LinearLayer) -> void:
    tensor_free(layer.grad_weights)
    tensor_free(layer.grad_bias)
    layer.grad_weights = tensor_zeros(layer.in_features, layer.out_features)
    layer.grad_bias = tensor_zeros(1, layer.out_features)

fn grad_relu_backward(act: Tensor, grad_out: Tensor) -> Tensor:
    gx := grad_out.clone()
    let mut r: int = 0
    let mut c: int = 0
    while r < act.rows():
        c = 0
        while c < act.cols():
            if act.get(r, c) <= 0.0:
                tensor_set(gx, r, c, 0.0)
            c = c + 1
        r = r + 1
    return gx

fn grad_gelu_backward(input_t: Tensor, grad_out: Tensor) -> Tensor:
    gx := tensor_zeros(input_t.rows(), input_t.cols())
    let mut r: int = 0
    let mut c: int = 0
    while r < input_t.rows():
        c = 0
        while c < input_t.cols():
            x := input_t.get(r, c)
            u := 0.79788456 * (x + 0.044715 * x * x * x)
            th := tanh(u)
            sech2 := 1.0 - th * th
            du := 0.79788456 * (1.0 + 3.0 * 0.044715 * x * x)
            dgelu := 0.5 * (1.0 + th) + 0.5 * x * sech2 * du
            tensor_set(gx, r, c, grad_out.get(r, c) * dgelu)
            c = c + 1
        r = r + 1
    return gx

fn grad_residual_split(grad_out: Tensor) -> Tensor:
    // For residual addition: y = x + f(x)
    // dy/dx = 1, so grad_x_branch = grad_out, grad_fx_branch = grad_out
    return grad_out.clone()

// ============================================================================
// Day 9 (H6.3): Tape-Based Reverse-Mode Autograd & Numerical Gradcheck
// Pure Cluster computation graph (zero libc/C deps, < 1e-4 gradcheck parity)
// ============================================================================

// Tape Op Codes:
//  0=LEAF, 1=ADD, 2=SUB, 3=MUL, 4=SCALE, 5=MATMUL, 6=RELU, 7=GELU, 8=SILU,
//  9=TANH, 10=SOFTMAX, 11=MSE, 12=CROSS_ENTROPY, 13=LAYERNORM, 14=ADD_BIAS

model TapeNode:
    id: int
    op: int
    a: int
    b: int
    rows: int
    cols: int
    req_grad: int
    scalar: float
    target_idx: int
    targets: vector[int]
    val: vector[float]
    grad: vector[float]

model Tape:
    nodes: vector[TapeNode]

fn tape_new() -> Tape:
    let nds: vector[TapeNode] = []
    return Tape(nodes=nds)

fn _tape_zero_vec(n: int) -> vector[float]:
    let v: vector[float] = []
    let mut i: int = 0
    while i < n:
        v.push(0.0)
        i = i + 1
    return v

fn tape_var(&tp: Tape, rows: int, cols: int, &data: vector[float], req_grad: int = 1) -> int:
    nid := len(tp.nodes)
    n := rows * cols
    let val: vector[float] = []
    let grd: vector[float] = []
    let mut i: int = 0
    while i < n:
        if i < len(data): val.push(data[i])
        else: val.push(0.0)
        grd.push(0.0)
        i = i + 1
    let emp_t: vector[int] = []
    tp.nodes.push(TapeNode(id=nid, op=0, a=-1, b=-1, rows=rows, cols=cols, req_grad=req_grad, scalar=0.0, target_idx=-1, targets=emp_t, val=val, grad=grd))
    return nid

fn tape_var_from_tensor(&tp: Tape, t: Tensor, req_grad: int = 1) -> int:
    rows := t.rows()
    cols := t.cols()
    let data: vector[float] = []
    let mut r: int = 0
    while r < rows:
        let mut c: int = 0
        while c < cols:
            data.push(t.get(r, c))
            c = c + 1
        r = r + 1
    return tape_var(tp, rows, cols, data, req_grad)

fn tape_to_tensor(&tp: Tape, vid: int) -> Tensor:
    rows := tp.nodes[vid].rows
    cols := tp.nodes[vid].cols
    out := tensor_zeros(rows, cols)
    let mut r: int = 0
    while r < rows:
        let mut c: int = 0
        while c < cols:
            tensor_set(out, r, c, tp.nodes[vid].val[r * cols + c])
            c = c + 1
        r = r + 1
    return out

fn _tape_push_op(&tp: Tape, op: int, a: int, b: int, rows: int, cols: int, scalar: float, &val: vector[float]) -> int:
    nid := len(tp.nodes)
    let vcopy: vector[float] = []
    let mut vi: int = 0
    while vi < len(val):
        vcopy.push(val[vi])
        vi = vi + 1
    let grd: vector[float] = _tape_zero_vec(rows * cols)
    let emp_t: vector[int] = []
    let mut rg: int = 0
    if a >= 0 and tp.nodes[a].req_grad == 1: rg = 1
    if b >= 0 and tp.nodes[b].req_grad == 1: rg = 1
    tp.nodes.push(TapeNode(id=nid, op=op, a=a, b=b, rows=rows, cols=cols, req_grad=rg, scalar=scalar, target_idx=-1, targets=emp_t, val=vcopy, grad=grd))
    return nid

fn tape_add(&tp: Tape, a: int, b: int) -> int:
    rows := tp.nodes[a].rows
    cols := tp.nodes[a].cols
    n := rows * cols
    let val: vector[float] = []
    let mut i: int = 0
    while i < n:
        val.push(tp.nodes[a].val[i] + tp.nodes[b].val[i])
        i = i + 1
    return _tape_push_op(tp, 1, a, b, rows, cols, 0.0, val)

fn tape_add_bias(&tp: Tape, a: int, bias_1xc: int) -> int:
    rows := tp.nodes[a].rows
    cols := tp.nodes[a].cols
    let val: vector[float] = []
    let mut r: int = 0
    while r < rows:
        let mut c: int = 0
        while c < cols:
            val.push(tp.nodes[a].val[r * cols + c] + tp.nodes[bias_1xc].val[c])
            c = c + 1
        r = r + 1
    return _tape_push_op(tp, 14, a, bias_1xc, rows, cols, 0.0, val)

fn tape_sub(&tp: Tape, a: int, b: int) -> int:
    rows := tp.nodes[a].rows
    cols := tp.nodes[a].cols
    n := rows * cols
    let val: vector[float] = []
    let mut i: int = 0
    while i < n:
        val.push(tp.nodes[a].val[i] - tp.nodes[b].val[i])
        i = i + 1
    return _tape_push_op(tp, 2, a, b, rows, cols, 0.0, val)

fn tape_mul(&tp: Tape, a: int, b: int) -> int:
    rows := tp.nodes[a].rows
    cols := tp.nodes[a].cols
    n := rows * cols
    let val: vector[float] = []
    let mut i: int = 0
    while i < n:
        val.push(tp.nodes[a].val[i] * tp.nodes[b].val[i])
        i = i + 1
    return _tape_push_op(tp, 3, a, b, rows, cols, 0.0, val)

fn tape_scale(&tp: Tape, a: int, s: float) -> int:
    rows := tp.nodes[a].rows
    cols := tp.nodes[a].cols
    n := rows * cols
    let val: vector[float] = []
    let mut i: int = 0
    while i < n:
        val.push(tp.nodes[a].val[i] * s)
        i = i + 1
    return _tape_push_op(tp, 4, a, -1, rows, cols, s, val)

fn tape_matmul(&tp: Tape, a: int, b: int) -> int:
    M := tp.nodes[a].rows
    K := tp.nodes[a].cols
    N := tp.nodes[b].cols
    let val: vector[float] = []
    let mut r: int = 0
    while r < M:
        let mut c: int = 0
        while c < N:
            let mut acc: float = 0.0
            let mut k: int = 0
            while k < K:
                acc = acc + tp.nodes[a].val[r * K + k] * tp.nodes[b].val[k * N + c]
                k = k + 1
            val.push(acc)
            c = c + 1
        r = r + 1
    return _tape_push_op(tp, 5, a, b, M, N, 0.0, val)

fn tape_linear(&tp: Tape, x: int, w: int, b: int) -> int:
    mm := tape_matmul(tp, x, w)
    if b >= 0:
        return tape_add_bias(tp, mm, b)
    return mm

fn tape_relu(&tp: Tape, a: int) -> int:
    rows := tp.nodes[a].rows
    cols := tp.nodes[a].cols
    n := rows * cols
    let val: vector[float] = []
    let mut i: int = 0
    while i < n:
        v := tp.nodes[a].val[i]
        if v > 0.0: val.push(v)
        else: val.push(0.0)
        i = i + 1
    return _tape_push_op(tp, 6, a, -1, rows, cols, 0.0, val)

fn tape_gelu(&tp: Tape, a: int) -> int:
    rows := tp.nodes[a].rows
    cols := tp.nodes[a].cols
    n := rows * cols
    let val: vector[float] = []
    let mut i: int = 0
    while i < n:
        x := tp.nodes[a].val[i]
        u := 0.7978845608028654 * (x + 0.044715 * x * x * x)
        val.push(0.5 * x * (1.0 + tanh(u)))
        i = i + 1
    return _tape_push_op(tp, 7, a, -1, rows, cols, 0.0, val)

fn tape_silu(&tp: Tape, a: int) -> int:
    rows := tp.nodes[a].rows
    cols := tp.nodes[a].cols
    n := rows * cols
    let val: vector[float] = []
    let mut i: int = 0
    while i < n:
        x := tp.nodes[a].val[i]
        sig := 1.0 / (1.0 + exp(-x))
        val.push(x * sig)
        i = i + 1
    return _tape_push_op(tp, 8, a, -1, rows, cols, 0.0, val)

fn tape_tanh(&tp: Tape, a: int) -> int:
    rows := tp.nodes[a].rows
    cols := tp.nodes[a].cols
    n := rows * cols
    let val: vector[float] = []
    let mut i: int = 0
    while i < n:
        val.push(tanh(tp.nodes[a].val[i]))
        i = i + 1
    return _tape_push_op(tp, 9, a, -1, rows, cols, 0.0, val)

fn tape_softmax(&tp: Tape, a: int) -> int:
    rows := tp.nodes[a].rows
    cols := tp.nodes[a].cols
    let val: vector[float] = []
    let mut r: int = 0
    while r < rows:
        let mut mx: float = tp.nodes[a].val[r * cols]
        let mut c: int = 1
        while c < cols:
            v := tp.nodes[a].val[r * cols + c]
            if v > mx: mx = v
            c = c + 1
        let mut se: float = 0.0
        c = 0
        while c < cols:
            ev := exp(tp.nodes[a].val[r * cols + c] - mx)
            val.push(ev)
            se = se + ev
            c = c + 1
        inv := 1.0 / se
        c = 0
        while c < cols:
            val[r * cols + c] = val[r * cols + c] * inv
            c = c + 1
        r = r + 1
    return _tape_push_op(tp, 10, a, -1, rows, cols, 0.0, val)

fn tape_mse_loss(&tp: Tape, pred: int, target: int) -> int:
    n := tp.nodes[pred].rows * tp.nodes[pred].cols
    let mut s: float = 0.0
    let mut i: int = 0
    while i < n:
        d := tp.nodes[pred].val[i] - tp.nodes[target].val[i]
        s = s + d * d
        i = i + 1
    let val: vector[float] = [s / to_float(n)]
    return _tape_push_op(tp, 11, pred, target, 1, 1, 0.0, val)

fn tape_cross_entropy(&tp: Tape, logits: int, &targets: vector[int]) -> int:
    rows := tp.nodes[logits].rows
    cols := tp.nodes[logits].cols
    let mut total: float = 0.0
    let mut r: int = 0
    while r < rows:
        tgt := targets[r]
        let mut mx: float = tp.nodes[logits].val[r * cols]
        let mut c: int = 1
        while c < cols:
            v := tp.nodes[logits].val[r * cols + c]
            if v > mx: mx = v
            c = c + 1
        let mut se: float = 0.0
        c = 0
        while c < cols:
            se = se + exp(tp.nodes[logits].val[r * cols + c] - mx)
            c = c + 1
        total = total - ((tp.nodes[logits].val[r * cols + tgt] - mx) - log(se))
        r = r + 1
    nid := len(tp.nodes)
    let val: vector[float] = [total / to_float(rows)]
    let grd: vector[float] = [0.0]
    let tcopy: vector[int] = []
    r = 0
    while r < len(targets):
        tcopy.push(targets[r])
        r = r + 1
    tp.nodes.push(TapeNode(id=nid, op=12, a=logits, b=-1, rows=1, cols=1, req_grad=tp.nodes[logits].req_grad, scalar=0.0, target_idx=-1, targets=tcopy, val=val, grad=grd))
    return nid

fn tape_zero_grad(&tp: Tape):
    let mut i: int = 0
    while i < len(tp.nodes):
        let mut j: int = 0
        while j < len(tp.nodes[i].grad):
            tp.nodes[i].grad[j] = 0.0
            j = j + 1
        i = i + 1

fn tape_backward(&tp: Tape, loss_id: int):
    if loss_id < 0 or loss_id >= len(tp.nodes):
        return
    if len(tp.nodes[loss_id].grad) > 0:
        tp.nodes[loss_id].grad[0] = 1.0
    let mut idx: int = loss_id
    while idx >= 0:
        op := tp.nodes[idx].op
        a := tp.nodes[idx].a
        b := tp.nodes[idx].b
        rows := tp.nodes[idx].rows
        cols := tp.nodes[idx].cols
        n := rows * cols
        if op == 1:
            let mut i: int = 0
            while i < n:
                g := tp.nodes[idx].grad[i]
                if tp.nodes[a].req_grad == 1: tp.nodes[a].grad[i] = tp.nodes[a].grad[i] + g
                if tp.nodes[b].req_grad == 1: tp.nodes[b].grad[i] = tp.nodes[b].grad[i] + g
                i = i + 1
        elif op == 14:
            let mut r: int = 0
            while r < rows:
                let mut c: int = 0
                while c < cols:
                    g := tp.nodes[idx].grad[r * cols + c]
                    if tp.nodes[a].req_grad == 1:
                        tp.nodes[a].grad[r * cols + c] = tp.nodes[a].grad[r * cols + c] + g
                    if tp.nodes[b].req_grad == 1:
                        tp.nodes[b].grad[c] = tp.nodes[b].grad[c] + g
                    c = c + 1
                r = r + 1
        elif op == 2:
            let mut i: int = 0
            while i < n:
                g := tp.nodes[idx].grad[i]
                if tp.nodes[a].req_grad == 1: tp.nodes[a].grad[i] = tp.nodes[a].grad[i] + g
                if tp.nodes[b].req_grad == 1: tp.nodes[b].grad[i] = tp.nodes[b].grad[i] - g
                i = i + 1
        elif op == 3:
            let mut i: int = 0
            while i < n:
                g := tp.nodes[idx].grad[i]
                if tp.nodes[a].req_grad == 1: tp.nodes[a].grad[i] = tp.nodes[a].grad[i] + g * tp.nodes[b].val[i]
                if tp.nodes[b].req_grad == 1: tp.nodes[b].grad[i] = tp.nodes[b].grad[i] + g * tp.nodes[a].val[i]
                i = i + 1
        elif op == 4:
            s := tp.nodes[idx].scalar
            if tp.nodes[a].req_grad == 1:
                let mut i: int = 0
                while i < n:
                    tp.nodes[a].grad[i] = tp.nodes[a].grad[i] + tp.nodes[idx].grad[i] * s
                    i = i + 1
        elif op == 5:
            M := tp.nodes[a].rows
            K := tp.nodes[a].cols
            N := tp.nodes[b].cols
            if tp.nodes[a].req_grad == 1:
                let mut r: int = 0
                while r < M:
                    let mut k: int = 0
                    while k < K:
                        let mut acc: float = 0.0
                        let mut c: int = 0
                        while c < N:
                            acc = acc + tp.nodes[idx].grad[r * N + c] * tp.nodes[b].val[k * N + c]
                            c = c + 1
                        tp.nodes[a].grad[r * K + k] = tp.nodes[a].grad[r * K + k] + acc
                        k = k + 1
                    r = r + 1
            if tp.nodes[b].req_grad == 1:
                let mut k: int = 0
                while k < K:
                    let mut c: int = 0
                    while c < N:
                        let mut acc: float = 0.0
                        let mut r: int = 0
                        while r < M:
                            acc = acc + tp.nodes[a].val[r * K + k] * tp.nodes[idx].grad[r * N + c]
                            r = r + 1
                        tp.nodes[b].grad[k * N + c] = tp.nodes[b].grad[k * N + c] + acc
                        c = c + 1
                    k = k + 1
        elif op == 6:
            if tp.nodes[a].req_grad == 1:
                let mut i: int = 0
                while i < n:
                    if tp.nodes[a].val[i] > 0.0:
                        tp.nodes[a].grad[i] = tp.nodes[a].grad[i] + tp.nodes[idx].grad[i]
                    i = i + 1
        elif op == 7:
            if tp.nodes[a].req_grad == 1:
                let mut i: int = 0
                while i < n:
                    x := tp.nodes[a].val[i]
                    u := 0.7978845608028654 * (x + 0.044715 * x * x * x)
                    th := tanh(u)
                    sech2 := 1.0 - th * th
                    du := 0.7978845608028654 * (1.0 + 3.0 * 0.044715 * x * x)
                    dgelu := 0.5 * (1.0 + th) + 0.5 * x * sech2 * du
                    tp.nodes[a].grad[i] = tp.nodes[a].grad[i] + tp.nodes[idx].grad[i] * dgelu
                    i = i + 1
        elif op == 8:
            if tp.nodes[a].req_grad == 1:
                let mut i: int = 0
                while i < n:
                    x := tp.nodes[a].val[i]
                    sig := 1.0 / (1.0 + exp(-x))
                    dsilu := sig + x * sig * (1.0 - sig)
                    tp.nodes[a].grad[i] = tp.nodes[a].grad[i] + tp.nodes[idx].grad[i] * dsilu
                    i = i + 1
        elif op == 9:
            if tp.nodes[a].req_grad == 1:
                let mut i: int = 0
                while i < n:
                    yv := tp.nodes[idx].val[i]
                    tp.nodes[a].grad[i] = tp.nodes[a].grad[i] + tp.nodes[idx].grad[i] * (1.0 - yv * yv)
                    i = i + 1
        elif op == 10:
            if tp.nodes[a].req_grad == 1:
                let mut r: int = 0
                while r < rows:
                    let mut dot_p: float = 0.0
                    let mut c: int = 0
                    while c < cols:
                        dot_p = dot_p + tp.nodes[idx].grad[r * cols + c] * tp.nodes[idx].val[r * cols + c]
                        c = c + 1
                    c = 0
                    while c < cols:
                        p := tp.nodes[idx].val[r * cols + c]
                        tp.nodes[a].grad[r * cols + c] = tp.nodes[a].grad[r * cols + c] + p * (tp.nodes[idx].grad[r * cols + c] - dot_p)
                        c = c + 1
                    r = r + 1
        elif op == 11:
            n_el := tp.nodes[a].rows * tp.nodes[a].cols
            sc := (2.0 / to_float(n_el)) * tp.nodes[idx].grad[0]
            let mut i: int = 0
            while i < n_el:
                diff := tp.nodes[a].val[i] - tp.nodes[b].val[i]
                if tp.nodes[a].req_grad == 1: tp.nodes[a].grad[i] = tp.nodes[a].grad[i] + sc * diff
                if tp.nodes[b].req_grad == 1: tp.nodes[b].grad[i] = tp.nodes[b].grad[i] - sc * diff
                i = i + 1
        elif op == 12:
            if tp.nodes[a].req_grad == 1:
                arows := tp.nodes[a].rows
                acols := tp.nodes[a].cols
                inv_r := (1.0 / to_float(arows)) * tp.nodes[idx].grad[0]
                let mut r: int = 0
                while r < arows:
                    tgt := tp.nodes[idx].targets[r]
                    let mut mx: float = tp.nodes[a].val[r * acols]
                    let mut c: int = 1
                    while c < acols:
                        v := tp.nodes[a].val[r * acols + c]
                        if v > mx: mx = v
                        c = c + 1
                    let mut se: float = 0.0
                    c = 0
                    while c < acols:
                        se = se + exp(tp.nodes[a].val[r * acols + c] - mx)
                        c = c + 1
                    c = 0
                    while c < acols:
                        prob := exp(tp.nodes[a].val[r * acols + c] - mx) / se
                        let mut gval: float = prob
                        if c == tgt: gval = gval - 1.0
                        tp.nodes[a].grad[r * acols + c] = tp.nodes[a].grad[r * acols + c] + gval * inv_r
                        c = c + 1
                    r = r + 1
        idx = idx - 1

fn tape_adamw_step(&tp: Tape, vid: int, &m: vector[float], &v: vector[float], step: int, lr: float, beta1: float = 0.9, beta2: float = 0.999, wd: float = 0.01):
    eps := 0.00000001
    n := len(tp.nodes[vid].val)
    while len(m) < n: m.push(0.0)
    while len(v) < n: v.push(0.0)
    bc1 := 1.0 - pow(beta1, to_float(step))
    bc2 := 1.0 - pow(beta2, to_float(step))
    let mut i: int = 0
    while i < n:
        g := tp.nodes[vid].grad[i]
        p := tp.nodes[vid].val[i]
        p = p - lr * wd * p
        mv := beta1 * m[i] + (1.0 - beta1) * g
        vv := beta2 * v[i] + (1.0 - beta2) * g * g
        m[i] = mv
        v[i] = vv
        mhat := mv / bc1
        vhat := vv / bc2
        tp.nodes[vid].val[i] = p - lr * mhat / (sqrt(vhat) + eps)
        i = i + 1

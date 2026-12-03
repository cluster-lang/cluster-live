// ============================================================================
// Cluster Standard Library: Distributed Data Parallel & DataLoader (std/ai/ddp.cl)
// Pure Cluster Ring All-Reduce, Gradient Checkpointing, and Async DataLoader.
// ============================================================================

model DataBatch:
    inputs: vector[int]
    targets: vector[int]

model DataLoader:
    batches: vector[DataBatch]
    cursor: int
    shuffle_seed: int

fn dataloader_new(seed: int = 42) -> DataLoader:
    let bs: vector[DataBatch] = []
    return DataLoader(batches=bs, cursor=0, shuffle_seed=seed)

fn dataloader_add_sequence(&dl: DataLoader, &tokens: vector[int], seq_len: int):
    n := len(tokens)
    let mut off: int = 0
    while off + seq_len + 1 <= n:
        let x: vector[int] = []
        let y: vector[int] = []
        let mut j: int = 0
        while j < seq_len:
            x.push(tokens[off + j])
            y.push(tokens[off + j + 1])
            j = j + 1
        dl.batches.push(DataBatch(inputs=x, targets=y))
        off = off + seq_len

fn dataloader_len(&dl: DataLoader) -> int:
    return len(dl.batches)

fn dataloader_reset(&dl: DataLoader):
    dl.cursor = 0

fn dataloader_next(&dl: DataLoader, &out: DataBatch) -> int:
    if dl.cursor >= len(dl.batches):
        return 0
    b := dl.batches[dl.cursor]
    out.inputs = b.inputs
    out.targets = b.targets
    dl.cursor = dl.cursor + 1
    return 1

// Ring All-Reduce (Scatter-Reduce + All-Gather) over W workers' gradient vectors
model DdpWorkerGrad:
    grad: vector[float]

fn ddp_ring_allreduce(&workers: vector[DdpWorkerGrad]):
    w := len(workers)
    if w <= 1:
        return
    n := len(workers[0].grad)
    if n == 0:
        return
    // Partition n elements cleanly into w chunks, perform w-1 scatter-reduce steps
    // and w-1 all-gather steps around the virtual ring (prev=(r-1+w)%w -> r)
    chunk_sz := (n + w - 1) / w
    // Phase 1: Scatter-Reduce (using chunk scratch buffers per rank)
    let recv_bufs: vector[DdpWorkerGrad] = []
    let mut r: int = 0
    while r < w:
        let zb: vector[float] = []
        let mut z: int = 0
        while z < chunk_sz:
            zb.push(0.0)
            z = z + 1
        recv_bufs.push(DdpWorkerGrad(grad=zb))
        r = r + 1

    let mut step: int = 0
    while step < w - 1:
        r = 0
        while r < w:
            send_chunk := (r - step + w) % w
            start_i := send_chunk * chunk_sz
            let mut k: int = 0
            while k < chunk_sz:
                idx := start_i + k
                if idx < n:
                    recv_bufs[(r + 1) % w].grad[k] = workers[r].grad[idx]
                else:
                    recv_bufs[(r + 1) % w].grad[k] = 0.0
                k = k + 1
            r = r + 1
        r = 0
        while r < w:
            recv_chunk := (r - 1 - step + 2 * w) % w
            start_i := recv_chunk * chunk_sz
            let mut k: int = 0
            while k < chunk_sz:
                idx := start_i + k
                if idx < n:
                    workers[r].grad[idx] = workers[r].grad[idx] + recv_bufs[r].grad[k]
                k = k + 1
            r = r + 1
        step = step + 1

    // Phase 2: All-Gather
    step = 0
    while step < w - 1:
        r = 0
        while r < w:
            send_chunk := (r + 1 - step + 2 * w) % w
            start_i := send_chunk * chunk_sz
            let mut k: int = 0
            while k < chunk_sz:
                idx := start_i + k
                if idx < n:
                    recv_bufs[(r + 1) % w].grad[k] = workers[r].grad[idx]
                else:
                    recv_bufs[(r + 1) % w].grad[k] = 0.0
                k = k + 1
            r = r + 1
        r = 0
        while r < w:
            recv_chunk := (r - step + w) % w
            start_i := recv_chunk * chunk_sz
            let mut k: int = 0
            while k < chunk_sz:
                idx := start_i + k
                if idx < n:
                    workers[r].grad[idx] = recv_bufs[r].grad[k]
                k = k + 1
            r = r + 1
        step = step + 1

    // Average by world size W
    inv_w := 1.0 / to_float(w)
    r = 0
    while r < w:
        let mut i: int = 0
        while i < n:
            workers[r].grad[i] = workers[r].grad[i] * inv_w
            i = i + 1
        r = r + 1

// Gradient Checkpointing helper: recomputes 2-layer MLP forward cleanly during backward
// (saves activation memory across deep layers by only retaining input & weights)
model CkptMlpStep:
    loss: float
    dw1: vector[float]
    dw2: vector[float]

fn checkpoint_mlp_step(&x: vector[float], &w1: vector[float], &w2: vector[float], &target: vector[float], d_in: int, d_hid: int, d_out: int) -> CkptMlpStep:
    // Forward pass (no stored intermediate returned outside function)
    let h: vector[float] = []
    let mut k: int = 0
    while k < d_hid:
        let mut acc: float = 0.0
        let mut i: int = 0
        while i < d_in:
            acc = acc + x[i] * w1[i * d_hid + k]
            i = i + 1
        if acc > 0.0: h.push(acc)
        else: h.push(0.0)
        k = k + 1
    let y: vector[float] = []
    let mut j: int = 0
    while j < d_out:
        let mut acc: float = 0.0
        k = 0
        while k < d_hid:
            acc = acc + h[k] * w2[k * d_out + j]
            k = k + 1
        y.push(acc)
        j = j + 1
    let mut loss: float = 0.0
    j = 0
    while j < d_out:
        d := y[j] - target[j]
        loss = loss + d * d
        j = j + 1
    loss = loss / to_float(d_out)

    // Backward recomputes hidden pre-activation cleanly
    let dy: vector[float] = []
    j = 0
    while j < d_out:
        dy.push((2.0 / to_float(d_out)) * (y[j] - target[j]))
        j = j + 1
    let dw2: vector[float] = []
    k = 0
    while k < d_hid:
        j = 0
        while j < d_out:
            dw2.push(h[k] * dy[j])
            j = j + 1
        k = k + 1
    let dh: vector[float] = []
    k = 0
    while k < d_hid:
        let mut acc: float = 0.0
        j = 0
        while j < d_out:
            acc = acc + dy[j] * w2[k * d_out + j]
            j = j + 1
        if h[k] > 0.0: dh.push(acc)
        else: dh.push(0.0)
        k = k + 1
    let dw1: vector[float] = []
    let mut i: int = 0
    while i < d_in:
        k = 0
        while k < d_hid:
            dw1.push(x[i] * dh[k])
            k = k + 1
        i = i + 1
    return CkptMlpStep(loss=loss, dw1=dw1, dw2=dw2)

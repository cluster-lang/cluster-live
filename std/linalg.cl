// Cluster Standard Library: Dense & Sparse Linear Algebra + Solvers (std/linalg.cl)
// Pure Cluster: Matrix ops, LU solve/det/inv, Cholesky, QR, Jacobi Eigenvalues,
// One-Sided Jacobi SVD, Sparse CSR + Conjugate Gradient, and Simplex LP solver.

import "std/fmath.cl"

model Matrix:
    rows: int
    cols: int
    data: vector[float]

fn mat_zeros(r: int, c: int) -> Matrix:
    let d: vector[float] = []
    let mut i: int = 0
    while i < r * c:
        d.push(0.0)
        i = i + 1
    return Matrix(rows=r, cols=c, data=d)

fn mat_eye(n: int) -> Matrix:
    m := mat_zeros(n, n)
    let mut i: int = 0
    while i < n:
        m.data[i * n + i] = 1.0
        i = i + 1
    return m

fn mat_from(r: int, c: int, &vals: vector[float]) -> Matrix:
    let d: vector[float] = []
    let mut i: int = 0
    while i < r * c:
        if i < len(vals): d.push(vals[i])
        else: d.push(0.0)
        i = i + 1
    return Matrix(rows=r, cols=c, data=d)

fn mat_clone(&a: Matrix) -> Matrix:
    return mat_from(a.rows, a.cols, a.data)

fn mat_get(&a: Matrix, r: int, c: int) -> float:
    return a.data[r * a.cols + c]

fn mat_set(&a: Matrix, r: int, c: int, v: float):
    a.data[r * a.cols + c] = v

fn mat_add(&a: Matrix, &b: Matrix) -> Matrix:
    out := mat_zeros(a.rows, a.cols)
    let mut i: int = 0
    while i < len(out.data):
        out.data[i] = a.data[i] + b.data[i]
        i = i + 1
    return out

fn mat_sub(&a: Matrix, &b: Matrix) -> Matrix:
    out := mat_zeros(a.rows, a.cols)
    let mut i: int = 0
    while i < len(out.data):
        out.data[i] = a.data[i] - b.data[i]
        i = i + 1
    return out

fn mat_scale(&a: Matrix, s: float) -> Matrix:
    out := mat_zeros(a.rows, a.cols)
    let mut i: int = 0
    while i < len(out.data):
        out.data[i] = a.data[i] * s
        i = i + 1
    return out

fn mat_transpose(&a: Matrix) -> Matrix:
    out := mat_zeros(a.cols, a.rows)
    let mut i: int = 0
    while i < a.rows:
        let mut j: int = 0
        while j < a.cols:
            out.data[j * a.rows + i] = a.data[i * a.cols + j]
            j = j + 1
        i = i + 1
    return out

fn mat_mul(&a: Matrix, &b: Matrix) -> Matrix:
    out := mat_zeros(a.rows, b.cols)
    let mut i: int = 0
    while i < a.rows:
        let mut k: int = 0
        while k < a.cols:
            aik := a.data[i * a.cols + k]
            let mut j: int = 0
            while j < b.cols:
                out.data[i * b.cols + j] = out.data[i * b.cols + j] + aik * b.data[k * b.cols + j]
                j = j + 1
            k = k + 1
        i = i + 1
    return out

fn mat_norm_fro(&a: Matrix) -> float:
    let mut s: float = 0.0
    let mut i: int = 0
    while i < len(a.data):
        v := a.data[i]
        s = s + v * v
        i = i + 1
    return fmath_sqrt(s)

// Gaussian Elimination with Partial Pivoting -> solves A x = b
fn mat_lu_solve(&a_in: Matrix, &b_in: vector[float]) -> vector[float]:
    n := a_in.rows
    a := mat_clone(a_in)
    let x: vector[float] = []
    let b: vector[float] = []
    let mut i: int = 0
    while i < n:
        x.push(0.0)
        b.push(b_in[i])
        i = i + 1
    let mut k: int = 0
    while k < n:
        let mut piv: int = k
        let mut mx: float = fmath_fabs(a.data[k * n + k])
        let mut r: int = k + 1
        while r < n:
            av := fmath_fabs(a.data[r * n + k])
            if av > mx:
                mx = av
                piv = r
            r = r + 1
        if piv != k:
            let mut c: int = 0
            while c < n:
                t := a.data[k * n + c]
                a.data[k * n + c] = a.data[piv * n + c]
                a.data[piv * n + c] = t
                c = c + 1
            tb := b[k]
            b[k] = b[piv]
            b[piv] = tb
        diag := a.data[k * n + k]
        if fmath_fabs(diag) < 0.00000000000001:
            return x
        r = k + 1
        while r < n:
            fac := a.data[r * n + k] / diag
            let mut c: int = k
            while c < n:
                a.data[r * n + c] = a.data[r * n + c] - fac * a.data[k * n + c]
                c = c + 1
            b[r] = b[r] - fac * b[k]
            r = r + 1
        k = k + 1
    i = n - 1
    while i >= 0:
        let mut s: float = b[i]
        let mut j: int = i + 1
        while j < n:
            s = s - a.data[i * n + j] * x[j]
            j = j + 1
        x[i] = s / a.data[i * n + i]
        i = i - 1
    return x

fn mat_det(&a_in: Matrix) -> float:
    n := a_in.rows
    a := mat_clone(a_in)
    let mut det: float = 1.0
    let mut k: int = 0
    while k < n:
        let mut piv: int = k
        let mut mx: float = fmath_fabs(a.data[k * n + k])
        let mut r: int = k + 1
        while r < n:
            av := fmath_fabs(a.data[r * n + k])
            if av > mx:
                mx = av
                piv = r
            r = r + 1
        if piv != k:
            let mut c: int = k
            while c < n:
                t := a.data[k * n + c]
                a.data[k * n + c] = a.data[piv * n + c]
                a.data[piv * n + c] = t
                c = c + 1
            det = 0.0 - det
        diag := a.data[k * n + k]
        if fmath_fabs(diag) < 0.00000000000001:
            return 0.0
        det = det * diag
        r = k + 1
        while r < n:
            fac := a.data[r * n + k] / diag
            let mut c: int = k + 1
            while c < n:
                a.data[r * n + c] = a.data[r * n + c] - fac * a.data[k * n + c]
                c = c + 1
            r = r + 1
        k = k + 1
    return det

// Cholesky Decomposition: A = L * L^T (symmetric positive definite)
fn mat_cholesky(&a: Matrix) -> Matrix:
    n := a.rows
    l := mat_zeros(n, n)
    let mut i: int = 0
    while i < n:
        let mut j: int = 0
        while j <= i:
            let mut sum: float = 0.0
            let mut k: int = 0
            while k < j:
                sum = sum + l.data[i * n + k] * l.data[j * n + k]
                k = k + 1
            if i == j:
                val := a.data[i * n + i] - sum
                if val > 0.0: l.data[i * n + j] = fmath_sqrt(val)
                else: l.data[i * n + j] = 0.0
            else:
                if fmath_fabs(l.data[j * n + j]) > 0.00000000000001:
                    l.data[i * n + j] = (a.data[i * n + j] - sum) / l.data[j * n + j]
            j = j + 1
        i = i + 1
    return l

// Modified Gram-Schmidt QR Decomposition: A = Q * R
fn mat_qr(&a: Matrix, &q_out: Matrix, &r_out: Matrix):
    m := a.rows
    n := a.cols
    q := mat_zeros(m, n)
    r := mat_zeros(n, n)
    let mut j: int = 0
    while j < n:
        let mut i: int = 0
        while i < m:
            q.data[i * n + j] = a.data[i * n + j]
            i = i + 1
        let mut k: int = 0
        while k < j:
            let mut dot: float = 0.0
            i = 0
            while i < m:
                dot = dot + q.data[i * n + k] * q.data[i * n + j]
                i = i + 1
            r.data[k * n + j] = dot
            i = 0
            while i < m:
                q.data[i * n + j] = q.data[i * n + j] - dot * q.data[i * n + k]
                i = i + 1
            k = k + 1
        let mut nrm: float = 0.0
        i = 0
        while i < m:
            v := q.data[i * n + j]
            nrm = nrm + v * v
            i = i + 1
        nrm = fmath_sqrt(nrm)
        r.data[j * n + j] = nrm
        if nrm > 0.00000000000001:
            i = 0
            while i < m:
                q.data[i * n + j] = q.data[i * n + j] / nrm
                i = i + 1
        j = j + 1
    q_out.rows = q.rows
    q_out.cols = q.cols
    q_out.data = q.data
    r_out.rows = r.rows
    r_out.cols = r.cols
    r_out.data = r.data

// Symmetric Jacobi Eigenvalue Solver -> returns eigenvalues vector & V eigenvectors
fn mat_eigen_sym_jacobi(&a_in: Matrix, &v_out: Matrix) -> vector[float]:
    n := a_in.rows
    a := mat_clone(a_in)
    v := mat_eye(n)
    let mut sweep: int = 0
    while sweep < 40:
        let mut changed: int = 0
        let mut p: int = 0
        while p < n - 1:
            let mut q: int = p + 1
            while q < n:
                apq := a.data[p * n + q]
                if fmath_fabs(apq) > 0.000000000001:
                    changed = 1
                    app := a.data[p * n + p]
                    aqq := a.data[q * n + q]
                    tau := (aqq - app) / (2.0 * apq)
                    let mut t: float = 1.0 / (fmath_fabs(tau) + fmath_sqrt(1.0 + tau * tau))
                    if tau < 0.0: t = 0.0 - t
                    c := 1.0 / fmath_sqrt(1.0 + t * t)
                    s := t * c
                    a.data[p * n + p] = app - t * apq
                    a.data[q * n + q] = aqq + t * apq
                    a.data[p * n + q] = 0.0
                    a.data[q * n + p] = 0.0
                    let mut r: int = 0
                    while r < n:
                        if r != p and r != q:
                            arp := a.data[r * n + p]
                            arq := a.data[r * n + q]
                            nrp := c * arp - s * arq
                            nrq := s * arp + c * arq
                            a.data[r * n + p] = nrp
                            a.data[p * n + r] = nrp
                            a.data[r * n + q] = nrq
                            a.data[q * n + r] = nrq
                        vrp := v.data[r * n + p]
                        vrq := v.data[r * n + q]
                        v.data[r * n + p] = c * vrp - s * vrq
                        v.data[r * n + q] = s * vrp + c * vrq
                        r = r + 1
                q = q + 1
            p = p + 1
        if changed == 0:
            break
        sweep = sweep + 1
    let evals: vector[float] = []
    let mut i: int = 0
    while i < n:
        evals.push(a.data[i * n + i])
        i = i + 1
    v_out.rows = v.rows
    v_out.cols = v.cols
    v_out.data = v.data
    return evals

// One-Sided Jacobi SVD: A (m x n, m >= n) = U * diag(S) * V^T
fn mat_svd(&a_in: Matrix, &u_out: Matrix, &s_out: vector[float], &v_out: Matrix):
    m := a_in.rows
    n := a_in.cols
    u := mat_clone(a_in)
    v := mat_eye(n)
    let mut sweep: int = 0
    while sweep < 32:
        let mut converged: int = 1
        let mut p: int = 0
        while p < n - 1:
            let mut q: int = p + 1
            while q < n:
                let mut alpha: float = 0.0
                let mut beta: float = 0.0
                let mut gamma: float = 0.0
                let mut r: int = 0
                while r < m:
                    up := u.data[r * n + p]
                    uq := u.data[r * n + q]
                    alpha = alpha + up * up
                    beta = beta + uq * uq
                    gamma = gamma + up * uq
                    r = r + 1
                if fmath_fabs(gamma) > 0.000000000001 * fmath_sqrt(alpha * beta + 0.0000000000000001):
                    converged = 0
                    zeta := (beta - alpha) / (2.0 * gamma)
                    let mut t: float = 1.0 / (fmath_fabs(zeta) + fmath_sqrt(1.0 + zeta * zeta))
                    if zeta < 0.0: t = 0.0 - t
                    c := 1.0 / fmath_sqrt(1.0 + t * t)
                    s := t * c
                    r = 0
                    while r < m:
                        up := u.data[r * n + p]
                        uq := u.data[r * n + q]
                        u.data[r * n + p] = c * up - s * uq
                        u.data[r * n + q] = s * up + c * uq
                        r = r + 1
                    r = 0
                    while r < n:
                        vp := v.data[r * n + p]
                        vq := v.data[r * n + q]
                        v.data[r * n + p] = c * vp - s * vq
                        v.data[r * n + q] = s * vp + c * vq
                        r = r + 1
                q = q + 1
            p = p + 1
        if converged == 1:
            break
        sweep = sweep + 1
    let sv: vector[float] = []
    let mut j: int = 0
    while j < n:
        let mut nrm2: float = 0.0
        let mut r: int = 0
        while r < m:
            val := u.data[r * n + j]
            nrm2 = nrm2 + val * val
            r = r + 1
        sigma := fmath_sqrt(nrm2)
        sv.push(sigma)
        if sigma > 0.00000000000001:
            r = 0
            while r < m:
                u.data[r * n + j] = u.data[r * n + j] / sigma
                r = r + 1
        j = j + 1
    u_out.rows = u.rows
    u_out.cols = u.cols
    u_out.data = u.data
    while len(s_out) > 0:
        s_out.pop()
    let mut si: int = 0
    while si < len(sv):
        s_out.push(sv[si])
        si = si + 1
    v_out.rows = v.rows
    v_out.cols = v.cols
    v_out.data = v.data

// ----------------------------------------------------------------------------
// CSR Sparse Matrix + Conjugate Gradient SPD Solver
// ----------------------------------------------------------------------------

model SparseCsr:
    rows: int
    cols: int
    row_ptr: vector[int]
    col_idx: vector[int]
    vals: vector[float]

fn csr_from_dense(&a: Matrix) -> SparseCsr:
    let rp: vector[int] = [0]
    let ci: vector[int] = []
    let vs: vector[float] = []
    let mut i: int = 0
    while i < a.rows:
        let mut j: int = 0
        while j < a.cols:
            v := a.data[i * a.cols + j]
            if fmath_fabs(v) > 0.000000000000001:
                ci.push(j)
                vs.push(v)
            j = j + 1
        rp.push(len(ci))
        i = i + 1
    return SparseCsr(rows=a.rows, cols=a.cols, row_ptr=rp, col_idx=ci, vals=vs)

fn csr_matvec(&a: SparseCsr, &x: vector[float]) -> vector[float]:
    let y: vector[float] = []
    let mut i: int = 0
    while i < a.rows:
        let mut acc: float = 0.0
        let mut k: int = a.row_ptr[i]
        kend := a.row_ptr[i + 1]
        while k < kend:
            acc = acc + a.vals[k] * x[a.col_idx[k]]
            k = k + 1
        y.push(acc)
        i = i + 1
    return y

fn csr_cg_solve(&a: SparseCsr, &b: vector[float], max_iter: int = 200, tol: float = 0.0000000001) -> vector[float]:
    n := a.rows
    let x: vector[float] = []
    let r: vector[float] = []
    let p: vector[float] = []
    let mut i: int = 0
    while i < n:
        x.push(0.0)
        r.push(b[i])
        p.push(b[i])
        i = i + 1
    let mut rsold: float = 0.0
    i = 0
    while i < n:
        rsold = rsold + r[i] * r[i]
        i = i + 1
    let mut it: int = 0
    while it < max_iter:
        if rsold < tol * tol:
            break
        ap := csr_matvec(a, p)
        let mut pap: float = 0.0
        i = 0
        while i < n:
            pap = pap + p[i] * ap[i]
            i = i + 1
        if fmath_fabs(pap) < 0.000000000000001:
            break
        alpha := rsold / pap
        let mut rsnew: float = 0.0
        i = 0
        while i < n:
            x[i] = x[i] + alpha * p[i]
            r[i] = r[i] - alpha * ap[i]
            rsnew = rsnew + r[i] * r[i]
            i = i + 1
        beta := rsnew / rsold
        i = 0
        while i < n:
            p[i] = r[i] + beta * p[i]
            i = i + 1
        rsold = rsnew
        it = it + 1
    return x

// Simplex LP Solver: maximize c^T x subject to A x <= b, b >= 0, x >= 0
fn lp_simplex_max(&a_in: Matrix, &b_in: vector[float], &c_in: vector[float], &x_out: vector[float]) -> float:
    m := a_in.rows
    n := a_in.cols
    w := n + m + 1
    tab := mat_zeros(m + 1, w)
    let mut i: int = 0
    while i < m:
        let mut j: int = 0
        while j < n:
            tab.data[i * w + j] = a_in.data[i * n + j]
            j = j + 1
        tab.data[i * w + (n + i)] = 1.0
        tab.data[i * w + (w - 1)] = b_in[i]
        i = i + 1
    let mut j: int = 0
    while j < n:
        tab.data[m * w + j] = 0.0 - c_in[j]
        j = j + 1
    let basis: vector[int] = []
    i = 0
    while i < m:
        basis.push(n + i)
        i = i + 1
    let mut iter: int = 0
    while iter < 500:
        let mut piv_c: int = -1
        let mut min_c: float = -0.0000000001
        j = 0
        while j < w - 1:
            v := tab.data[m * w + j]
            if v < min_c:
                min_c = v
                piv_c = j
            j = j + 1
        if piv_c == -1:
            break
        let mut piv_r: int = -1
        let mut min_ratio: float = 1000000000000000000.0
        i = 0
        while i < m:
            aij := tab.data[i * w + piv_c]
            if aij > 0.0000000001:
                ratio := tab.data[i * w + (w - 1)] / aij
                if ratio < min_ratio:
                    min_ratio = ratio
                    piv_r = i
            i = i + 1
        if piv_r == -1:
            break
        basis[piv_r] = piv_c
        piv_v := tab.data[piv_r * w + piv_c]
        j = 0
        while j < w:
            tab.data[piv_r * w + j] = tab.data[piv_r * w + j] / piv_v
            j = j + 1
        i = 0
        while i <= m:
            if i != piv_r:
                fac := tab.data[i * w + piv_c]
                if fmath_fabs(fac) > 0.000000000000001:
                    j = 0
                    while j < w:
                        tab.data[i * w + j] = tab.data[i * w + j] - fac * tab.data[piv_r * w + j]
                        j = j + 1
            i = i + 1
        iter = iter + 1
    let xo: vector[float] = []
    j = 0
    while j < n:
        xo.push(0.0)
        j = j + 1
    i = 0
    while i < m:
        bcol := basis[i]
        if bcol < n:
            xo[bcol] = tab.data[i * w + (w - 1)]
        i = i + 1
    while len(x_out) > 0:
        x_out.pop()
    j = 0
    while j < n:
        x_out.push(xo[j])
        j = j + 1
    return tab.data[m * w + (w - 1)]

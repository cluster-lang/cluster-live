// ============================================================================
// Cluster Standard Library: Conflict-Free Replicated Data Types (std/crdt.cl)
// Pure Cluster state-based CvRDTs with verified commutative/associative merges:
//   - GCounter, PNCounter, LWWRegister, ORSet (Add-Wins Observed-Remove Set),
//     RGA (Replicated Growable Array collaborative sequence CRDT).
// Works on --llvm, cl run (cl-il), and --static-pure.
// ============================================================================

// 1. GCounter (Grow-Only Counter)
model GCounter:
    n_replicas: int
    counts: vector[int]

fn gcounter_new(n_replicas: int) -> GCounter:
    let c: vector[int] = []
    let mut i: int = 0
    while i < n_replicas:
        c.push(0)
        i = i + 1
    return GCounter(n_replicas=n_replicas, counts=c)

fn gcounter_inc(&g: GCounter, replica: int, delta: int = 1):
    if delta > 0 and replica >= 0 and replica < g.n_replicas:
        g.counts[replica] = g.counts[replica] + delta

fn gcounter_value(&g: GCounter) -> int:
    let mut s: int = 0
    let mut i: int = 0
    while i < g.n_replicas:
        s = s + g.counts[i]
        i = i + 1
    return s

fn gcounter_merge(&a: GCounter, &b: GCounter) -> GCounter:
    let n: int = a.n_replicas
    let c: vector[int] = []
    let mut i: int = 0
    while i < n:
        va := a.counts[i]
        vb := b.counts[i]
        if vb > va:
            c.push(vb)
        else:
            c.push(va)
        i = i + 1
    return GCounter(n_replicas=n, counts=c)

// 2. PNCounter (Positive-Negative Counter)
model PNCounter:
    pos: GCounter
    neg: GCounter

fn pncounter_new(n_replicas: int) -> PNCounter:
    return PNCounter(pos=gcounter_new(n_replicas), neg=gcounter_new(n_replicas))

fn pncounter_inc(&c: PNCounter, replica: int, delta: int = 1):
    gcounter_inc(c.pos, replica, delta)

fn pncounter_dec(&c: PNCounter, replica: int, delta: int = 1):
    gcounter_inc(c.neg, replica, delta)

fn pncounter_value(&c: PNCounter) -> int:
    return gcounter_value(c.pos) - gcounter_value(c.neg)

fn pncounter_merge(&a: PNCounter, &b: PNCounter) -> PNCounter:
    return PNCounter(pos=gcounter_merge(a.pos, b.pos), neg=gcounter_merge(a.neg, b.neg))

// 3. LWWRegister (Last-Write-Wins Register with deterministic tie-breaker)
model LWWRegister:
    val: string
    ts: int
    replica_id: int

fn lww_new(replica_id: int, init_val: string = "") -> LWWRegister:
    return LWWRegister(val=init_val, ts=0, replica_id=replica_id)

fn lww_set(&r: LWWRegister, v: string, ts: int):
    if ts > r.ts:
        r.val = v
        r.ts = ts

fn lww_get(&r: LWWRegister) -> string:
    return r.val

fn lww_merge(&a: LWWRegister, &b: LWWRegister) -> LWWRegister:
    if a.ts > b.ts:
        return LWWRegister(val=a.val, ts=a.ts, replica_id=a.replica_id)
    if b.ts > a.ts:
        return LWWRegister(val=b.val, ts=b.ts, replica_id=b.replica_id)
    if a.replica_id > b.replica_id:
        return LWWRegister(val=a.val, ts=a.ts, replica_id=a.replica_id)
    if b.replica_id > a.replica_id:
        return LWWRegister(val=b.val, ts=b.ts, replica_id=b.replica_id)
    if a.val >= b.val:
        return LWWRegister(val=a.val, ts=a.ts, replica_id=a.replica_id)
    return LWWRegister(val=b.val, ts=b.ts, replica_id=b.replica_id)

// 4. ORSet (Add-Wins Observed-Remove Set using unique replica:seq dots)
model ORSet:
    replica_id: int
    clock: int
    act_elems: vector[string]
    act_dots: vector[string]
    tomb_dots: vector[string]

fn orset_new(replica_id: int) -> ORSet:
    let ae: vector[string] = []
    let ad: vector[string] = []
    let td: vector[string] = []
    return ORSet(replica_id=replica_id, clock=0, act_elems=ae, act_dots=ad, tomb_dots=td)

fn _orset_has_dot(&dots: vector[string], dot: string) -> int:
    let mut i: int = 0
    while i < len(dots):
        if dots[i] == dot:
            return 1
        i = i + 1
    return 0

fn orset_add(&s: ORSet, elem: string):
    s.clock = s.clock + 1
    dot := str(s.replica_id) + ":" + str(s.clock)
    s.act_elems.push(elem)
    s.act_dots.push(dot)

fn orset_remove(&s: ORSet, elem: string):
    let ne: vector[string] = []
    let nd: vector[string] = []
    let mut i: int = 0
    while i < len(s.act_elems):
        if s.act_elems[i] == elem:
            if _orset_has_dot(s.tomb_dots, s.act_dots[i]) == 0:
                s.tomb_dots.push(s.act_dots[i])
        else:
            ne.push(s.act_elems[i])
            nd.push(s.act_dots[i])
        i = i + 1
    s.act_elems = ne
    s.act_dots = nd

fn orset_contains(&s: ORSet, elem: string) -> int:
    let mut i: int = 0
    while i < len(s.act_elems):
        if s.act_elems[i] == elem and _orset_has_dot(s.tomb_dots, s.act_dots[i]) == 0:
            return 1
        i = i + 1
    return 0

fn orset_elements(&s: ORSet) -> vector[string]:
    let res: vector[string] = []
    let mut i: int = 0
    while i < len(s.act_elems):
        e := s.act_elems[i]
        if _orset_has_dot(s.tomb_dots, s.act_dots[i]) == 0:
            if _orset_has_dot(res, e) == 0:
                res.push(e)
        i = i + 1
    // Deterministic lexicographic sort so equal states produce identical vectors
    let mut a: int = 0
    while a < len(res):
        let mut b: int = a + 1
        while b < len(res):
            if res[b] < res[a]:
                tmp := res[a]
                res[a] = res[b]
                res[b] = tmp
            b = b + 1
        a = a + 1
    return res

fn orset_merge(&a: ORSet, &b: ORSet) -> ORSet:
    let td: vector[string] = []
    let mut i: int = 0
    while i < len(a.tomb_dots):
        if _orset_has_dot(td, a.tomb_dots[i]) == 0:
            td.push(a.tomb_dots[i])
        i = i + 1
    i = 0
    while i < len(b.tomb_dots):
        if _orset_has_dot(td, b.tomb_dots[i]) == 0:
            td.push(b.tomb_dots[i])
        i = i + 1
    let ae: vector[string] = []
    let ad: vector[string] = []
    i = 0
    while i < len(a.act_dots):
        d := a.act_dots[i]
        if _orset_has_dot(td, d) == 0 and _orset_has_dot(ad, d) == 0:
            ae.push(a.act_elems[i])
            ad.push(d)
        i = i + 1
    i = 0
    while i < len(b.act_dots):
        d := b.act_dots[i]
        if _orset_has_dot(td, d) == 0 and _orset_has_dot(ad, d) == 0:
            ae.push(b.act_elems[i])
            ad.push(d)
        i = i + 1
    // Canonical order by dot so merge(A, B) produces identical internal vectors to merge(B, A)
    let mut x: int = 0
    while x < len(ad):
        let mut y: int = x + 1
        while y < len(ad):
            if ad[y] < ad[x]:
                dt := ad[x]; ad[x] = ad[y]; ad[y] = dt
                et := ae[x]; ae[x] = ae[y]; ae[y] = et
            y = y + 1
        x = x + 1
    let mut mx_clk: int = a.clock
    if b.clock > mx_clk:
        mx_clk = b.clock
    return ORSet(replica_id=a.replica_id, clock=mx_clk, act_elems=ae, act_dots=ad, tomb_dots=td)

// 5. RGA (Replicated Growable Array for collaborative sequence / text CRDT)
// Nodes stored in linear tree-preordered order after root sentinel id=(0,0):
// ID packed cleanly as: ts * 1000000 + replica_id (unique per replica, totally ordered)

model RGA:
    replica_id: int
    lamport: int
    ids: vector[int]
    after_ids: vector[int]
    chars: vector[string]
    deleted: vector[int]

fn rga_new(replica_id: int) -> RGA:
    let ids: vector[int] = [0]
    let aids: vector[int] = [-1]
    let ch: vector[string] = [""]
    let del: vector[int] = [1]
    return RGA(replica_id=replica_id, lamport=0, ids=ids, after_ids=aids, chars=ch, deleted=del)

fn _rga_find_idx(&r: RGA, nid: int) -> int:
    let mut i: int = 0
    while i < len(r.ids):
        if r.ids[i] == nid:
            return i
        i = i + 1
    return -1

fn _rga_integrate(&r: RGA, nid: int, after_id: int, ch: string, is_del: int):
    existing := _rga_find_idx(r, nid)
    if existing != -1:
        if is_del == 1:
            r.deleted[existing] = 1
        return
    p_idx := _rga_find_idx(r, after_id)
    if p_idx < 0:
        return
    // Scan right past higher-ID siblings (descending ID tie-break at same parent)
    let mut pos: int = p_idx + 1
    while pos < len(r.ids):
        if r.after_ids[pos] == after_id:
            if r.ids[pos] > nid:
                // Skip this sibling AND its entire subtree (elements inserted after r.ids[pos] or descendants)
                sub_id := r.ids[pos]
                pos = pos + 1
                while pos < len(r.ids):
                    // Inside subtree if after_id >= sub_id? Actually in RGA DFS preorder, any descendant was placed after its parent; check parent chain
                    let mut pchk: int = _rga_find_idx(r, r.after_ids[pos])
                    let mut inside: int = 0
                    while pchk > p_idx:
                        if r.ids[pchk] == sub_id:
                            inside = 1
                            break
                        pchk = _rga_find_idx(r, r.after_ids[pchk])
                    if inside == 1:
                        pos = pos + 1
                    else:
                        break
            else:
                break
        else:
            break
    // Insert at `pos`
    r.ids.push(0)
    r.after_ids.push(0)
    r.chars.push("")
    r.deleted.push(0)
    let mut j: int = len(r.ids) - 1
    while j > pos:
        r.ids[j] = r.ids[j - 1]
        r.after_ids[j] = r.after_ids[j - 1]
        r.chars[j] = r.chars[j - 1]
        r.deleted[j] = r.deleted[j - 1]
        j = j - 1
    r.ids[pos] = nid
    r.after_ids[pos] = after_id
    r.chars[pos] = ch
    r.deleted[pos] = is_del

fn rga_insert(&r: RGA, visible_pos: int, ch: string):
    let mut v: int = 0
    let mut after_id: int = 0
    let mut i: int = 1
    while i < len(r.ids):
        if r.deleted[i] == 0:
            if v == visible_pos:
                break
            after_id = r.ids[i]
            v = v + 1
        i = i + 1
    r.lamport = r.lamport + 1
    nid := r.lamport * 1000000 + r.replica_id
    _rga_integrate(r, nid, after_id, ch, 0)

fn rga_insert_text(&r: RGA, visible_pos: int, text: string):
    let mut i: int = 0
    n := string_length(text)
    while i < n:
        rga_insert(r, visible_pos + i, chr(byte_at(text, i)))
        i = i + 1

fn rga_delete(&r: RGA, visible_pos: int):
    let mut v: int = 0
    let mut i: int = 1
    while i < len(r.ids):
        if r.deleted[i] == 0:
            if v == visible_pos:
                r.deleted[i] = 1
                return
            v = v + 1
        i = i + 1

fn rga_to_string(&r: RGA) -> string:
    let mut s: string = ""
    let mut i: int = 1
    while i < len(r.ids):
        if r.deleted[i] == 0:
            s = s + r.chars[i]
        i = i + 1
    return s

fn rga_merge(&a: RGA, &b: RGA) -> RGA:
    let mut mx_lam: int = a.lamport
    if b.lamport > mx_lam:
        mx_lam = b.lamport
    out := rga_new(a.replica_id)
    out.lamport = mx_lam
    // Collect all nodes from A and B sorted by causal/topological order (after_id already exists when iterating parents first, wait: repeat passes until all integrated!)
    let mut remaining_a: int = len(a.ids) - 1
    let mut remaining_b: int = len(b.ids) - 1
    let mut guard: int = len(a.ids) + len(b.ids) + 4
    while (remaining_a > 0 or remaining_b > 0) and guard > 0:
        remaining_a = 0
        let mut i: int = 1
        while i < len(a.ids):
            if _rga_find_idx(out, a.after_ids[i]) != -1:
                _rga_integrate(out, a.ids[i], a.after_ids[i], a.chars[i], a.deleted[i])
            else:
                remaining_a = remaining_a + 1
            i = i + 1
        remaining_b = 0
        i = 1
        while i < len(b.ids):
            if _rga_find_idx(out, b.after_ids[i]) != -1:
                _rga_integrate(out, b.ids[i], b.after_ids[i], b.chars[i], b.deleted[i])
            else:
                remaining_b = remaining_b + 1
            i = i + 1
        guard = guard - 1
    return out

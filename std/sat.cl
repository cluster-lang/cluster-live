// Cluster Standard Library: CDCL SAT Solver & Logic Unification Engine (std/sat.cl)
// Pure Cluster (zero libc): Boolean SAT with Unit Propagation, 1-UIP Conflict Learning,
// Non-Chronological Backjumping, VSIDS activity heuristic, + First-Order Term Unification.

// ----------------------------------------------------------------------------
// 1. CDCL SAT Solver (1-indexed signed literals: x_i > 0, -x_i < 0)
// ----------------------------------------------------------------------------

model SatSolver:
    n_vars: int
    clauses: vector[vector[int]]
    assign: vector[int]       // 0=unassigned, 1=true, -1=false
    level: vector[int]
    reason: vector[int]       // clause index or -1 if decision
    trail: vector[int]
    trail_lim: vector[int]
    activity: vector[float]
    var_inc: float := 1.0
    n_orig: int := 0

fn sat_new(n_vars: int) -> SatSolver:
    let assign: vector[int] = []
    let level: vector[int] = []
    let reason: vector[int] = []
    let activity: vector[float] = []
    let mut i: int = 0
    while i <= n_vars:
        assign.push(0)
        level.push(0)
        reason.push(-1)
        activity.push(0.0)
        i = i + 1
    return SatSolver(n_vars=n_vars, assign=assign, level=level, reason=reason, activity=activity, var_inc=1.0, n_orig=0)

fn sat_add_clause(&s: SatSolver, &lits: vector[int]):
    let c: vector[int] = []
    let mut i: int = 0
    while i < len(lits):
        c.push(lits[i])
        i = i + 1
    s.clauses.push(c)
    s.n_orig = len(s.clauses)

fn _sat_lit_val(&s: SatSolver, lit: int) -> int:
    let mut v: int = lit
    let mut want: int = 1
    if v < 0:
        v = 0 - v
        want = -1
    a := s.assign[v]
    if a == 0: return 0
    if a == want: return 1
    return -1

fn _sat_assign(&s: SatSolver, lit: int, lvl: int, rsn: int):
    let mut v: int = lit
    let mut val: int = 1
    if v < 0:
        v = 0 - v
        val = -1
    s.assign[v] = val
    s.level[v] = lvl
    s.reason[v] = rsn
    s.trail.push(lit)

fn _sat_cancel_until(&s: SatSolver, target_lvl: int):
    while len(s.trail_lim) > target_lvl:
        lim := s.trail_lim.pop()
        while len(s.trail) > lim:
            lit := s.trail.pop()
            let mut v: int = lit
            if v < 0: v = 0 - v
            s.assign[v] = 0
            s.reason[v] = -1
            s.level[v] = 0

fn _sat_propagate(&s: SatSolver, cur_lvl: int) -> int:
    // Propagate unit clauses; return conflict clause index or -1 if no conflict
    let mut changed: int = 1
    while changed == 1:
        changed = 0
        let mut ci: int = 0
        nc := len(s.clauses)
        while ci < nc:
            cl := s.clauses[ci]
            let mut sat_flag: int = 0
            let mut n_un: int = 0
            let mut un_lit: int = 0
            let mut li: int = 0
            while li < len(cl):
                lv := _sat_lit_val(s, cl[li])
                if lv == 1:
                    sat_flag = 1
                    break
                if lv == 0:
                    n_un = n_un + 1
                    un_lit = cl[li]
                li = li + 1
            if sat_flag == 0:
                if n_un == 0:
                    return ci
                if n_un == 1:
                    _sat_assign(s, un_lit, cur_lvl, ci)
                    changed = 1
            ci = ci + 1
    return -1

fn _sat_analyze(&s: SatSolver, conflict_ci: int, cur_lvl: int, &learnt: vector[int], &back_lvl: int):
    let seen: vector[int] = []
    let mut i: int = 0
    while i <= s.n_vars:
        seen.push(0)
        i = i + 1
    let mut c_idx: int = conflict_ci
    let mut counter: int = 0
    let mut p_lit: int = 0
    let mut ti: int = len(s.trail) - 1
    learnt.push(0) // reserve slot 0 for asserting literal
    while 1 == 1:
        cl := s.clauses[c_idx]
        let mut li: int = 0
        while li < len(cl):
            q := cl[li]
            let mut qv: int = q
            if qv < 0: qv = 0 - qv
            if seen[qv] == 0 and s.level[qv] > 0:
                seen[qv] = 1
                s.activity[qv] = s.activity[qv] + s.var_inc
                if s.level[qv] >= cur_lvl:
                    counter = counter + 1
                else:
                    learnt.push(q)
            li = li + 1
        while ti >= 0:
            tl := s.trail[ti]
            let mut tv: int = tl
            if tv < 0: tv = 0 - tv
            ti = ti - 1
            if seen[tv] == 1:
                p_lit = tl
                break
        let mut pv: int = p_lit
        if pv < 0: pv = 0 - pv
        c_idx = s.reason[pv]
        counter = counter - 1
        if counter <= 0 or c_idx < 0:
            break
    learnt[0] = 0 - p_lit
    // Compute backtrack level = max level among learnt[1..]
    let mut ml: int = 0
    i = 1
    while i < len(learnt):
        let mut lv_v: int = learnt[i]
        if lv_v < 0: lv_v = 0 - lv_v
        if s.level[lv_v] > ml:
            ml = s.level[lv_v]
        i = i + 1
    back_lvl = ml
    s.var_inc = s.var_inc * 1.05

fn sat_solve(&s: SatSolver) -> int:
    let mut cur_lvl: int = 0
    let mut iters: int = 0
    while iters < 200000:
        iters = iters + 1
        confl := _sat_propagate(s, cur_lvl)
        if confl >= 0:
            if cur_lvl == 0:
                return 0
            let learnt: vector[int] = []
            let mut back_lvl: int = 0
            _sat_analyze(s, confl, cur_lvl, learnt, back_lvl)
            _sat_cancel_until(s, back_lvl)
            cur_lvl = back_lvl
            new_ci := len(s.clauses)
            s.clauses.push(learnt)
            _sat_assign(s, learnt[0], cur_lvl, new_ci)
        else:
            // Pick unassigned variable with highest VSIDS activity
            let mut best_v: int = -1
            let mut best_act: float = -1.0
            let mut v: int = 1
            while v <= s.n_vars:
                if s.assign[v] == 0 and s.activity[v] > best_act:
                    best_act = s.activity[v]
                    best_v = v
                v = v + 1
            if best_v == -1:
                return 1
            cur_lvl = cur_lvl + 1
            s.trail_lim.push(len(s.trail))
            _sat_assign(s, best_v, cur_lvl, -1)
    return 0

fn sat_model_val(&s: SatSolver, v: int) -> int:
    if v < 1 or v > s.n_vars: return 0
    if s.assign[v] == 1: return 1
    return 0

// ----------------------------------------------------------------------------
// 2. First-Order Logic Term Unification (Robinson's Algorithm + Occurs Check)
// ----------------------------------------------------------------------------

model LogicEnv:
    kind: vector[int]         // 0=VAR, 1=CONST, 2=APP
    name: vector[string]
    args: vector[vector[int]]
    binds: dict[int, int]

fn logic_env_new() -> LogicEnv:
    return LogicEnv()

fn logic_var(&e: LogicEnv, nm: string) -> int:
    id := len(e.kind)
    e.kind.push(0)
    e.name.push(nm)
    let a: vector[int] = []
    e.args.push(a)
    return id

fn logic_const(&e: LogicEnv, nm: string) -> int:
    id := len(e.kind)
    e.kind.push(1)
    e.name.push(nm)
    let a: vector[int] = []
    e.args.push(a)
    return id

fn logic_app(&e: LogicEnv, fname: string, &sub: vector[int]) -> int:
    id := len(e.kind)
    e.kind.push(2)
    e.name.push(fname)
    let a: vector[int] = []
    let mut i: int = 0
    while i < len(sub):
        a.push(sub[i])
        i = i + 1
    e.args.push(a)
    return id

fn logic_resolve(&e: LogicEnv, tid: int) -> int:
    let mut cur: int = tid
    while cur >= 0 and cur < len(e.kind) and e.kind[cur] == 0 and e.binds.has(cur) == 1:
        cur = e.binds[cur]
    return cur

fn _logic_occurs(&e: LogicEnv, v: int, term: int) -> int:
    t := logic_resolve(e, term)
    if t == v: return 1
    if e.kind[t] == 2:
        al := e.args[t]
        let mut i: int = 0
        while i < len(al):
            if _logic_occurs(e, v, al[i]) == 1:
                return 1
            i = i + 1
    return 0

fn logic_unify(&e: LogicEnv, t1_in: int, t2_in: int) -> int:
    t1 := logic_resolve(e, t1_in)
    t2 := logic_resolve(e, t2_in)
    if t1 == t2:
        return 1
    if e.kind[t1] == 0:
        if _logic_occurs(e, t1, t2) == 1:
            return 0
        e.binds[t1] = t2
        return 1
    if e.kind[t2] == 0:
        if _logic_occurs(e, t2, t1) == 1:
            return 0
        e.binds[t2] = t1
        return 1
    if e.kind[t1] == 1 and e.kind[t2] == 1:
        if e.name[t1] == e.name[t2]: return 1
        return 0
    if e.kind[t1] == 2 and e.kind[t2] == 2:
        if e.name[t1] != e.name[t2]: return 0
        a1 := e.args[t1]
        a2 := e.args[t2]
        if len(a1) != len(a2): return 0
        let mut i: int = 0
        while i < len(a1):
            if logic_unify(e, a1[i], a2[i]) == 0:
                return 0
            i = i + 1
        return 1
    return 0

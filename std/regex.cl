// Cluster Standard Library: Pure-Cluster Thompson-NFA Regex Engine (std/regex.cl)
// Zero external regex libraries & zero catastrophic backtracking (O(N * M)).
// Supports: literals, ., ^, $, |, *, +, ?, (...), escapes (\d, \w, \s, \\), classes [a-zA-Z0-9_], [^...].

model RegexOp:
    kind: int := 0       // 0=LIT, 1=ANY, 2=CLASS, 3=SPLIT, 4=JMP, 5=MATCH, 6=ANCHOR_START, 7=ANCHOR_END, 8=NEG_CLASS
    ch: int := 0
    text: string := ""
    out1: int := -1
    out2: int := -1

model Regex:
    ops: vector[RegexOp]
    start: int := 0
    ok: int := 1
    err: string := ""

model RegexMatch:
    matched: int := 0
    start: int := -1
    end_pos: int := -1
    text: string := ""

fn _rx_add_op(&rx: Regex, kind: int, ch: int, txt: string, o1: int, o2: int) -> int:
    list_push(rx.ops, RegexOp(kind=kind, ch=ch, text=txt, out1=o1, out2=o2))
    return list_size(rx.ops) - 1

fn _rx_patch(&rx: Regex, &patches: vector[int], target: int):
    i := 0
    while i < list_size(patches):
        packed := patches[(i)]
        idx := packed >> 1
        slot := packed & 1
        op := rx.ops[(idx)]
        if slot == 0:
            op.out1 = target
        else:
            op.out2 = target
        rx.ops[(idx)] = op
        i = i + 1

// Recursive-descent parser building NFA fragments: returns [entry, patch_ids...] in frag vector
fn _rx_set_vec(&dst: vector[int], v: int):
    while list_size(dst) > 0:
        list_pop(dst)
    list_push(dst, v)

fn _rx_copy_vec(&dst: vector[int], &src: vector[int]):
    while list_size(dst) > 0:
        list_pop(dst)
    i := 0
    while i < list_size(src):
        list_push(dst, src[(i)])
        i = i + 1

fn _rx_compile_atom(&rx: Regex, pat: string, n: int, &pos: vector[int], &out_entry: vector[int], &out_patches: vector[int]) -> int:
    p := pos[(0)]
    if p >= n:
        return 0
    b := byte_at(pat, p) & 255
    if b == 41 or b == 124:
        return 0
    if b == 40:
        pos[(0)] = p + 1
        sub_e := vector[int]()
        list_push(sub_e, -1)
        sub_p := vector[int]()
        _rx_compile_alt(rx, pat, n, pos, sub_e, sub_p)
        if pos[(0)] < n and (byte_at(pat, pos[(0)]) & 255) == 41:
            pos[(0)] = pos[(0)] + 1
        out_entry[(0)] = sub_e[(0)]
        _rx_copy_vec(out_patches, sub_p)
        return 1
    if b == 91:
        pos[(0)] = p + 1
        is_neg := 0
        if pos[(0)] < n and (byte_at(pat, pos[(0)]) & 255) == 94:
            is_neg = 1
            pos[(0)] = pos[(0)] + 1
        chars := ""
        while pos[(0)] < n and (byte_at(pat, pos[(0)]) & 255) != 93:
            c1 := byte_at(pat, pos[(0)]) & 255
            pos[(0)] = pos[(0)] + 1
            if c1 == 92 and pos[(0)] < n:
                esc := byte_at(pat, pos[(0)]) & 255
                pos[(0)] = pos[(0)] + 1
                if esc == 100:
                    d := 48
                    while d <= 57:
                        chars = chars + chr(d)
                        d = d + 1
                elif esc == 119:
                    d := 48
                    while d <= 57:
                        chars = chars + chr(d)
                        d = d + 1
                    d = 65
                    while d <= 90:
                        chars = chars + chr(d)
                        d = d + 1
                    d = 97
                    while d <= 122:
                        chars = chars + chr(d)
                        d = d + 1
                    chars = chars + "_"
                elif esc == 115:
                    chars = chars + " \t\n\r"
                else:
                    chars = chars + chr(esc)
            elif pos[(0)] + 1 < n and (byte_at(pat, pos[(0)]) & 255) == 45 and (byte_at(pat, pos[(0)] + 1) & 255) != 93:
                pos[(0)] = pos[(0)] + 1
                c2 := byte_at(pat, pos[(0)]) & 255
                pos[(0)] = pos[(0)] + 1
                rc := c1
                while rc <= c2:
                    chars = chars + chr(rc)
                    rc = rc + 1
            else:
                chars = chars + chr(c1)
        if pos[(0)] < n and (byte_at(pat, pos[(0)]) & 255) == 93:
            pos[(0)] = pos[(0)] + 1
        kind_c := 2
        if is_neg == 1:
            kind_c = 8
        idx_c := _rx_add_op(rx, kind_c, 0, chars, -1, -1)
        out_entry[(0)] = idx_c
        _rx_set_vec(out_patches, idx_c << 1)
        return 1
    if b == 46:
        pos[(0)] = p + 1
        idx_a := _rx_add_op(rx, 1, 0, "", -1, -1)
        out_entry[(0)] = idx_a
        _rx_set_vec(out_patches, idx_a << 1)
        return 1
    if b == 94:
        pos[(0)] = p + 1
        idx_s := _rx_add_op(rx, 6, 0, "", -1, -1)
        out_entry[(0)] = idx_s
        _rx_set_vec(out_patches, idx_s << 1)
        return 1
    if b == 36:
        pos[(0)] = p + 1
        idx_e := _rx_add_op(rx, 7, 0, "", -1, -1)
        out_entry[(0)] = idx_e
        _rx_set_vec(out_patches, idx_e << 1)
        return 1
    if b == 92 and p + 1 < n:
        pos[(0)] = p + 2
        ec := byte_at(pat, p + 1) & 255
        if ec == 100:
            idx_d := _rx_add_op(rx, 2, 0, "0123456789", -1, -1)
            out_entry[(0)] = idx_d
            _rx_set_vec(out_patches, idx_d << 1)
            return 1
        if ec == 115:
            idx_sp := _rx_add_op(rx, 2, 0, " \t\n\r", -1, -1)
            out_entry[(0)] = idx_sp
            _rx_set_vec(out_patches, idx_sp << 1)
            return 1
        if ec == 119:
            idx_w := _rx_add_op(rx, 2, 0, "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_", -1, -1)
            out_entry[(0)] = idx_w
            _rx_set_vec(out_patches, idx_w << 1)
            return 1
        idx_l := _rx_add_op(rx, 0, ec, "", -1, -1)
        out_entry[(0)] = idx_l
        _rx_set_vec(out_patches, idx_l << 1)
        return 1
    pos[(0)] = p + 1
    idx_lit := _rx_add_op(rx, 0, b, "", -1, -1)
    out_entry[(0)] = idx_lit
    _rx_set_vec(out_patches, idx_lit << 1)
    return 1

fn _rx_compile_piece(&rx: Regex, pat: string, n: int, &pos: vector[int], &out_entry: vector[int], &out_patches: vector[int]) -> int:
    if _rx_compile_atom(rx, pat, n, pos, out_entry, out_patches) == 0:
        return 0
    if pos[(0)] < n:
        q := byte_at(pat, pos[(0)]) & 255
        if q == 42:
            pos[(0)] = pos[(0)] + 1
            sp := _rx_add_op(rx, 3, 0, "", out_entry[(0)], -1)
            _rx_patch(rx, out_patches, sp)
            out_entry[(0)] = sp
            _rx_set_vec(out_patches, (sp << 1) | 1)
        elif q == 43:
            pos[(0)] = pos[(0)] + 1
            sp := _rx_add_op(rx, 3, 0, "", out_entry[(0)], -1)
            _rx_patch(rx, out_patches, sp)
            _rx_set_vec(out_patches, (sp << 1) | 1)
        elif q == 63:
            pos[(0)] = pos[(0)] + 1
            sp := _rx_add_op(rx, 3, 0, "", out_entry[(0)], -1)
            list_push(out_patches, (sp << 1) | 1)
            out_entry[(0)] = sp
    return 1

fn _rx_compile_seq(&rx: Regex, pat: string, n: int, &pos: vector[int], &out_entry: vector[int], &out_patches: vector[int]):
    has_any := 0
    cur_patches := vector[int]()
    first_entry := -1
    running := 1
    while running == 1:
        pe := vector[int]()
        list_push(pe, -1)
        pp := vector[int]()
        if _rx_compile_piece(rx, pat, n, pos, pe, pp) == 0:
            running = 0
        else:
            if has_any == 0:
                first_entry = pe[(0)]
                _rx_copy_vec(cur_patches, pp)
                has_any = 1
            else:
                _rx_patch(rx, cur_patches, pe[(0)])
                _rx_copy_vec(cur_patches, pp)
    if has_any == 0:
        j := _rx_add_op(rx, 4, 0, "", -1, -1)
        first_entry = j
        _rx_set_vec(cur_patches, j << 1)
    out_entry[(0)] = first_entry
    _rx_copy_vec(out_patches, cur_patches)

fn _rx_compile_alt(&rx: Regex, pat: string, n: int, &pos: vector[int], &out_entry: vector[int], &out_patches: vector[int]):
    le := vector[int]()
    list_push(le, -1)
    lp := vector[int]()
    _rx_compile_seq(rx, pat, n, pos, le, lp)
    cur_e := le[(0)]
    cur_p := vector[int]()
    _rx_copy_vec(cur_p, lp)
    while pos[(0)] < n and (byte_at(pat, pos[(0)]) & 255) == 124:
        pos[(0)] = pos[(0)] + 1
        re := vector[int]()
        list_push(re, -1)
        rp := vector[int]()
        _rx_compile_seq(rx, pat, n, pos, re, rp)
        sp := _rx_add_op(rx, 3, 0, "", cur_e, re[(0)])
        i := 0
        while i < list_size(rp):
            list_push(cur_p, rp[(i)])
            i = i + 1
        cur_e = sp
    out_entry[(0)] = cur_e
    _rx_copy_vec(out_patches, cur_p)

fn regex_compile(pat: string) -> Regex:
    rx := Regex()
    rx.ops = vector[RegexOp]()
    pos := [0]
    e := [-1]
    p := vector[int]()
    _rx_compile_alt(rx, pat, string_length(pat), pos, e, p)
    m := _rx_add_op(rx, 5, 0, "", -1, -1)
    _rx_patch(rx, p, m)
    rx.start = e[(0)]
    return rx

fn _rx_add_state(&rx: Regex, st: int, &clist: vector[int], &gen: vector[int], g: int, str_pos: int, str_len: int):
    if st < 0 or st >= list_size(rx.ops):
        return
    if gen[(st)] == g:
        return
    op := rx.ops[(st)]
    if op.kind == 3:
        gen[(st)] = g
        _rx_add_state(rx, op.out1, clist, gen, g, str_pos, str_len)
        _rx_add_state(rx, op.out2, clist, gen, g, str_pos, str_len)
    elif op.kind == 4:
        gen[(st)] = g
        _rx_add_state(rx, op.out1, clist, gen, g, str_pos, str_len)
    elif op.kind == 6:
        if str_pos == 0:
            gen[(st)] = g
            _rx_add_state(rx, op.out1, clist, gen, g, str_pos, str_len)
    elif op.kind == 7:
        if str_pos == str_len:
            gen[(st)] = g
            _rx_add_state(rx, op.out1, clist, gen, g, str_pos, str_len)
    else:
        gen[(st)] = g
        list_push(clist, st)

fn _rx_char_in(chars: string, b: int) -> int:
    n := string_length(chars)
    i := 0
    while i < n:
        if (byte_at(chars, i) & 255) == b:
            return 1
        i = i + 1
    return 0

fn _rx_has_match(&rx: Regex, &clist: vector[int]) -> int:
    i := 0
    while i < list_size(clist):
        if rx.ops[(clist[(i)])].kind == 5:
            return 1
        i = i + 1
    return 0

fn _rx_run_at(&rx: Regex, text: string, start_pos: int, &gen: vector[int], &g_cnt: vector[int]) -> int:
    n := string_length(text)
    clist := vector[int]()
    nlist := vector[int]()
    g_cnt[(0)] = g_cnt[(0)] + 1
    _rx_add_state(rx, rx.start, clist, gen, g_cnt[(0)], start_pos, n)
    best := -1
    if _rx_has_match(rx, clist) == 1:
        best = start_pos
    p := start_pos
    while p < n and list_size(clist) > 0:
        b := byte_at(text, p) & 255
        g_cnt[(0)] = g_cnt[(0)] + 1
        g := g_cnt[(0)]
        nlist = vector[int]()
        i := 0
        while i < list_size(clist):
            op := rx.ops[(clist[(i)])]
            ok_step := 0
            if op.kind == 0 and op.ch == b:
                ok_step = 1
            elif op.kind == 1 and b != 10:
                ok_step = 1
            elif op.kind == 2 and _rx_char_in(op.text, b) == 1:
                ok_step = 1
            elif op.kind == 8 and _rx_char_in(op.text, b) == 0 and b != 10:
                ok_step = 1
            if ok_step == 1:
                _rx_add_state(rx, op.out1, nlist, gen, g, p + 1, n)
            i = i + 1
        clist = nlist
        p = p + 1
        if _rx_has_match(rx, clist) == 1:
            best = p
    return best

fn regex_find(&rx: Regex, text: string, start_from: int = 0) -> RegexMatch:
    n_ops := list_size(rx.ops)
    gen := vector[int]()
    gi := 0
    while gi < n_ops:
        list_push(gen, 0)
        gi = gi + 1
    g_cnt := [0]
    n := string_length(text)
    sp := start_from
    while sp <= n:
        ep := _rx_run_at(rx, text, sp, gen, g_cnt)
        if ep >= 0:
            return RegexMatch(matched=1, start=sp, end_pos=ep, text=substring(text, sp, ep - sp))
        sp = sp + 1
    return RegexMatch(matched=0, start=-1, end_pos=-1, text="")

fn regex_match(&rx: Regex, text: string) -> int:
    m := regex_find(rx, text, 0)
    return m.matched

fn regex_is_full_match(&rx: Regex, text: string) -> int:
    n_ops := list_size(rx.ops)
    gen := vector[int]()
    gi := 0
    while gi < n_ops:
        list_push(gen, 0)
        gi = gi + 1
    g_cnt := [0]
    ep := _rx_run_at(rx, text, 0, gen, g_cnt)
    if ep == string_length(text):
        return 1
    return 0

fn regex_find_all(&rx: Regex, text: string) -> vector[RegexMatch]:
    out := vector[RegexMatch]()
    n := string_length(text)
    pos := 0
    while pos <= n:
        m := regex_find(rx, text, pos)
        if m.matched == 0:
            return out
        list_push(out, m)
        if m.end_pos > pos:
            pos = m.end_pos
        else:
            pos = pos + 1
    return out

fn regex_replace(&rx: Regex, text: string, repl: string) -> string:
    out := ""
    n := string_length(text)
    pos := 0
    while pos <= n:
        m := regex_find(rx, text, pos)
        if m.matched == 0:
            out = out + substring(text, pos, n - pos)
            return out
        out = out + substring(text, pos, m.start - pos) + repl
        if m.end_pos > m.start:
            pos = m.end_pos
        else:
            if m.end_pos < n:
                out = out + substring(text, m.end_pos, 1)
            pos = m.end_pos + 1
    return out

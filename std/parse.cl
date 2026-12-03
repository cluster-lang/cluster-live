// Cluster Standard Library: Pure-Cluster PEG Parser Combinator DSL (std/parse.cl)
// Supports literal, byte-range, character class, sequence, ordered choice,
// zero-or-more, one-or-more, optional, negative lookahead, and AST capture.

model PegRule:
    kind: int := 0       // 0=LIT, 1=RANGE, 2=ANY, 3=SEQ, 4=CHOICE, 5=STAR, 6=PLUS, 7=OPT, 8=NOT, 9=REF, 10=CLASS
    text: string := ""
    lo: int := 0
    hi: int := 0
    a: int := -1
    b: int := -1
    tag: string := ""

model PegAst:
    tag: string := ""
    text: string := ""
    start_pos: int := 0
    end_pos: int := 0
    first_child: int := -1
    next_sib: int := -1

model PegGrammar:
    rules: vector[PegRule]
    rule_names: vector[string]
    rule_ids: vector[int]

fn peg_new() -> PegGrammar:
    g := PegGrammar()
    g.rules = vector[PegRule]()
    g.rule_names = vector[string]()
    g.rule_ids = vector[int]()
    return g

fn peg_lit(&g: PegGrammar, s: string, tag: string = "") -> int:
    list_push(g.rules, PegRule(kind=0, text=s, tag=tag))
    return list_size(g.rules) - 1

fn peg_range(&g: PegGrammar, lo_ch: int, hi_ch: int, tag: string = "") -> int:
    list_push(g.rules, PegRule(kind=1, lo=lo_ch, hi=hi_ch, tag=tag))
    return list_size(g.rules) - 1

fn peg_any(&g: PegGrammar, tag: string = "") -> int:
    list_push(g.rules, PegRule(kind=2, tag=tag))
    return list_size(g.rules) - 1

fn peg_class(&g: PegGrammar, chars: string, tag: string = "") -> int:
    list_push(g.rules, PegRule(kind=10, text=chars, tag=tag))
    return list_size(g.rules) - 1

fn peg_seq(&g: PegGrammar, a: int, b: int, tag: string = "") -> int:
    list_push(g.rules, PegRule(kind=3, a=a, b=b, tag=tag))
    return list_size(g.rules) - 1

fn peg_seq3(&g: PegGrammar, a: int, b: int, c: int, tag: string = "") -> int:
    p1 := peg_seq(g, a, b, "")
    return peg_seq(g, p1, c, tag)

fn peg_choice(&g: PegGrammar, a: int, b: int, tag: string = "") -> int:
    list_push(g.rules, PegRule(kind=4, a=a, b=b, tag=tag))
    return list_size(g.rules) - 1

fn peg_star(&g: PegGrammar, sub: int, tag: string = "") -> int:
    list_push(g.rules, PegRule(kind=5, a=sub, tag=tag))
    return list_size(g.rules) - 1

fn peg_plus(&g: PegGrammar, sub: int, tag: string = "") -> int:
    list_push(g.rules, PegRule(kind=6, a=sub, tag=tag))
    return list_size(g.rules) - 1

fn peg_opt(&g: PegGrammar, sub: int, tag: string = "") -> int:
    list_push(g.rules, PegRule(kind=7, a=sub, tag=tag))
    return list_size(g.rules) - 1

fn peg_not(&g: PegGrammar, sub: int) -> int:
    list_push(g.rules, PegRule(kind=8, a=sub))
    return list_size(g.rules) - 1

fn peg_ref(&g: PegGrammar, name: string, tag: string = "") -> int:
    list_push(g.rules, PegRule(kind=9, text=name, tag=tag))
    return list_size(g.rules) - 1

fn peg_define(&g: PegGrammar, name: string, rule_id: int):
    i := list_size(g.rule_names) - 1
    while i >= 0:
        if g.rule_names[(i)] == name:
            g.rule_ids[(i)] = rule_id
            return
        i = i - 1
    list_push(g.rule_names, name)
    list_push(g.rule_ids, rule_id)

fn _peg_find_rule(&g: PegGrammar, name: string) -> int:
    i := list_size(g.rule_names) - 1
    while i >= 0:
        if g.rule_names[(i)] == name:
            return g.rule_ids[(i)]
        i = i - 1
    return -1

fn _peg_eval(&g: PegGrammar, rid: int, src: string, src_len: int, pos: int, &nodes: vector[PegAst], &out_ast: vector[int], depth: int) -> int:
    if rid < 0 or depth > 512:
        return -1
    r := g.rules[(rid)]
    k := r.kind
    res_pos := -1
    child_head := -1
    child_tail := -1

    if k == 0:
        ln := string_length(r.text)
        if pos + ln <= src_len and substring(src, pos, ln) == r.text:
            res_pos = pos + ln
    elif k == 1:
        if pos < src_len:
            b := byte_at(src, pos) & 255
            if b >= r.lo and b <= r.hi:
                res_pos = pos + 1
    elif k == 2:
        if pos < src_len:
            res_pos = pos + 1
    elif k == 10:
        if pos < src_len:
            b := byte_at(src, pos) & 255
            clen := string_length(r.text)
            ci := 0
            while ci < clen:
                if (byte_at(r.text, ci) & 255) == b:
                    res_pos = pos + 1
                    ci = clen
                ci = ci + 1
    elif k == 3:
        ca := vector[int]()
        list_push(ca, -1)
        p1 := _peg_eval(g, r.a, src, src_len, pos, nodes, ca, depth + 1)
        if p1 >= 0:
            cb := vector[int]()
            list_push(cb, -1)
            p2 := _peg_eval(g, r.b, src, src_len, p1, nodes, cb, depth + 1)
            if p2 >= 0:
                res_pos = p2
                if ca[(0)] != -1:
                    child_head = ca[(0)]
                    child_tail = ca[(0)]
                if cb[(0)] != -1:
                    if child_head == -1:
                        child_head = cb[(0)]
                        child_tail = cb[(0)]
                    else:
                        na := nodes[(child_tail)]
                        na.next_sib = cb[(0)]
                        nodes[(child_tail)] = na
                        child_tail = cb[(0)]
    elif k == 4:
        ca := vector[int]()
        list_push(ca, -1)
        p1 := _peg_eval(g, r.a, src, src_len, pos, nodes, ca, depth + 1)
        if p1 >= 0:
            res_pos = p1
            child_head = ca[(0)]
        else:
            cb := vector[int]()
            list_push(cb, -1)
            p2 := _peg_eval(g, r.b, src, src_len, pos, nodes, cb, depth + 1)
            if p2 >= 0:
                res_pos = p2
                child_head = cb[(0)]
    elif k == 5:
        cur := pos
        running := 1
        while running == 1:
            cs := vector[int]()
            list_push(cs, -1)
            nx := _peg_eval(g, r.a, src, src_len, cur, nodes, cs, depth + 1)
            if nx > cur:
                cur = nx
                if cs[(0)] != -1:
                    if child_head == -1:
                        child_head = cs[(0)]
                    else:
                        nt := nodes[(child_tail)]
                        nt.next_sib = cs[(0)]
                        nodes[(child_tail)] = nt
                    child_tail = cs[(0)]
            else:
                running = 0
        res_pos = cur
    elif k == 6:
        cur := pos
        cnt := 0
        running := 1
        while running == 1:
            cs := vector[int]()
            list_push(cs, -1)
            nx := _peg_eval(g, r.a, src, src_len, cur, nodes, cs, depth + 1)
            if nx > cur:
                cur = nx
                cnt = cnt + 1
                if cs[(0)] != -1:
                    if child_head == -1:
                        child_head = cs[(0)]
                    else:
                        nt := nodes[(child_tail)]
                        nt.next_sib = cs[(0)]
                        nodes[(child_tail)] = nt
                    child_tail = cs[(0)]
            else:
                running = 0
        if cnt >= 1:
            res_pos = cur
    elif k == 7:
        cs := vector[int]()
        list_push(cs, -1)
        nx := _peg_eval(g, r.a, src, src_len, pos, nodes, cs, depth + 1)
        if nx >= 0:
            res_pos = nx
            child_head = cs[(0)]
        else:
            res_pos = pos
    elif k == 8:
        cs := vector[int]()
        list_push(cs, -1)
        nx := _peg_eval(g, r.a, src, src_len, pos, nodes, cs, depth + 1)
        if nx < 0:
            res_pos = pos
    elif k == 9:
        sub_id := _peg_find_rule(g, r.text)
        if sub_id >= 0:
            cs := vector[int]()
            list_push(cs, -1)
            res_pos = _peg_eval(g, sub_id, src, src_len, pos, nodes, cs, depth + 1)
            child_head = cs[(0)]

    if res_pos < 0:
        return -1

    if r.tag != "":
        cap_txt := substring(src, pos, res_pos - pos)
        list_push(nodes, PegAst(tag=r.tag, text=cap_txt, start_pos=pos, end_pos=res_pos, first_child=child_head, next_sib=-1))
        out_ast[(0)] = list_size(nodes) - 1
    else:
        out_ast[(0)] = child_head
    return res_pos

fn peg_parse(&g: PegGrammar, start_rule: int, src: string, &ast_out: vector[PegAst]) -> int:
    top := vector[int]()
    list_push(top, -1)
    return _peg_eval(g, start_rule, src, string_length(src), 0, ast_out, top, 0)

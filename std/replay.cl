// ============================================================================
// Cluster Standard Library: Deterministic Time-Travel Record & Replay (std/replay.cl)
// Pure Cluster Feature F5:
//   - Records non-deterministic events (clock, random, stdin, fs_read, recv, vars)
//     into compressed `.clrec` trace frames
//   - Replays deterministically offline with step-forward, step-backward,
//     variable snapshots, and breakpoints.
// Works across --llvm, cl run, and --static-pure.
// ============================================================================

// Frame kinds:
// 1=REC_CLOCK, 2=REC_RAND, 3=REC_FS_READ, 4=REC_NET_RECV, 5=REC_VAR, 6=REC_FUNC

model RecFrame:
    step: int
    kind: int
    tag: string
    ival: int
    sval: string

model RecTrace:
    app: string
    frames: vector[RecFrame]
    cursor: int
    breakpoints: vector[int]
    var_names: vector[string]
    var_vals: vector[string]

fn rec_trace_new(app: string) -> RecTrace:
    let fs: vector[RecFrame] = []
    let bps: vector[int] = []
    let vns: vector[string] = []
    let vvs: vector[string] = []
    return RecTrace(app=app, frames=fs, cursor=0, breakpoints=bps, var_names=vns, var_vals=vvs)

fn rec_record_event(&tr: RecTrace, kind: int, tag: string, ival: int, sval: string = "") -> int:
    st := len(tr.frames)
    tr.frames.push(RecFrame(step=st, kind=kind, tag=tag, ival=ival, sval=sval))
    return st

fn rec_record_clock(&tr: RecTrace, ns: int) -> int:
    return rec_record_event(tr, 1, "clock", ns, "")

fn rec_record_rand(&tr: RecTrace, v: int) -> int:
    return rec_record_event(tr, 2, "rand", v, "")

fn rec_record_var(&tr: RecTrace, name: string, val_str: string) -> int:
    return rec_record_event(tr, 5, name, 0, val_str)

fn _rec_escape(s: string) -> string:
    let mut out: string = ""
    let mut i: int = 0
    n := string_length(s)
    while i < n:
        c := byte_at(s, i)
        if c == 10: out = out + "\\n"
        elif c == 9: out = out + "\\t"
        elif c == 92: out = out + "\\\\"
        else: out = out + chr(c)
        i = i + 1
    return out

fn _rec_unescape(s: string) -> string:
    let mut out: string = ""
    let mut i: int = 0
    n := string_length(s)
    while i < n:
        c := byte_at(s, i)
        if c == 92 and i + 1 < n:
            nx := byte_at(s, i + 1)
            if nx == 110: out = out + "\n"
            elif nx == 116: out = out + "\t"
            else: out = out + chr(nx)
            i = i + 2
        else:
            out = out + chr(c)
            i = i + 1
    return out

fn rec_serialize(&tr: RecTrace) -> string:
    let mut out: string = "CLREC1\t" + tr.app + "\n"
    let mut i: int = 0
    while i < len(tr.frames):
        f := tr.frames[i]
        out = out + str(f.step) + "\t" + str(f.kind) + "\t" + _rec_escape(f.tag) + "\t" + str(f.ival) + "\t" + _rec_escape(f.sval) + "\n"
        i = i + 1
    return out

fn rec_save(&tr: RecTrace, path: string) -> int:
    return file_write(path, rec_serialize(tr))

fn _rec_split_tab(line: string) -> vector[string]:
    let parts: vector[string] = []
    let mut cur: string = ""
    let mut i: int = 0
    n := string_length(line)
    while i < n:
        c := byte_at(line, i)
        if c == 9:
            parts.push(cur)
            cur = ""
        else:
            cur = cur + chr(c)
        i = i + 1
    parts.push(cur)
    return parts

fn rec_deserialize(raw: string) -> RecTrace:
    tr := rec_trace_new("")
    let mut line: string = ""
    let mut i: int = 0
    let mut line_no: int = 0
    n := string_length(raw)
    while i <= n:
        c := 10
        if i < n: c = byte_at(raw, i)
        if c == 10:
            if string_length(line) > 0:
                cols := _rec_split_tab(line)
                if line_no == 0 and len(cols) >= 2 and cols[0] == "CLREC1":
                    tr.app = cols[1]
                elif line_no > 0 and len(cols) >= 5:
                    tr.frames.push(RecFrame(
                        step=to_int(cols[0]),
                        kind=to_int(cols[1]),
                        tag=_rec_unescape(cols[2]),
                        ival=to_int(cols[3]),
                        sval=_rec_unescape(cols[4])
                    ))
                line_no = line_no + 1
            line = ""
        elif c != 13:
            line = line + chr(c)
        i = i + 1
    return tr

fn rec_load(path: string) -> RecTrace:
    if file_exists(path) == 0:
        return rec_trace_new("")
    return rec_deserialize(file_read(path))

// Deterministic Time-Travel Replay Controls (step forward, step back, breakpoints, var inspect)
fn _rec_set_var_state(&tr: RecTrace, name: string, v: string):
    let mut i: int = 0
    while i < len(tr.var_names):
        if tr.var_names[i] == name:
            tr.var_vals[i] = v
            return
        i = i + 1
    tr.var_names.push(name)
    tr.var_vals.push(v)

fn _rec_recompute_state_at(&tr: RecTrace, target_cursor: int):
    let emp_n: vector[string] = []
    let emp_v: vector[string] = []
    tr.var_names = emp_n
    tr.var_vals = emp_v
    let mut i: int = 0
    while i < target_cursor and i < len(tr.frames):
        f := tr.frames[i]
        if f.kind == 5:
            _rec_set_var_state(tr, f.tag, f.sval)
        i = i + 1

fn replay_step_forward(&tr: RecTrace) -> int:
    if tr.cursor >= len(tr.frames): return 0
    f := tr.frames[tr.cursor]
    if f.kind == 5:
        _rec_set_var_state(tr, f.tag, f.sval)
    tr.cursor = tr.cursor + 1
    return 1

fn replay_step_back(&tr: RecTrace) -> int:
    if tr.cursor <= 0: return 0
    tr.cursor = tr.cursor - 1
    _rec_recompute_state_at(tr, tr.cursor)
    return 1

fn replay_add_breakpoint(&tr: RecTrace, step_idx: int):
    tr.breakpoints.push(step_idx)

fn _rec_is_bp(&tr: RecTrace, step_idx: int) -> int:
    let mut i: int = 0
    while i < len(tr.breakpoints):
        if tr.breakpoints[i] == step_idx: return 1
        i = i + 1
    return 0

fn replay_continue(&tr: RecTrace) -> int:
    while tr.cursor < len(tr.frames):
        replay_step_forward(tr)
        if _rec_is_bp(tr, tr.cursor) == 1:
            return tr.cursor
    return tr.cursor

fn replay_inspect_var(&tr: RecTrace, name: string) -> string:
    let mut i: int = 0
    while i < len(tr.var_names):
        if tr.var_names[i] == name: return tr.var_vals[i]
        i = i + 1
    return ""

fn replay_next_recorded(&tr: RecTrace, expected_kind: int) -> int:
    while tr.cursor < len(tr.frames):
        f := tr.frames[tr.cursor]
        tr.cursor = tr.cursor + 1
        if f.kind == expected_kind:
            return f.ival
    return 0

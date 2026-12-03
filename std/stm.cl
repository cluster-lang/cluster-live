// ============================================================================
// Cluster Standard Library: Software Transactional Memory (std/stm.cl)
// Pure Cluster TL2-style optimistic STM wired to `atomically:` blocks.
// Works on --llvm, cl run (cl-il), and --static-pure with zero libc calls.
// ============================================================================

// Global STM arena layout (all 64-bit i64 slots via mem_alloc/ptr_read/ptr_write):
// Header (16 slots = 128 bytes):
//   [0] magic (0x53544D31)
//   [1] clock (global version counter, starts at 1)
//   [2] next_var_id
//   [3] tx_active (0/1)
//   [4] tx_read_ver
//   [5] tx_rset_len
//   [6] tx_wset_len
//   [7] tx_aborted (0/1)
//   [8] total_commits
//   [9] total_retries
//   [10..15] reserved
// TVar table (max 2048 vars, 2 slots per var = value, version): starts at slot 16
// Read set (max 1024 entries, 2 slots per entry = var_id, seen_ver): starts at slot 16 + 4096 = 4112
// Write set (max 1024 entries, 2 slots per entry = var_id, new_val): starts at slot 4112 + 2048 = 6160
// Total slots = 8208 * 8 = 65664 bytes

let mut __stm_arena: int = 0

fn _stm_slot_get(slot: int) -> int:
    return ptr_read(int_to_ptr(__stm_arena + slot * 8))

fn _stm_slot_set(slot: int, val: int):
    ptr_write(int_to_ptr(__stm_arena + slot * 8), val)

fn _stm_init():
    if __stm_arena != 0:
        return
    p := mem_alloc(65664)
    __stm_arena = ptr_to_int(p)
    let mut i: int = 0
    while i < 16:
        _stm_slot_set(i, 0)
        i = i + 1
    _stm_slot_set(0, 1398033713)
    _stm_slot_set(1, 1)

fn _stm_tvar_val_slot(vid: int) -> int:
    return 16 + vid * 2

fn _stm_tvar_ver_slot(vid: int) -> int:
    return 16 + vid * 2 + 1

fn _stm_rset_id_slot(idx: int) -> int:
    return 4112 + idx * 2

fn _stm_rset_ver_slot(idx: int) -> int:
    return 4112 + idx * 2 + 1

fn _stm_wset_id_slot(idx: int) -> int:
    return 6160 + idx * 2

fn _stm_wset_val_slot(idx: int) -> int:
    return 6160 + idx * 2 + 1

model StmTVar:
    id: int

fn tvar_new(init_val: int) -> StmTVar:
    _stm_init()
    vid := _stm_slot_get(2)
    if vid >= 2048:
        return StmTVar(id=0)
    _stm_slot_set(2, vid + 1)
    _stm_slot_set(_stm_tvar_val_slot(vid), init_val)
    _stm_slot_set(_stm_tvar_ver_slot(vid), _stm_slot_get(1))
    return StmTVar(id=vid)

fn tvar_read_raw(vid: int) -> int:
    _stm_init()
    active := _stm_slot_get(3)
    if active == 0:
        return _stm_slot_get(_stm_tvar_val_slot(vid))
    // Check write set for read-your-own-writes
    wlen := _stm_slot_get(6)
    let mut wi: int = wlen - 1
    while wi >= 0:
        if _stm_slot_get(_stm_wset_id_slot(wi)) == vid:
            return _stm_slot_get(_stm_wset_val_slot(wi))
        wi = wi - 1
    val := _stm_slot_get(_stm_tvar_val_slot(vid))
    ver := _stm_slot_get(_stm_tvar_ver_slot(vid))
    rlen := _stm_slot_get(5)
    if ver > _stm_slot_get(4):
        _stm_slot_set(7, 1)
    if rlen < 1024:
        _stm_slot_set(_stm_rset_id_slot(rlen), vid)
        _stm_slot_set(_stm_rset_ver_slot(rlen), ver)
        _stm_slot_set(5, rlen + 1)
    return val

fn tvar_read(&tv: StmTVar) -> int:
    return tvar_read_raw(tv.id)

fn tvar_write_raw(vid: int, val: int):
    _stm_init()
    active := _stm_slot_get(3)
    if active == 0:
        clk := _stm_slot_get(1) + 1
        _stm_slot_set(1, clk)
        _stm_slot_set(_stm_tvar_val_slot(vid), val)
        _stm_slot_set(_stm_tvar_ver_slot(vid), clk)
        return
    wlen := _stm_slot_get(6)
    let mut i: int = 0
    while i < wlen:
        if _stm_slot_get(_stm_wset_id_slot(i)) == vid:
            _stm_slot_set(_stm_wset_val_slot(i), val)
            return
        i = i + 1
    if wlen < 1024:
        _stm_slot_set(_stm_wset_id_slot(wlen), vid)
        _stm_slot_set(_stm_wset_val_slot(wlen), val)
        _stm_slot_set(6, wlen + 1)

fn tvar_write(&tv: StmTVar, val: int):
    tvar_write_raw(tv.id, val)

fn stm_begin():
    _stm_init()
    _stm_slot_set(3, 1)
    _stm_slot_set(4, _stm_slot_get(1))
    _stm_slot_set(5, 0)
    _stm_slot_set(6, 0)
    _stm_slot_set(7, 0)

fn stm_abort():
    _stm_init()
    _stm_slot_set(7, 1)

fn stm_commit() -> int:
    _stm_init()
    if _stm_slot_get(7) != 0:
        _stm_slot_set(3, 0)
        _stm_slot_set(9, _stm_slot_get(9) + 1)
        return 0
    rlen := _stm_slot_get(5)
    let mut ri: int = 0
    while ri < rlen:
        vid := _stm_slot_get(_stm_rset_id_slot(ri))
        seen_ver := _stm_slot_get(_stm_rset_ver_slot(ri))
        cur_ver := _stm_slot_get(_stm_tvar_ver_slot(vid))
        if cur_ver != seen_ver:
            _stm_slot_set(3, 0)
            _stm_slot_set(9, _stm_slot_get(9) + 1)
            return 0
        ri = ri + 1
    // Validation succeeded: atomically commit write-set at new clock version
    new_clk := _stm_slot_get(1) + 1
    _stm_slot_set(1, new_clk)
    wlen := _stm_slot_get(6)
    let mut wi: int = 0
    while wi < wlen:
        vid := _stm_slot_get(_stm_wset_id_slot(wi))
        val := _stm_slot_get(_stm_wset_val_slot(wi))
        _stm_slot_set(_stm_tvar_val_slot(vid), val)
        _stm_slot_set(_stm_tvar_ver_slot(vid), new_clk)
        wi = wi + 1
    _stm_slot_set(3, 0)
    _stm_slot_set(8, _stm_slot_get(8) + 1)
    return 1

fn stm_external_bump(&tv: StmTVar, val: int):
    // Simulates an interleaved write by another transaction directly in memory
    // so read-set validation detects the version change and triggers rollback/retry.
    _stm_init()
    clk := _stm_slot_get(1) + 1
    _stm_slot_set(1, clk)
    _stm_slot_set(_stm_tvar_val_slot(tv.id), val)
    _stm_slot_set(_stm_tvar_ver_slot(tv.id), clk)

fn stm_commits() -> int:
    _stm_init()
    return _stm_slot_get(8)

fn stm_retries() -> int:
    _stm_init()
    return _stm_slot_get(9)

fn stm_reset_stats():
    _stm_init()
    _stm_slot_set(8, 0)
    _stm_slot_set(9, 0)

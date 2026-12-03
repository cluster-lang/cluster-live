// ============================================================================
// Cluster Standard Library: Kernel Capability Enforcement (std/cap.cl)
// Pure Cluster direct Linux x86_64 syscalls (zero libc):
//   - seccomp-bpf (`SYS_seccomp=317`, `SYS_prctl=157`) blocking execve/execveat
//   - Landlock LSM (`SYS_landlock_create_ruleset=444`, `add_rule=445`, `restrict_self=446`)
// ============================================================================

fn _cap_write_u32_le(p: ptr, off: int, v: int):
    ptr_write_u8(ptr_add(p, off), v & 255)
    ptr_write_u8(ptr_add(p, off + 1), (v >> 8) & 255)
    ptr_write_u8(ptr_add(p, off + 2), (v >> 16) & 255)
    ptr_write_u8(ptr_add(p, off + 3), (v >> 24) & 255)

fn _cap_write_u16_le(p: ptr, off: int, v: int):
    ptr_write_u8(ptr_add(p, off), v & 255)
    ptr_write_u8(ptr_add(p, off + 1), (v >> 8) & 255)

fn _cap_write_u64_le(p: ptr, off: int, v: int):
    let mut i: int = 0
    while i < 8:
        ptr_write_u8(ptr_add(p, off + i), (v >> (i * 8)) & 255)
        i = i + 1

fn _cap_emit_bpf_insn(p: ptr, idx: int, code: int, jt: int, jf: int, k: int):
    base := idx * 8
    _cap_write_u16_le(p, base, code)
    ptr_write_u8(ptr_add(p, base + 2), jt & 255)
    ptr_write_u8(ptr_add(p, base + 3), jf & 255)
    _cap_write_u32_le(p, base + 4, k)

fn cap_set_no_new_privs() -> int:
    // prctl(PR_SET_NO_NEW_PRIVS=38, 1, 0, 0, 0)
    return syscall5(157, 38, 1, 0, 0, 0)

fn cap_seccomp_block_exec() -> int:
    // Installs real kernel BPF filter blocking SYS_execve(59) & SYS_execveat(322) with EPERM
    if cap_set_no_new_privs() < 0:
        return -1
    // 5-instruction sock_filter array (5 * 8 = 40 bytes)
    flt := mem_alloc(40)
    mem_set(flt, 0, 40)
    // [0] LD W ABS 0 (load seccomp_data.nr): code=0x20=32
    _cap_emit_bpf_insn(flt, 0, 32, 0, 0, 0)
    // [1] JMP JEQ K 59 (execve): jt=1 (goto deny [3]), jf=0
    _cap_emit_bpf_insn(flt, 1, 21, 1, 0, 59)
    // [2] JMP JEQ K 322 (execveat): jt=0 (goto deny [3]), jf=1 (goto allow [4])
    _cap_emit_bpf_insn(flt, 2, 21, 0, 1, 322)
    // [3] RET SECCOMP_RET_ERRNO | EPERM(1) = 0x00050001 = 327681
    _cap_emit_bpf_insn(flt, 3, 6, 0, 0, 327681)
    // [4] RET SECCOMP_RET_ALLOW = 0x7fff0000 = 2147418112
    _cap_emit_bpf_insn(flt, 4, 6, 0, 0, 2147418112)

    // sock_fprog (16 bytes): [len=5(u16), pad(6B), ptr flt(u64)]
    fprog := mem_alloc(16)
    mem_set(fprog, 0, 16)
    _cap_write_u16_le(fprog, 0, 5)
    _cap_write_u64_le(fprog, 8, ptr_to_int(flt))

    // seccomp(SECCOMP_SET_MODE_FILTER=1, flags=0, &fprog)
    rc := syscall3(317, 1, 0, ptr_to_int(fprog))
    mem_free(fprog)
    mem_free(flt)
    return rc

fn cap_landlock_abi_version() -> int:
    // landlock_create_ruleset(NULL, 0, LANDLOCK_CREATE_RULESET_VERSION=1)
    return syscall3(444, 0, 0, 1)

fn cap_landlock_restrict_fs(&ro_paths: vector[string], &rw_paths: vector[string]) -> int:
    abi := cap_landlock_abi_version()
    if abi <= 0:
        return -1
    if cap_set_no_new_privs() < 0:
        return -1
    // landlock_ruleset_attr (16 bytes): handled_access_fs (first 13 bits = 8191 = EXECUTE|WRITE_FILE|READ_FILE|READ_DIR|REMOVE_DIR|REMOVE_FILE|MAKE_CHAR|MAKE_DIR|MAKE_REG|MAKE_SOCK|MAKE_FIFO|MAKE_BLOCK|MAKE_SYM)
    attr := mem_alloc(16)
    mem_set(attr, 0, 16)
    _cap_write_u64_le(attr, 0, 8191)
    // size=8 (v1 compatible attr)
    rs_fd := syscall3(444, ptr_to_int(attr), 8, 0)
    mem_free(attr)
    if rs_fd < 0:
        return -1

    // Add path_beneath rules (struct landlock_path_beneath_attr: u64 allowed_access, i32 parent_fd = 12 bytes)
    pba := mem_alloc(16)
    // RO access: READ_FILE(4) | READ_DIR(8) | EXECUTE(1) = 13
    let mut i: int = 0
    while i < len(ro_paths):
        cpath := str_cstr(ro_paths[i])
        // openat(AT_FDCWD=-100, path, O_PATH|O_CLOEXEC = 0x200000|0x80000 = 2621440)
        pfd := syscall3(257, -100, ptr_to_int(cpath), 2621440)
        if pfd >= 0:
            mem_set(pba, 0, 16)
            _cap_write_u64_le(pba, 0, 13)
            _cap_write_u32_le(pba, 8, pfd)
            syscall4(445, rs_fd, 1, ptr_to_int(pba), 0)
            syscall1(3, pfd)
        i = i + 1

    // RW access: READ_FILE(4) | READ_DIR(8) | WRITE_FILE(2) | MAKE_REG(256) | MAKE_DIR(128) | REMOVE_FILE(32) = 430
    i = 0
    while i < len(rw_paths):
        cpath := str_cstr(rw_paths[i])
        pfd := syscall3(257, -100, ptr_to_int(cpath), 2621440)
        if pfd >= 0:
            mem_set(pba, 0, 16)
            _cap_write_u64_le(pba, 0, 430)
            _cap_write_u32_le(pba, 8, pfd)
            syscall4(445, rs_fd, 1, ptr_to_int(pba), 0)
            syscall1(3, pfd)
        i = i + 1
    mem_free(pba)

    rc := syscall2(446, rs_fd, 0)
    syscall1(3, rs_fd)
    return rc

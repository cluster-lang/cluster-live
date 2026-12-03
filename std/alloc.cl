// Cluster Standard Library: Pure-Cluster Slab + Buddy Kernel Heap Allocator (std/alloc.cl)
// Zero libc malloc/free dependency for slab_alloc/buddy_alloc — backed directly by Linux SYS_mmap/SYS_munmap.

import "std/alloc/arena.cl"
import "std/sys.cl"

// Page-based Slab (16B..2048B classes) + Buddy / Direct mmap (>2048B) allocator.
// Each 64KB slab page (aligned to 65536 bytes or tracking self-header inside object prefix):
// To guarantee O(1) free/realloc with zero global hash-table overhead:
// Every allocated pointer stores a 16-byte hidden header right before user memory:
//   [offset -16]: class_or_kind (0..7 = slab class idx, -1 = direct mmap buddy chunk)
//   [offset -8]:  requested payload size (or mmap byte length if class == -1)

SLAB_HDR_SIZE: int := 16
SLAB_CLASSES: int := 8

// Size classes: 16, 32, 64, 128, 256, 512, 1024, 2048
fn _slab_class_size(cls: int) -> int:
    if cls == 0: return 16
    if cls == 1: return 32
    if cls == 2: return 64
    if cls == 3: return 128
    if cls == 4: return 256
    if cls == 5: return 512
    if cls == 6: return 1024
    return 2048

fn _slab_pick_class(sz: int) -> int:
    need := sz
    if need <= 16: return 0
    if need <= 32: return 1
    if need <= 64: return 2
    if need <= 128: return 3
    if need <= 256: return 4
    if need <= 512: return 5
    if need <= 1024: return 6
    if need <= 2048: return 7
    return -1

// Global allocator state page address (single 4KB kernel mmap page allocated lazily)
_alloc_state_addr: int := 0

fn _alloc_ensure_state() -> ptr:
    if _alloc_state_addr != 0:
        return int_to_ptr(_alloc_state_addr)
    p := sys_mmap_anon(4096)
    if p == null:
        return null
    i := 0
    while i < 4096:
        unsafe:
            ptr_write(ptr_add(p, i), 0)
        i = i + 8
    _alloc_state_addr = ptr_to_int(p)
    return p

// State layout inside _alloc_state_page:
// [0..63]:    freelist heads per slab class (8 * 8 bytes)
// [64]:       bump_cur (ptr)
// [72]:       bump_end (ptr)
// [80]:       active_allocs (int)
// [88]:       total_mmap_bytes (int)
// [96..223]:  buddy freelists (orders 12..26 -> up to 64MB)

fn _buddy_order_for_bytes(bytes: int) -> int:
    order := 12
    sz := 4096
    while sz < bytes and order < 26:
        sz = sz * 2
        order = order + 1
    return order

fn buddy_alloc(bytes: int) -> ptr:
    req := bytes
    if req <= 0:
        req = 8
    total := req + SLAB_HDR_SIZE
    order := _buddy_order_for_bytes(total)
    block_sz := 1 << order
    st := _alloc_ensure_state()
    if st != null and order <= 22:
        slot_off := 96 + ((order - 12) * 8)
        head := 0
        unsafe:
            head = ptr_read(ptr_add(st, slot_off))
        if head != 0:
            blk := int_to_ptr(head)
            next_p := 0
            unsafe:
                next_p = ptr_read(blk)
                ptr_write(ptr_add(st, slot_off), next_p)
                ptr_write(blk, -1)
                ptr_write(ptr_add(blk, 8), block_sz)
                act := ptr_read(ptr_add(st, 80))
                ptr_write(ptr_add(st, 80), act + 1)
            return ptr_add(blk, SLAB_HDR_SIZE)
    blk := sys_mmap_anon(block_sz)
    if blk == null:
        return null
    unsafe:
        ptr_write(blk, -1)
        ptr_write(ptr_add(blk, 8), block_sz)
    if st != null:
        unsafe:
            act := ptr_read(ptr_add(st, 80))
            ptr_write(ptr_add(st, 80), act + 1)
            tmb := ptr_read(ptr_add(st, 88))
            ptr_write(ptr_add(st, 88), tmb + block_sz)
    return ptr_add(blk, SLAB_HDR_SIZE)

fn buddy_free(p: ptr):
    if p == null:
        return
    blk := ptr_add(p, -SLAB_HDR_SIZE)
    cls := 0
    bsz := 0
    unsafe:
        cls = ptr_read(blk)
        bsz = ptr_read(ptr_add(blk, 8))
    if cls != -1 or bsz < 4096:
        return
    st := _alloc_ensure_state()
    order := _buddy_order_for_bytes(bsz)
    if st != null and order >= 12 and order <= 22:
        slot_off := 96 + ((order - 12) * 8)
        unsafe:
            old_head := ptr_read(ptr_add(st, slot_off))
            ptr_write(blk, old_head)
            ptr_write(ptr_add(st, slot_off), ptr_to_int(blk))
            act := ptr_read(ptr_add(st, 80))
            if act > 0:
                ptr_write(ptr_add(st, 80), act - 1)
        return
    if st != null:
        unsafe:
            act := ptr_read(ptr_add(st, 80))
            if act > 0:
                ptr_write(ptr_add(st, 80), act - 1)
            tmb := ptr_read(ptr_add(st, 88))
            ptr_write(ptr_add(st, 88), tmb - bsz)
    sys_munmap(blk, bsz)

fn slab_alloc(bytes: int) -> ptr:
    if bytes <= 0:
        return slab_alloc(16)
    cls := _slab_pick_class(bytes)
    if cls < 0:
        return buddy_alloc(bytes)
    st := _alloc_ensure_state()
    if st == null:
        return null
    head := 0
    unsafe:
        head = ptr_read(ptr_add(st, cls * 8))
    if head != 0:
        blk := int_to_ptr(head)
        unsafe:
            nxt := ptr_read(blk)
            ptr_write(ptr_add(st, cls * 8), nxt)
            ptr_write(blk, cls)
            ptr_write(ptr_add(blk, 8), _slab_class_size(cls))
            act := ptr_read(ptr_add(st, 80))
            ptr_write(ptr_add(st, 80), act + 1)
        return ptr_add(blk, SLAB_HDR_SIZE)

    slot_total := SLAB_HDR_SIZE + _slab_class_size(cls)
    cur := 0
    end := 0
    unsafe:
        cur = ptr_read(ptr_add(st, 64))
        end = ptr_read(ptr_add(st, 72))
    if cur == 0 or cur + slot_total > end:
        page_sz := 65536
        pg := sys_mmap_anon(page_sz)
        if pg == null:
            return null
        cur = ptr_to_int(pg)
        end = cur + page_sz
        unsafe:
            tmb := ptr_read(ptr_add(st, 88))
            ptr_write(ptr_add(st, 88), tmb + page_sz)
    blk := int_to_ptr(cur)
    unsafe:
        ptr_write(ptr_add(st, 64), cur + slot_total)
        ptr_write(ptr_add(st, 72), end)
        ptr_write(blk, cls)
        ptr_write(ptr_add(blk, 8), _slab_class_size(cls))
        act := ptr_read(ptr_add(st, 80))
        ptr_write(ptr_add(st, 80), act + 1)
    return ptr_add(blk, SLAB_HDR_SIZE)

fn slab_free(p: ptr):
    if p == null:
        return
    blk := ptr_add(p, -SLAB_HDR_SIZE)
    cls := 0
    unsafe:
        cls = ptr_read(blk)
    if cls < 0:
        buddy_free(p)
        return
    if cls >= SLAB_CLASSES:
        return
    st := _alloc_ensure_state()
    if st == null:
        return
    unsafe:
        head := ptr_read(ptr_add(st, cls * 8))
        ptr_write(blk, head)
        ptr_write(ptr_add(st, cls * 8), ptr_to_int(blk))
        act := ptr_read(ptr_add(st, 80))
        if act > 0:
            ptr_write(ptr_add(st, 80), act - 1)

fn slab_realloc(p: ptr, new_bytes: int) -> ptr:
    if p == null:
        return slab_alloc(new_bytes)
    blk := ptr_add(p, -SLAB_HDR_SIZE)
    cls := 0
    old_cap := 0
    unsafe:
        cls = ptr_read(blk)
        old_cap = ptr_read(ptr_add(blk, 8))
    if cls == -1:
        old_cap = old_cap - SLAB_HDR_SIZE
    if new_bytes <= old_cap:
        return p
    np := slab_alloc(new_bytes)
    if np == null:
        return null
    i := 0
    while i + 8 <= old_cap:
        unsafe:
            v := ptr_read(ptr_add(p, i))
            ptr_write(ptr_add(np, i), v)
        i = i + 8
    while i < old_cap:
        unsafe:
            b := ptr_read_u8(ptr_add(p, i))
            ptr_write_u8(ptr_add(np, i), b)
        i = i + 1
    slab_free(p)
    return np

fn slab_active_allocs() -> int:
    if _alloc_state_addr == 0:
        return 0
    unsafe:
        return ptr_read(ptr_add(int_to_ptr(_alloc_state_addr), 80))

fn slab_total_mapped_bytes() -> int:
    if _alloc_state_addr == 0:
        return 0
    unsafe:
        return ptr_read(ptr_add(int_to_ptr(_alloc_state_addr), 88))

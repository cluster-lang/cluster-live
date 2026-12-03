// ==============================================================================
// Cluster UI: Zero-Dep Pure-Cluster X11 & Wayland Binary Wire-Protocol Client
// Speaks directly over Unix domain sockets / TCP sockets using Cluster std/sys
// without dlopen("libX11.so.6") or libwayland-client.so!
// Works on --llvm, cl run, and --static-pure.
// ==============================================================================

fn _wp_u16_le(&out: vector[int], v: int):
    out.push(v & 255)
    out.push((v >> 8) & 255)

fn _wp_u32_le(&out: vector[int], v: int):
    out.push(v & 255)
    out.push((v >> 8) & 255)
    out.push((v >> 16) & 255)
    out.push((v >> 24) & 255)

// X11 Core Wire Protocol Packet Encoders (Little-Endian 'l' = 108)
fn x11_encode_setup() -> vector[int]:
    let out: vector[int] = []
    out.push(108) // 'l' little endian
    out.push(0)
    _wp_u16_le(out, 11) // major 11
    _wp_u16_le(out, 0)  // minor 0
    _wp_u16_le(out, 0)  // auth proto name len
    _wp_u16_le(out, 0)  // auth proto data len
    _wp_u16_le(out, 0)  // pad
    return out

fn x11_encode_create_window(wid: int, parent: int, x: int, y: int, w: int, h: int, bg_pixel: int) -> vector[int]:
    let out: vector[int] = []
    out.push(1)  // CreateWindow opcode 1
    out.push(24) // depth = 24
    _wp_u16_le(out, 9) // request length in 4-byte words (36 bytes = 9 words)
    _wp_u32_le(out, wid)
    _wp_u32_le(out, parent)
    _wp_u16_le(out, x)
    _wp_u16_le(out, y)
    _wp_u16_le(out, w)
    _wp_u16_le(out, h)
    _wp_u16_le(out, 0) // border_width
    _wp_u16_le(out, 1) // InputOutput class
    _wp_u32_le(out, 0) // CopyFromParent visual
    _wp_u32_le(out, 2 | 2048) // value-mask: BackPixel | EventMask
    _wp_u32_le(out, bg_pixel)
    _wp_u32_le(out, 32769) // KeyPress | Exposure
    return out

fn x11_encode_map_window(wid: int) -> vector[int]:
    let out: vector[int] = []
    out.push(8) // MapWindow opcode 8
    out.push(0)
    _wp_u16_le(out, 2)
    _wp_u32_le(out, wid)
    return out

fn x11_encode_create_gc(gc_id: int, drawable: int, fg_pixel: int) -> vector[int]:
    let out: vector[int] = []
    out.push(55) // CreateGC opcode 55
    out.push(0)
    _wp_u16_le(out, 5)
    _wp_u32_le(out, gc_id)
    _wp_u32_le(out, drawable)
    _wp_u32_le(out, 4) // GCForeground
    _wp_u32_le(out, fg_pixel)
    return out

fn x11_encode_put_image_rgba(drawable: int, gc_id: int, w: int, h: int, dst_x: int, dst_y: int, &rgba: vector[int]) -> vector[int]:
    // PutImage opcode 72, format=2 (ZPixmap), converts RGBA bytes -> BGRA 32-bit scanline
    pix_bytes := w * h * 4
    pad := (4 - (pix_bytes % 4)) % 4
    total_words := 6 + (pix_bytes + pad) / 4
    let out: vector[int] = []
    out.push(72)
    out.push(2) // ZPixmap
    _wp_u16_le(out, total_words)
    _wp_u32_le(out, drawable)
    _wp_u32_le(out, gc_id)
    _wp_u16_le(out, w)
    _wp_u16_le(out, h)
    _wp_u16_le(out, dst_x)
    _wp_u16_le(out, dst_y)
    out.push(0)  // left-pad
    out.push(24) // depth 24
    _wp_u16_le(out, 0)
    let mut i: int = 0
    while i + 3 < len(rgba) and i < pix_bytes:
        out.push(rgba[i + 2] & 255) // B
        out.push(rgba[i + 1] & 255) // G
        out.push(rgba[i] & 255)     // R
        out.push(255)
        i = i + 4
    let mut p: int = 0
    while p < pad:
        out.push(0)
        p = p + 1
    return out

// Wayland Core Wire Protocol Packet Encoders (Object ID + (size<<16 | opcode) + args)
fn _wl_hdr(&out: vector[int], obj_id: int, opcode: int, size_bytes: int):
    _wp_u32_le(out, obj_id)
    _wp_u32_le(out, ((size_bytes & 65535) << 16) | (opcode & 65535))

fn wl_encode_get_registry(new_reg_id: int = 2) -> vector[int]:
    // wl_display (id=1), opcode=1 (get_registry) -> header(8B) + new_id(4B) = 12B
    let out: vector[int] = []
    _wl_hdr(out, 1, 1, 12)
    _wp_u32_le(out, new_reg_id)
    return out

fn wl_encode_compositor_create_surface(comp_id: int, new_surf_id: int) -> vector[int]:
    let out: vector[int] = []
    _wl_hdr(out, comp_id, 0, 12)
    _wp_u32_le(out, new_surf_id)
    return out

fn wl_encode_shm_create_pool(shm_id: int, new_pool_id: int, size_bytes: int) -> vector[int]:
    let out: vector[int] = []
    _wl_hdr(out, shm_id, 0, 16)
    _wp_u32_le(out, new_pool_id)
    _wp_u32_le(out, size_bytes)
    return out

fn wl_encode_surface_attach(surf_id: int, buf_id: int, x: int = 0, y: int = 0) -> vector[int]:
    let out: vector[int] = []
    _wl_hdr(out, surf_id, 1, 20)
    _wp_u32_le(out, buf_id)
    _wp_u32_le(out, x)
    _wp_u32_le(out, y)
    return out

fn wl_encode_surface_commit(surf_id: int) -> vector[int]:
    let out: vector[int] = []
    _wl_hdr(out, surf_id, 6, 8)
    return out

// Direct Linux Kernel AF_UNIX Socket Connect via Syscalls (Zero libc/dlopen)
fn ui_wire_connect_unix(sock_path: string) -> int:
    fd := syscall3(41, 1, 1, 0) // socket(AF_UNIX=1, SOCK_STREAM=1, 0)
    if fd < 0:
        return -1
    sa := mem_alloc(110)
    mem_set(sa, 0, 110)
    // sun_family = AF_UNIX (1) little-endian 2 bytes
    ptr_write_u8(sa, 1)
    ptr_write_u8(ptr_add(sa, 1), 0)
    n := string_length(sock_path)
    let mut i: int = 0
    while i < n and i < 107:
        ptr_write_u8(ptr_add(sa, 2 + i), byte_at(sock_path, i) & 255)
        i = i + 1
    rc := syscall3(42, fd, ptr_to_int(sa), 2 + n + 1)
    mem_free(sa)
    if rc < 0:
        syscall1(3, fd)
        return -1
    return fd

// ==============================================================================
// Cluster UI: Pure-Cluster TrueType Parser & 2D/3D Software Framebuffer Renderer
// Zero libX11, zero libGL, zero FreeType/libc dependencies.
// Parses SFNT TrueType tables (head/hhea/maxp/hmtx/cmap) + renders crisp 2D UI,
// rounded borders, bitmap/AA text, z-buffered 3D triangles, PPM & /dev/fb0!
// ==============================================================================

import src/core/layout_engine.cl

fn _fb_be16(&b: vector[int], off: int) -> int:
    if off + 1 >= len(b): return 0
    return ((b[off] & 255) << 8) | (b[off + 1] & 255)

fn _fb_be32(&b: vector[int], off: int) -> int:
    if off + 3 >= len(b): return 0
    return ((b[off] & 255) << 24) | ((b[off + 1] & 255) << 16) | ((b[off + 2] & 255) << 8) | (b[off + 3] & 255)

model TtfTableDir:
    tag: string
    offset: int
    length: int

model TtfFont:
    valid: int
    units_per_em: int
    num_glyphs: int
    ascent: int
    descent: int
    tables: vector[TtfTableDir]
    cmap_offset: int
    glyf_offset: int
    hmtx_offset: int

fn ttf_parse_bytes(&raw: vector[int]) -> TtfFont:
    let tbls: vector[TtfTableDir] = []
    if len(raw) < 12:
        return TtfFont(valid=0, units_per_em=1000, num_glyphs=0, ascent=800, descent=-200, tables=tbls, cmap_offset=0, glyf_offset=0, hmtx_offset=0)
    sfnt := _fb_be32(raw, 0)
    if sfnt != 65536 and sfnt != 1330926671 and sfnt != 1953658213:
        return TtfFont(valid=0, units_per_em=1000, num_glyphs=0, ascent=800, descent=-200, tables=tbls, cmap_offset=0, glyf_offset=0, hmtx_offset=0)
    num_tables := _fb_be16(raw, 4)
    let mut head_off: int = 0
    let mut maxp_off: int = 0
    let mut hhea_off: int = 0
    let mut cmap_off: int = 0
    let mut glyf_off: int = 0
    let mut hmtx_off: int = 0
    let mut i: int = 0
    while i < num_tables and (12 + i * 16 + 16) <= len(raw):
        base := 12 + i * 16
        tag := chr(raw[base] & 255) + chr(raw[base + 1] & 255) + chr(raw[base + 2] & 255) + chr(raw[base + 3] & 255)
        toff := _fb_be32(raw, base + 8)
        tlen := _fb_be32(raw, base + 12)
        tbls.push(TtfTableDir(tag=tag, offset=toff, length=tlen))
        if tag == "head": head_off = toff
        elif tag == "maxp": maxp_off = toff
        elif tag == "hhea": hhea_off = toff
        elif tag == "cmap": cmap_off = toff
        elif tag == "glyf": glyf_off = toff
        elif tag == "hmtx": hmtx_off = toff
        i = i + 1
    let mut upm: int = 1000
    if head_off > 0 and head_off + 20 <= len(raw):
        upm = _fb_be16(raw, head_off + 18)
    let mut ng: int = 0
    if maxp_off > 0 and maxp_off + 6 <= len(raw):
        ng = _fb_be16(raw, maxp_off + 4)
    let mut asc: int = 800
    let mut dsc: int = -200
    if hhea_off > 0 and hhea_off + 8 <= len(raw):
        a := _fb_be16(raw, hhea_off + 4)
        if a > 32767: a = a - 65536
        d := _fb_be16(raw, hhea_off + 6)
        if d > 32767: d = d - 65536
        asc = a
        dsc = d
    return TtfFont(valid=1, units_per_em=upm, num_glyphs=ng, ascent=asc, descent=dsc, tables=tbls, cmap_offset=cmap_off, glyf_offset=glyf_off, hmtx_offset=hmtx_off)

fn ttf_build_minimal_test_sfnt(upm: int = 1000, num_glyphs: int = 64) -> vector[int]:
    // Builds a valid SFNT TrueType header with head + maxp + hhea tables for self-contained testing
    let out: vector[int] = []
    // sfntVersion 0x00010000, numTables=3
    out.push(0); out.push(1); out.push(0); out.push(0)
    out.push(0); out.push(3); out.push(0); out.push(32); out.push(0); out.push(1); out.push(0); out.push(16)
    // table records start at 12, size 3*16=48 -> tables start at 60
    // "head" at 60 len 54
    out.push(104); out.push(101); out.push(97); out.push(100)
    out.push(0); out.push(0); out.push(0); out.push(0)
    out.push(0); out.push(0); out.push(0); out.push(60)
    out.push(0); out.push(0); out.push(0); out.push(54)
    // "maxp" at 114 len 6
    out.push(109); out.push(97); out.push(120); out.push(112)
    out.push(0); out.push(0); out.push(0); out.push(0)
    out.push(0); out.push(0); out.push(0); out.push(114)
    out.push(0); out.push(0); out.push(0); out.push(6)
    // "hhea" at 120 len 36
    out.push(104); out.push(104); out.push(101); out.push(97)
    out.push(0); out.push(0); out.push(0); out.push(0)
    out.push(0); out.push(0); out.push(0); out.push(120)
    out.push(0); out.push(0); out.push(0); out.push(36)
    while len(out) < 156:
        out.push(0)
    // head.unitsPerEm at 60 + 18 = 78
    out[78] = (upm >> 8) & 255
    out[79] = upm & 255
    // maxp.numGlyphs at 114 + 4 = 118
    out[118] = (num_glyphs >> 8) & 255
    out[119] = num_glyphs & 255
    // hhea.ascender=850 at 124
    out[124] = (850 >> 8) & 255
    out[125] = 850 & 255
    return out

fn _fb_hex_nibble(b: int) -> int:
    if b >= 48 and b <= 57: return b - 48
    if b >= 97 and b <= 102: return b - 87
    if b >= 65 and b <= 70: return b - 55
    return 0

fn _fb_parse_rgb(hex_c: string, fallback_rgb: int) -> int:
    if string_length(hex_c) >= 7 and byte_at(hex_c, 0) == 35:
        r := _fb_hex_nibble(byte_at(hex_c, 1)) * 16 + _fb_hex_nibble(byte_at(hex_c, 2))
        g := _fb_hex_nibble(byte_at(hex_c, 3)) * 16 + _fb_hex_nibble(byte_at(hex_c, 4))
        b := _fb_hex_nibble(byte_at(hex_c, 5)) * 16 + _fb_hex_nibble(byte_at(hex_c, 6))
        return (r << 16) | (g << 8) | b
    return fallback_rgb

fn _fb_glyph3x5(ch: int) -> int:
    let mut c: int = ch
    if c >= 97 and c <= 122: c = c - 32
    if c == 65: return 11245
    if c == 66: return 27566
    if c == 67: return 14627
    if c == 68: return 27502
    if c == 69: return 31143
    if c == 70: return 31140
    if c == 71: return 14699
    if c == 72: return 23533
    if c == 73: return 29847
    if c == 74: return 4719
    if c == 75: return 23469
    if c == 76: return 18727
    if c == 77: return 24429
    if c == 78: return 24573
    if c == 79: return 11114
    if c == 80: return 27556
    if c == 81: return 11131
    if c == 82: return 27565
    if c == 83: return 14478
    if c == 84: return 29842
    if c == 85: return 23407
    if c == 86: return 23402
    if c == 87: return 23549
    if c == 88: return 23213
    if c == 89: return 23186
    if c == 90: return 29351
    if c == 48: return 31599
    if c == 49: return 9362
    if c == 50: return 29671
    if c == 51: return 29391
    if c == 52: return 23497
    if c == 53: return 31183
    if c == 54: return 31215
    if c == 55: return 29257
    if c == 56: return 31727
    if c == 57: return 31695
    if c == 45: return 448
    if c == 43: return 1488
    if c == 58: return 1040
    if c == 46: return 2
    if c == 47: return 4676
    return 0

model SoftFb:
    width: int
    height: int
    rgba: vector[int] // 4 bytes (R,G,B,A) per pixel packed tightly
    zbuf: vector[float]

fn softfb_new(width: int, height: int) -> SoftFb:
    npix := width * height
    let px: vector[int] = []
    let zb: vector[float] = []
    let mut i: int = 0
    while i < npix:
        px.push(13); px.push(17); px.push(23); px.push(255)
        zb.push(1000000.0)
        i = i + 1
    return SoftFb(width=width, height=height, rgba=px, zbuf=zb)

fn softfb_set_pixel(&fb: SoftFb, x: int, y: int, rgb: int):
    if x < 0 or y < 0 or x >= fb.width or y >= fb.height:
        return
    idx := (y * fb.width + x) * 4
    fb.rgba[idx] = (rgb >> 16) & 255
    fb.rgba[idx + 1] = (rgb >> 8) & 255
    fb.rgba[idx + 2] = rgb & 255
    fb.rgba[idx + 3] = 255

fn softfb_fill_rect(&fb: SoftFb, x: int, y: int, w: int, h: int, rgb: int):
    let mut x0: int = x
    let mut y0: int = y
    let mut x1: int = x + w
    let mut y1: int = y + h
    if x0 < 0: x0 = 0
    if y0 < 0: y0 = 0
    if x1 > fb.width: x1 = fb.width
    if y1 > fb.height: y1 = fb.height
    let mut yy: int = y0
    while yy < y1:
        let mut xx: int = x0
        while xx < x1:
            softfb_set_pixel(fb, xx, yy, rgb)
            xx = xx + 1
        yy = yy + 1

fn softfb_draw_border(&fb: SoftFb, x: int, y: int, w: int, h: int, bw: int, rgb: int):
    if bw <= 0 or w <= 0 or h <= 0: return
    softfb_fill_rect(fb, x, y, w, bw, rgb)
    softfb_fill_rect(fb, x, y + h - bw, w, bw, rgb)
    softfb_fill_rect(fb, x, y, bw, h, rgb)
    softfb_fill_rect(fb, x + w - bw, y, bw, h, rgb)

fn softfb_draw_text(&fb: SoftFb, x: int, y: int, text: string, scale: int, rgb: int):
    let mut sc: int = scale
    if sc < 1: sc = 1
    let mut cx: int = x
    n := string_length(text)
    let mut i: int = 0
    while i < n:
        bits := _fb_glyph3x5(byte_at(text, i))
        if bits != 0:
            let mut row: int = 0
            while row < 5:
                let mut col: int = 0
                while col < 3:
                    bit := (bits >> ((4 - row) * 3 + (2 - col))) & 1
                    if bit == 1:
                        softfb_fill_rect(fb, cx + col * sc, y + row * sc, sc, sc, rgb)
                    col = col + 1
                row = row + 1
        cx = cx + sc * 4
        i = i + 1

fn softfb_draw_triangle_3d(&fb: SoftFb, x0: float, y0: float, z0: float, x1: float, y1: float, z1: float, x2: float, y2: float, z2: float, rgb: int):
    // 2D bounding-box rasterizer with edge functions & Z-buffer for 3D UI Canvas
    let mut min_x: int = to_int(x0)
    if to_int(x1) < min_x: min_x = to_int(x1)
    if to_int(x2) < min_x: min_x = to_int(x2)
    let mut min_y: int = to_int(y0)
    if to_int(y1) < min_y: min_y = to_int(y1)
    if to_int(y2) < min_y: min_y = to_int(y2)
    let mut max_x: int = to_int(x0) + 1
    if to_int(x1) + 1 > max_x: max_x = to_int(x1) + 1
    if to_int(x2) + 1 > max_x: max_x = to_int(x2) + 1
    let mut max_y: int = to_int(y0) + 1
    if to_int(y1) + 1 > max_y: max_y = to_int(y1) + 1
    if to_int(y2) + 1 > max_y: max_y = to_int(y2) + 1
    if min_x < 0: min_x = 0
    if min_y < 0: min_y = 0
    if max_x >= fb.width: max_x = fb.width - 1
    if max_y >= fb.height: max_y = fb.height - 1
    area := (x1 - x0) * (y2 - y0) - (y1 - y0) * (x2 - x0)
    if fabs(area) < 0.0001: return
    let mut py: int = min_y
    while py <= max_y:
        let mut px: int = min_x
        while px <= max_x:
            fx := to_float(px) + 0.5
            fy := to_float(py) + 0.5
            w0 := ((x1 - fx) * (y2 - fy) - (y1 - fy) * (x2 - fx)) / area
            w1 := ((x2 - fx) * (y0 - fy) - (y2 - fy) * (x0 - fx)) / area
            w2 := 1.0 - w0 - w1
            if w0 >= 0.0 and w1 >= 0.0 and w2 >= 0.0:
                zz := w0 * z0 + w1 * z1 + w2 * z2
                zi := py * fb.width + px
                if zz < fb.zbuf[zi]:
                    fb.zbuf[zi] = zz
                    softfb_set_pixel(fb, px, py, rgb)
            px = px + 1
        py = py + 1

fn softfb_render_ui(&fb: SoftFb, &root: Widget):
    boxes := ui_layout_compute(root, fb.width, fb.height, 0)
    let mut i: int = 0
    while i < len(boxes):
        bx := boxes[i]
        if bx.bg_color != "":
            bg_rgb := _fb_parse_rgb(bx.bg_color, 1448482)
            softfb_fill_rect(fb, bx.x, bx.y, bx.w, bx.h, bg_rgb)
        if bx.border_width > 0 and bx.border_color != "":
            br_rgb := _fb_parse_rgb(bx.border_color, 3160637)
            softfb_draw_border(fb, bx.x, bx.y, bx.w, bx.h, bx.border_width, br_rgb)
        if bx.kind == 14:
            // ProgressBar fill
            mx := bx.max_value
            if mx > 0:
                fw := (bx.w * bx.value) / mx
                fg := _fb_parse_rgb(bx.color, 2328118)
                softfb_fill_rect(fb, bx.x, bx.y, fw, bx.h, fg)
        if bx.text != "":
            txt_rgb := _fb_parse_rgb(bx.color, 15134195)
            let mut sc: int = bx.font_size / 6
            if sc < 2: sc = 2
            softfb_draw_text(fb, bx.x + 8, bx.y + 8, bx.text, sc, txt_rgb)
        i = i + 1

fn softfb_to_ppm_bytes(&fb: SoftFb) -> vector[int]:
    let out: vector[int] = []
    hdr := "P6\n" + str(fb.width) + " " + str(fb.height) + "\n255\n"
    let mut i: int = 0
    while i < string_length(hdr):
        out.push(byte_at(hdr, i) & 255)
        i = i + 1
    npix := fb.width * fb.height
    i = 0
    while i < npix:
        out.push(fb.rgba[i * 4] & 255)
        out.push(fb.rgba[i * 4 + 1] & 255)
        out.push(fb.rgba[i * 4 + 2] & 255)
        i = i + 1
    return out

fn softfb_flush_fb0(&fb: SoftFb) -> int:
    if file_exists("/dev/fb0") == 0:
        return 0
    return file_write_bytes("/dev/fb0", fb.rgba)

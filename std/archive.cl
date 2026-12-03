// Cluster Standard Library: Pure-Cluster TAR (USTAR) & PKZIP Archives (std/archive.cl)
// Zero external tar/unzip/libz dependencies — built on std/compress.cl.

import "std/compress.cl"

fn _arch_write_u16_le(&out: vector[int], v: int):
    list_push(out, v & 255)
    list_push(out, (v >> 8) & 255)

fn _arch_write_u32_le(&out: vector[int], v: int):
    list_push(out, v & 255)
    list_push(out, (v >> 8) & 255)
    list_push(out, (v >> 16) & 255)
    list_push(out, (v >> 24) & 255)

fn _arch_read_u16_le(&b: vector[int], off: int) -> int:
    return (b[(off)] & 255) | ((b[(off + 1)] & 255) << 8)

fn _arch_read_u32_le(&b: vector[int], off: int) -> int:
    b0 := b[(off)] & 255
    b1 := b[(off + 1)] & 255
    b2 := b[(off + 2)] & 255
    b3 := b[(off + 3)] & 255
    return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)

fn _tar_put_str(&hdr: vector[int], off: int, maxlen: int, s: string):
    n := string_length(s)
    if n > maxlen:
        n = maxlen
    i := 0
    while i < n:
        hdr[(off + i)] = byte_at(s, i) & 255
        i = i + 1

fn _tar_put_octal(&hdr: vector[int], off: int, width: int, val: int):
    i := width - 2
    v := val
    while i >= 0:
        hdr[(off + i)] = 48 + (v & 7)
        v = v >> 3
        i = i - 1
    hdr[(off + width - 1)] = 0

fn _tar_read_str(&b: vector[int], off: int, maxlen: int) -> string:
    ln := 0
    while ln < maxlen and (b[(off + ln)] & 255) != 0:
        ln = ln + 1
    if ln == 0:
        return ""
    raw := mem_alloc(ln + 1)
    i := 0
    while i < ln:
        unsafe:
            ptr_write_u8(ptr_add(raw, i), b[(off + i)] & 255)
        i = i + 1
    unsafe:
        ptr_write_u8(ptr_add(raw, ln), 0)
    s := str_from_parts(raw, ln)
    mem_free(raw)
    return s

fn _tar_read_octal(&b: vector[int], off: int, width: int) -> int:
    i := 0
    while i < width and (b[(off + i)] == 32 or b[(off + i)] == 0):
        i = i + 1
    v := 0
    while i < width:
        c := b[(off + i)] & 255
        if c < 48 or c > 55:
            break
        v = (v << 3) | (c - 48)
        i = i + 1
    return v

fn tar_pack(&names: vector[string], &contents: vector[string]) -> vector[int]:
    out := vector[int]()
    nf := list_size(names)
    nc := list_size(contents)
    if nc < nf:
        nf = nc
    fi := 0
    while fi < nf:
        hdr := vector[int]()
        hi := 0
        while hi < 512:
            list_push(hdr, 0)
            hi = hi + 1
        name := names[(fi)]
        body := contents[(fi)]
        blen := string_length(body)
        _tar_put_str(hdr, 0, 100, name)
        _tar_put_octal(hdr, 100, 8, 420)  // 0644
        _tar_put_octal(hdr, 108, 8, 0)    // uid
        _tar_put_octal(hdr, 116, 8, 0)    // gid
        _tar_put_octal(hdr, 124, 12, blen)
        _tar_put_octal(hdr, 136, 12, 0)   // mtime
        // Checksum field filled with spaces during computation
        ci := 0
        while ci < 8:
            hdr[(148 + ci)] = 32
            ci = ci + 1
        hdr[(156)] = 48 // '0' regular file
        _tar_put_str(hdr, 257, 6, "ustar")
        hdr[(263)] = 48
        hdr[(264)] = 48

        chk := 0
        hi = 0
        while hi < 512:
            chk = chk + (hdr[(hi)] & 255)
            hi = hi + 1
        _tar_put_octal(hdr, 148, 7, chk)
        hdr[(155)] = 32

        hi = 0
        while hi < 512:
            list_push(out, hdr[(hi)])
            hi = hi + 1
        bi := 0
        while bi < blen:
            list_push(out, byte_at(body, bi) & 255)
            bi = bi + 1
        rem := blen & 511
        if rem != 0:
            pad := 512 - rem
            pi := 0
            while pi < pad:
                list_push(out, 0)
                pi = pi + 1
        fi = fi + 1

    // End-of-archive: two zero 512-byte blocks
    zi := 0
    while zi < 1024:
        list_push(out, 0)
        zi = zi + 1
    return out

fn tar_unpack(&data: vector[int], &names_out: vector[string], &contents_out: vector[string]) -> int:
    pos := 0
    n := list_size(data)
    count := 0
    while pos + 512 <= n:
        all_zero := 1
        zi := 0
        while zi < 512:
            if (data[(pos + zi)] & 255) != 0:
                all_zero = 0
                zi = 512
            zi = zi + 1
        if all_zero == 1:
            break
        name := _tar_read_str(data, pos, 100)
        pref := _tar_read_str(data, pos + 345, 155)
        if pref != "":
            name = pref + "/" + name
        fsize := _tar_read_octal(data, pos + 124, 12)
        tflag := data[(pos + 156)] & 255
        pos = pos + 512
        if pos + fsize > n:
            break
        if tflag == 48 or tflag == 0:
            fb := vector[int]()
            bi := 0
            while bi < fsize:
                list_push(fb, data[(pos + bi)] & 255)
                bi = bi + 1
            list_push(names_out, name)
            list_push(contents_out, cmp_bytes_to_str(fb))
            count = count + 1
        blocks := (fsize + 511) / 512
        pos = pos + (blocks * 512)
    return count

fn targz_pack(&names: vector[string], &contents: vector[string]) -> vector[int]:
    tb := tar_pack(names, contents)
    return gzip_compress(tb)

fn targz_unpack(&tgz: vector[int], &names_out: vector[string], &contents_out: vector[string]) -> int:
    raw := gzip_decompress(tgz)
    return tar_unpack(raw, names_out, contents_out)

// --- PKZIP Archive Codec (with DEFLATE method 8 + STORE fallback) ---
fn zip_pack(&names: vector[string], &contents: vector[string]) -> vector[int]:
    out := vector[int]()
    cd := vector[int]()
    nf := list_size(names)
    nc := list_size(contents)
    if nc < nf:
        nf = nc
    fi := 0
    while fi < nf:
        name := names[(fi)]
        body := contents[(fi)]
        nlen := string_length(name)
        raw := cmp_str_to_bytes(body)
        rlen := list_size(raw)
        crc := crc32(raw)
        comp := deflate_compress(raw)
        method := 8
        if list_size(comp) >= rlen:
            comp = raw
            method = 0
        clen := list_size(comp)
        loc_off := list_size(out)

        // Local File Header (0x04034B50)
        _arch_write_u32_le(out, 67324752)
        _arch_write_u16_le(out, 20)
        _arch_write_u16_le(out, 0)
        _arch_write_u16_le(out, method)
        _arch_write_u16_le(out, 0)
        _arch_write_u16_le(out, 0)
        _arch_write_u32_le(out, crc)
        _arch_write_u32_le(out, clen)
        _arch_write_u32_le(out, rlen)
        _arch_write_u16_le(out, nlen)
        _arch_write_u16_le(out, 0)
        ni := 0
        while ni < nlen:
            list_push(out, byte_at(name, ni) & 255)
            ni = ni + 1
        ci := 0
        while ci < clen:
            list_push(out, comp[(ci)] & 255)
            ci = ci + 1

        // Central Directory Header (0x02014B50)
        _arch_write_u32_le(cd, 33639248)
        _arch_write_u16_le(cd, 20)
        _arch_write_u16_le(cd, 20)
        _arch_write_u16_le(cd, 0)
        _arch_write_u16_le(cd, method)
        _arch_write_u16_le(cd, 0)
        _arch_write_u16_le(cd, 0)
        _arch_write_u32_le(cd, crc)
        _arch_write_u32_le(cd, clen)
        _arch_write_u32_le(cd, rlen)
        _arch_write_u16_le(cd, nlen)
        _arch_write_u16_le(cd, 0)
        _arch_write_u16_le(cd, 0)
        _arch_write_u16_le(cd, 0)
        _arch_write_u16_le(cd, 0)
        _arch_write_u32_le(cd, 0)
        _arch_write_u32_le(cd, loc_off)
        ni = 0
        while ni < nlen:
            list_push(cd, byte_at(name, ni) & 255)
            ni = ni + 1
        fi = fi + 1

    cd_off := list_size(out)
    cd_sz := list_size(cd)
    ci := 0
    while ci < cd_sz:
        list_push(out, cd[(ci)])
        ci = ci + 1

    // End of Central Directory (0x06054B50)
    _arch_write_u32_le(out, 101010256)
    _arch_write_u16_le(out, 0)
    _arch_write_u16_le(out, 0)
    _arch_write_u16_le(out, nf)
    _arch_write_u16_le(out, nf)
    _arch_write_u32_le(out, cd_sz)
    _arch_write_u32_le(out, cd_off)
    _arch_write_u16_le(out, 0)
    return out

fn zip_unpack(&data: vector[int], &names_out: vector[string], &contents_out: vector[string]) -> int:
    n := list_size(data)
    if n < 22:
        return 0
    // Locate EOCD signature 0x06054B50 backwards
    eocd := -1
    pos := n - 22
    min_pos := n - 65558
    if min_pos < 0:
        min_pos = 0
    while pos >= min_pos:
        if _arch_read_u32_le(data, pos) == 101010256:
            eocd = pos
            break
        pos = pos - 1
    if eocd < 0:
        return 0
    entries := _arch_read_u16_le(data, eocd + 10)
    cd_off := _arch_read_u32_le(data, eocd + 16)
    p := cd_off
    count := 0
    ei := 0
    while ei < entries and p + 46 <= n:
        if _arch_read_u32_le(data, p) != 33639248:
            break
        method := _arch_read_u16_le(data, p + 10)
        exp_crc := _arch_read_u32_le(data, p + 16)
        csz := _arch_read_u32_le(data, p + 20)
        nlen := _arch_read_u16_le(data, p + 28)
        elen := _arch_read_u16_le(data, p + 30)
        clen := _arch_read_u16_le(data, p + 32)
        loc_off := _arch_read_u32_le(data, p + 42)
        if p + 46 + nlen <= n and loc_off + 30 <= n:
            if _arch_read_u32_le(data, loc_off) == 67324752:
                lnlen := _arch_read_u16_le(data, loc_off + 26)
                lelen := _arch_read_u16_le(data, loc_off + 28)
                d_start := loc_off + 30 + lnlen + lelen
                if d_start + csz <= n:
                    comp := vector[int]()
                    di := 0
                    while di < csz:
                        list_push(comp, data[(d_start + di)] & 255)
                        di = di + 1
                    raw := vector[int]()
                    if method == 0:
                        raw = comp
                    elif method == 8:
                        raw = deflate_decompress(comp)
                    if crc32(raw) == exp_crc:
                        list_push(names_out, _tar_read_str(data, p + 46, nlen))
                        list_push(contents_out, cmp_bytes_to_str(raw))
                        count = count + 1
        p = p + 46 + nlen + elen + clen
        ei = ei + 1
    return count

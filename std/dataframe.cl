// Cluster Standard Library: Columnar DataFrame & Arrow-IPC Binary Codec (std/dataframe.cl)
// Pure Cluster: columnar storage (int / float / string columns), CSV load, filter,
// select, sort, group-by aggregations, and native binary IPC serialization.

import "std/csv"

model DfColumn:
    name: string := ""
    dtype: int := 0       // 0=INT, 1=FLOAT, 2=STRING
    iv: vector[int]
    fv: vector[float]
    sv: vector[string]

model DataFrame:
    cols: vector[DfColumn]
    nrows: int := 0

fn df_new() -> DataFrame:
    df := DataFrame()
    df.cols = vector[DfColumn]()
    df.nrows = 0
    return df

fn df_add_int_col(&df: DataFrame, name: string, &vals: vector[int]):
    c := DfColumn(name=name, dtype=0)
    c.iv = vector[int]()
    i := 0
    while i < list_size(vals):
        list_push(c.iv, vals[(i)])
        i = i + 1
    c.fv = vector[float]()
    c.sv = vector[string]()
    if list_size(c.iv) > df.nrows:
        df.nrows = list_size(c.iv)
    list_push(df.cols, c)

fn df_add_float_col(&df: DataFrame, name: string, &vals: vector[float]):
    c := DfColumn(name=name, dtype=1)
    c.iv = vector[int]()
    c.fv = vector[float]()
    i := 0
    while i < list_size(vals):
        list_push(c.fv, vals[(i)])
        i = i + 1
    c.sv = vector[string]()
    if list_size(c.fv) > df.nrows:
        df.nrows = list_size(c.fv)
    list_push(df.cols, c)

fn df_add_str_col(&df: DataFrame, name: string, &vals: vector[string]):
    c := DfColumn(name=name, dtype=2)
    c.iv = vector[int]()
    c.fv = vector[float]()
    c.sv = vector[string]()
    i := 0
    while i < list_size(vals):
        list_push(c.sv, vals[(i)])
        i = i + 1
    if list_size(c.sv) > df.nrows:
        df.nrows = list_size(c.sv)
    list_push(df.cols, c)

fn df_col_index(&df: DataFrame, name: string) -> int:
    i := 0
    while i < list_size(df.cols):
        if df.cols[(i)].name == name:
            return i
        i = i + 1
    return -1

fn _df_is_int_str(s: string) -> int:
    n := string_length(s)
    if n == 0:
        return 0
    i := 0
    if (byte_at(s, 0) & 255) == 45:
        if n == 1: return 0
        i = 1
    while i < n:
        b := byte_at(s, i) & 255
        if b < 48 or b > 57:
            return 0
        i = i + 1
    return 1

fn _df_is_float_str(s: string) -> int:
    n := string_length(s)
    if n == 0:
        return 0
    i := 0
    if (byte_at(s, 0) & 255) == 45:
        if n == 1: return 0
        i = 1
    dots := 0
    digs := 0
    while i < n:
        b := byte_at(s, i) & 255
        if b == 46:
            dots = dots + 1
            if dots > 1: return 0
        elif b >= 48 and b <= 57:
            digs = digs + 1
        else:
            return 0
        i = i + 1
    if digs > 0 and dots == 1:
        return 1
    return 0

fn df_from_csv(text: string, delim: int = 44) -> DataFrame:
    tbl := csv_parse_headers(text, delim)
    df := df_new()
    ncols := list_size(tbl.headers)
    nrows := list_size(tbl.rows)
    ci := 0
    while ci < ncols:
        hdr := tbl.headers[(ci)]
        // Detect column type
        is_int := 1
        is_flt := 1
        if nrows == 0:
            is_int = 0
            is_flt = 0
        ri := 0
        while ri < nrows:
            row := tbl.rows[(ri)]
            cell := ""
            if ci < list_size(row):
                cell = row[(ci)]
            if _df_is_int_str(cell) == 0:
                is_int = 0
                if _df_is_float_str(cell) == 0:
                    is_flt = 0
            ri = ri + 1
        if is_int == 1:
            iv := vector[int]()
            ri = 0
            while ri < nrows:
                row := tbl.rows[(ri)]
                list_push(iv, to_int(row[(ci)]))
                ri = ri + 1
            df_add_int_col(df, hdr, iv)
        elif is_flt == 1:
            fv := vector[float]()
            ri = 0
            while ri < nrows:
                row := tbl.rows[(ri)]
                list_push(fv, to_float(row[(ci)]))
                ri = ri + 1
            df_add_float_col(df, hdr, fv)
        else:
            sv := vector[string]()
            ri = 0
            while ri < nrows:
                row := tbl.rows[(ri)]
                cell2 := ""
                if ci < list_size(row): cell2 = row[(ci)]
                list_push(sv, cell2)
                ri = ri + 1
            df_add_str_col(df, hdr, sv)
        ci = ci + 1
    df.nrows = nrows
    return df

fn df_select(&df: DataFrame, &col_names: vector[string]) -> DataFrame:
    out := df_new()
    ci := 0
    while ci < list_size(col_names):
        idx := df_col_index(df, col_names[(ci)])
        if idx >= 0:
            list_push(out.cols, df.cols[(idx)])
        ci = ci + 1
    out.nrows = df.nrows
    return out

fn df_take_rows(&df: DataFrame, &row_idxs: vector[int]) -> DataFrame:
    out := df_new()
    ci := 0
    while ci < list_size(df.cols):
        src := df.cols[(ci)]
        nc := DfColumn(name=src.name, dtype=src.dtype)
        nc.iv = vector[int]()
        nc.fv = vector[float]()
        nc.sv = vector[string]()
        ri := 0
        while ri < list_size(row_idxs):
            idx := row_idxs[(ri)]
            if src.dtype == 0:
                list_push(nc.iv, src.iv[(idx)])
            elif src.dtype == 1:
                list_push(nc.fv, src.fv[(idx)])
            else:
                list_push(nc.sv, src.sv[(idx)])
            ri = ri + 1
        list_push(out.cols, nc)
        ci = ci + 1
    out.nrows = list_size(row_idxs)
    return out

fn df_filter_int_gt(&df: DataFrame, col_name: string, val: int) -> DataFrame:
    cidx := df_col_index(df, col_name)
    if cidx < 0:
        return df_new()
    col := df.cols[(cidx)]
    keep := vector[int]()
    ri := 0
    while ri < df.nrows:
        if col.iv[(ri)] > val:
            list_push(keep, ri)
        ri = ri + 1
    return df_take_rows(df, keep)

fn df_filter_str_eq(&df: DataFrame, col_name: string, val: string) -> DataFrame:
    cidx := df_col_index(df, col_name)
    if cidx < 0:
        return df_new()
    col := df.cols[(cidx)]
    keep := vector[int]()
    ri := 0
    while ri < df.nrows:
        if col.sv[(ri)] == val:
            list_push(keep, ri)
        ri = ri + 1
    return df_take_rows(df, keep)

fn df_sort_by(&df: DataFrame, col_name: string, desc: int = 0) -> DataFrame:
    cidx := df_col_index(df, col_name)
    if cidx < 0 or df.nrows <= 1:
        return df
    col := df.cols[(cidx)]
    order := vector[int]()
    ri := 0
    while ri < df.nrows:
        list_push(order, ri)
        ri = ri + 1
    // Insertion/merge step preserving stability
    i := 1
    while i < df.nrows:
        key_idx := order[(i)]
        j := i - 1
        while j >= 0:
            oj := order[(j)]
            swap_it := 0
            if col.dtype == 0:
                if desc == 0 and col.iv[(oj)] > col.iv[(key_idx)]: swap_it = 1
                elif desc == 1 and col.iv[(oj)] < col.iv[(key_idx)]: swap_it = 1
            elif col.dtype == 1:
                if desc == 0 and col.fv[(oj)] > col.fv[(key_idx)]: swap_it = 1
                elif desc == 1 and col.fv[(oj)] < col.fv[(key_idx)]: swap_it = 1
            else:
                if desc == 0 and col.sv[(oj)] > col.sv[(key_idx)]: swap_it = 1
                elif desc == 1 and col.sv[(oj)] < col.sv[(key_idx)]: swap_it = 1
            if swap_it == 1:
                order[(j + 1)] = oj
                j = j - 1
            else:
                j = -1
        order[(j + 1)] = key_idx
        i = i + 1
    return df_take_rows(df, order)

fn df_group_sum(&df: DataFrame, key_col: string, val_col: string) -> DataFrame:
    out := df_new()
    kidx := df_col_index(df, key_col)
    vidx := df_col_index(df, val_col)
    if kidx < 0 or vidx < 0:
        return out
    kc := df.cols[(kidx)]
    vc := df.cols[(vidx)]
    keys := vector[string]()
    sums_i := vector[int]()
    sums_f := vector[float]()
    ri := 0
    while ri < df.nrows:
        kval := ""
        if kc.dtype == 2: kval = kc.sv[(ri)]
        elif kc.dtype == 0: kval = to_text(kc.iv[(ri)])
        else: kval = to_text(kc.fv[(ri)])
        found := -1
        ki := 0
        while ki < list_size(keys):
            if keys[(ki)] == kval:
                found = ki
                ki = list_size(keys)
            ki = ki + 1
        if found < 0:
            list_push(keys, kval)
            if vc.dtype == 1:
                list_push(sums_f, vc.fv[(ri)])
            else:
                list_push(sums_i, vc.iv[(ri)])
        else:
            if vc.dtype == 1:
                sums_f[(found)] = sums_f[(found)] + vc.fv[(ri)]
            else:
                sums_i[(found)] = sums_i[(found)] + vc.iv[(ri)]
        ri = ri + 1
    df_add_str_col(out, key_col, keys)
    if vc.dtype == 1:
        df_add_float_col(out, val_col + "_sum", sums_f)
    else:
        df_add_int_col(out, val_col + "_sum", sums_i)
    return out

// Arrow-style IPC Binary Codec ("CLIP" v1 header + columnar buffers)
fn _df_push_u32(&out: vector[int], v: int):
    list_push(out, v & 255)
    list_push(out, (v >> 8) & 255)
    list_push(out, (v >> 16) & 255)
    list_push(out, (v >> 24) & 255)

fn _df_push_u64(&out: vector[int], v: int):
    _df_push_u32(out, v & 4294967295)
    _df_push_u32(out, (v >> 32) & 4294967295)

fn _df_read_u32(&b: vector[int], &pos: vector[int]) -> int:
    p := pos[(0)]
    pos[(0)] = p + 4
    return (b[(p)] & 255) | ((b[(p + 1)] & 255) << 8) | ((b[(p + 2)] & 255) << 16) | ((b[(p + 3)] & 255) << 24)

fn _df_read_u64(&b: vector[int], &pos: vector[int]) -> int:
    lo := _df_read_u32(b, pos)
    hi := _df_read_u32(b, pos)
    return lo | (hi << 32)

fn _df_push_str(&out: vector[int], s: string):
    n := string_length(s)
    _df_push_u32(out, n)
    i := 0
    while i < n:
        list_push(out, byte_at(s, i) & 255)
        i = i + 1

fn _df_read_str(&b: vector[int], &pos: vector[int]) -> string:
    ln := _df_read_u32(b, pos)
    if ln <= 0:
        return ""
    raw := mem_alloc(ln + 1)
    i := 0
    p := pos[(0)]
    while i < ln:
        unsafe:
            ptr_write_u8(ptr_add(raw, i), b[(p + i)] & 255)
        i = i + 1
    unsafe:
        ptr_write_u8(ptr_add(raw, ln), 0)
    pos[(0)] = p + ln
    s := str_from_parts(raw, ln)
    cloned := "" + s
    mem_free(raw)
    return cloned

fn df_to_ipc(&df: DataFrame) -> vector[int]:
    // Magic "CLIP" (67, 76, 73, 80) + ncols + nrows
    out := [67, 76, 73, 80]
    _df_push_u32(out, list_size(df.cols))
    _df_push_u32(out, df.nrows)
    ci := 0
    while ci < list_size(df.cols):
        col := df.cols[(ci)]
        _df_push_str(out, col.name)
        _df_push_u32(out, col.dtype)
        ri := 0
        while ri < df.nrows:
            if col.dtype == 0:
                _df_push_u64(out, col.iv[(ri)])
            elif col.dtype == 1:
                _df_push_str(out, to_text(col.fv[(ri)]))
            else:
                _df_push_str(out, col.sv[(ri)])
            ri = ri + 1
        ci = ci + 1
    return out

fn df_from_ipc(&b: vector[int]) -> DataFrame:
    df := df_new()
    if list_size(b) < 12:
        return df
    if (b[(0)] & 255) != 67 or (b[(1)] & 255) != 76 or (b[(2)] & 255) != 73 or (b[(3)] & 255) != 80:
        return df
    pos := [4]
    ncols := _df_read_u32(b, pos)
    nrows := _df_read_u32(b, pos)
    ci := 0
    while ci < ncols:
        nm := _df_read_str(b, pos)
        dt := _df_read_u32(b, pos)
        if dt == 0:
            iv := vector[int]()
            ri := 0
            while ri < nrows:
                list_push(iv, _df_read_u64(b, pos))
                ri = ri + 1
            df_add_int_col(df, nm, iv)
        elif dt == 1:
            fv := vector[float]()
            ri := 0
            while ri < nrows:
                list_push(fv, to_float(_df_read_str(b, pos)))
                ri = ri + 1
            df_add_float_col(df, nm, fv)
        else:
            sv := vector[string]()
            ri := 0
            while ri < nrows:
                list_push(sv, _df_read_str(b, pos))
                ri = ri + 1
            df_add_str_col(df, nm, sv)
        ci = ci + 1
    df.nrows = nrows
    return df

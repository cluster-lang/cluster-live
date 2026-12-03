// ==============================================================================
// Cluster UI: Pure-Cluster Flexbox & CSS Grid Layout Engine + IME/Clipboard/Dialog
// Computes bounding boxes (UiBox) for Widget trees with Flexbox Expanded weights,
// Grid columns, Wrap reflow, ScrollView offsets, Clipboard & FileDialog helpers.
// Works across --llvm, cl run, and --static-pure (zero C dependencies).
// ==============================================================================

import src/core/model.cl

model UiBox:
    id: string
    kind: int
    x: int
    y: int
    w: int
    h: int
    text: string
    color: string
    bg_color: string
    border_color: string
    border_width: int
    border_radius: int
    font_size: int
    bold: int
    value: int
    max_value: int
    is_checked: int
    columns: int
    value_str: string

model UiClipboard:
    text: string
    mime: string

model UiImeState:
    active: int
    preedit: string
    cursor: int

model UiFileDialogSpec:
    title: string
    filter_ext: string
    selected_path: string
    is_save: int

fn ui_clipboard_new() -> UiClipboard:
    return UiClipboard(text="", mime="text/plain")

fn ui_clipboard_set(&cb: UiClipboard, s: string):
    cb.text = s

fn ui_clipboard_get(&cb: UiClipboard) -> string:
    return cb.text

fn ui_ime_new() -> UiImeState:
    return UiImeState(active=0, preedit="", cursor=0)

fn ui_ime_feed(&ime: UiImeState, ch: string):
    ime.active = 1
    ime.preedit = ime.preedit + ch
    ime.cursor = string_length(ime.preedit)

fn ui_ime_commit(&ime: UiImeState) -> string:
    out := ime.preedit
    ime.preedit = ""
    ime.cursor = 0
    ime.active = 0
    return out

fn ui_file_dialog_new(title: string, filter_ext: string = "*", is_save: int = 0) -> UiFileDialogSpec:
    return UiFileDialogSpec(title=title, filter_ext=filter_ext, selected_path="", is_save=is_save)

fn ui_file_dialog_select(&dlg: UiFileDialogSpec, path: string) -> int:
    if dlg.filter_ext != "*" and string_length(dlg.filter_ext) > 0:
        if string_contains(path, dlg.filter_ext) == 0:
            return 0
    dlg.selected_path = path
    return 1

fn _ui_est_height(&w: Widget, avail_w: int) -> int:
    if w.height > 0:
        return w.height
    k := w.kind
    pad := w.padding
    if k == 1 or k == 17 or k == 48:
        fs := 16
        if w.font_size > 0: fs = w.font_size
        return fs + 10 + pad * 2
    if k == 2 or k == 7 or k == 12 or k == 28 or k == 34:
        return 36 + pad * 2
    if k == 10:
        return 2
    if k == 14:
        return 14
    if k == 6:
        sp := 12
        if w.spacing > 0: sp = w.spacing
        return sp
    if k == 45:
        rows := len(w.options) + 1
        return rows * 28 + pad * 2
    if k == 3 or k == 29 or k == 30 or k == 11 or k == 5 or k == 18 or k == 16:
        let mut sum_h: int = pad * 2
        let mut i: int = 0
        while i < len(w.children):
            sum_h = sum_h + _ui_est_height(w.children[i], avail_w - pad * 2)
            if i + 1 < len(w.children): sum_h = sum_h + w.spacing
            i = i + 1
        if sum_h < 32: sum_h = 32
        return sum_h
    if k == 4:
        let mut mx_h: int = 36
        let mut i: int = 0
        while i < len(w.children):
            ch := _ui_est_height(w.children[i], avail_w)
            if ch > mx_h: mx_h = ch
            i = i + 1
        return mx_h + pad * 2
    if k == 25:
        cols := 2
        if w.columns > 0: cols = w.columns
        rows := (len(w.children) + cols - 1) / cols
        if rows < 1: rows = 1
        return rows * 60 + (rows - 1) * w.spacing + pad * 2
    return 40 + pad * 2

fn _ui_est_width(&w: Widget, avail_w: int) -> int:
    if w.width > 0:
        return w.width
    k := w.kind
    if k == 1:
        fs := 14
        if w.font_size > 0: fs = w.font_size
        ew := string_length(w.text) * (fs / 2 + 2) + w.padding * 2
        if ew < 24: ew = 24
        if ew > avail_w: ew = avail_w
        return ew
    if k == 2:
        ew := string_length(w.text) * 9 + 28 + w.padding * 2
        if ew < 72: ew = 72
        if ew > avail_w: ew = avail_w
        return ew
    return avail_w

fn _ui_layout_walk(&w: Widget, x: int, y: int, w_box: int, h_box: int, scroll_y: int, &out: vector[UiBox]):
    let mut bld: int = 0
    if w.bold: bld = 1
    let mut chk: int = 0
    if w.is_checked: chk = 1
    fs := 14
    if w.font_size > 0: fs = w.font_size
    out.push(UiBox(
        id=w.id, kind=w.kind, x=x, y=y, w=w_box, h=h_box,
        text=w.text, color=w.color, bg_color=w.bg_color,
        border_color=w.border_color, border_width=w.border_width,
        border_radius=w.border_radius, font_size=fs, bold=bld,
        value=w.value, max_value=w.max_value, is_checked=chk,
        columns=w.columns, value_str=w.value_str
    ))
    nc := len(w.children)
    if nc == 0:
        return
    pad := w.padding
    ix := x + pad
    let mut iy: int = y + pad
    if w.kind == 30:
        iy = iy - scroll_y
    iw := w_box - pad * 2
    ih := h_box - pad * 2
    if iw < 1: iw = 1
    if ih < 1: ih = 1
    sp := w.spacing
    k := w.kind

    if k == 4:
        // Flexbox Row / HStack with Expanded flex distribution
        let mut total_flex: int = 0
        let mut fixed_w: int = 0
        let mut i: int = 0
        while i < nc:
            if w.children[i].kind == 18 or w.children[i].flex > 0:
                fx := w.children[i].flex
                if fx <= 0: fx = 1
                total_flex = total_flex + fx
            else:
                fixed_w = fixed_w + _ui_est_width(w.children[i], iw)
            i = i + 1
        total_gaps := (nc - 1) * sp
        let mut rem_w: int = iw - fixed_w - total_gaps
        if rem_w < 0: rem_w = 0
        let mut cx: int = ix
        i = 0
        while i < nc:
            let mut cw: int = 0
            if w.children[i].kind == 18 or w.children[i].flex > 0:
                fx := w.children[i].flex
                if fx <= 0: fx = 1
                if total_flex > 0: cw = (rem_w * fx) / total_flex
            else:
                cw = _ui_est_width(w.children[i], iw)
            ch := _ui_est_height(w.children[i], cw)
            if ch > ih: ch = ih
            _ui_layout_walk(w.children[i], cx, iy, cw, ch, scroll_y, out)
            cx = cx + cw + sp
            i = i + 1
    elif k == 25:
        // CSS Grid
        cols := 2
        if w.columns > 0: cols = w.columns
        cell_w := (iw - (cols - 1) * sp) / cols
        if cell_w < 8: cell_w = 8
        rows := (nc + cols - 1) / cols
        if rows < 1: rows = 1
        cell_h := (ih - (rows - 1) * sp) / rows
        if cell_h > 80: cell_h = 80
        if cell_h < 24: cell_h = 24
        let mut i: int = 0
        while i < nc:
            r := i / cols
            c := i % cols
            gx := ix + c * (cell_w + sp)
            gy := iy + r * (cell_h + sp)
            _ui_layout_walk(w.children[i], gx, gy, cell_w, cell_h, scroll_y, out)
            i = i + 1
    elif k == 9:
        // ZStack / Overlay Stack
        let mut i: int = 0
        while i < nc:
            _ui_layout_walk(w.children[i], ix, iy, iw, ih, scroll_y, out)
            i = i + 1
    else:
        // Flexbox Column / Box / Scaffold / Card
        let mut total_flex: int = 0
        let mut fixed_h: int = 0
        let mut i: int = 0
        while i < nc:
            if w.children[i].kind == 18 or w.children[i].flex > 0:
                fx := w.children[i].flex
                if fx <= 0: fx = 1
                total_flex = total_flex + fx
            else:
                fixed_h = fixed_h + _ui_est_height(w.children[i], iw)
            i = i + 1
        total_gaps := (nc - 1) * sp
        let mut rem_h: int = ih - fixed_h - total_gaps
        if rem_h < 0: rem_h = 0
        let mut cy: int = iy
        i = 0
        while i < nc:
            let mut ch: int = 0
            if w.children[i].kind == 18 or w.children[i].flex > 0:
                fx := w.children[i].flex
                if fx <= 0: fx = 1
                if total_flex > 0: ch = (rem_h * fx) / total_flex
            else:
                ch = _ui_est_height(w.children[i], iw)
            _ui_layout_walk(w.children[i], ix, cy, iw, ch, scroll_y, out)
            cy = cy + ch + sp
            i = i + 1

fn ui_layout_compute(&root: Widget, width: int, height: int, scroll_y: int = 0) -> vector[UiBox]:
    let boxes: vector[UiBox] = []
    _ui_layout_walk(root, 0, 0, width, height, scroll_y, boxes)
    return boxes

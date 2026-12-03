// Cluster Standard Library: RFC 4180 CSV Parser & Writer (std/csv.cl)

model CsvTable:
    headers: vector[string]
    rows: vector[vector[string]]

fn csv_parse_line(line: string, delim: int = 44) -> vector[string]:
    fields := vector[string]()
    n := string_length(line)
    i := 0
    cur := ""
    in_q := 0
    while i < n:
        b := byte_at(line, i) & 255
        if in_q == 1:
            if b == 34:
                if i + 1 < n and (byte_at(line, i + 1) & 255) == 34:
                    cur = cur + "\""
                    i = i + 2
                else:
                    in_q = 0
                    i = i + 1
            else:
                cur = cur + substring(line, i, 1)
                i = i + 1
        else:
            if b == 34 and cur == "":
                in_q = 1
                i = i + 1
            elif b == delim:
                list_push(fields, cur)
                cur = ""
                i = i + 1
            else:
                cur = cur + substring(line, i, 1)
                i = i + 1
    list_push(fields, cur)
    return fields

fn csv_parse(text: string, delim: int = 44) -> vector[vector[string]]:
    rows := vector[vector[string]]()
    n := string_length(text)
    if n == 0:
        return rows
    i := 0
    cur_row := vector[string]()
    cur := ""
    in_q := 0
    had_data := 0
    while i < n:
        b := byte_at(text, i) & 255
        if in_q == 1:
            if b == 34:
                if i + 1 < n and (byte_at(text, i + 1) & 255) == 34:
                    cur = cur + "\""
                    i = i + 2
                else:
                    in_q = 0
                    i = i + 1
            else:
                cur = cur + substring(text, i, 1)
                i = i + 1
            had_data = 1
        else:
            if b == 34 and cur == "":
                in_q = 1
                had_data = 1
                i = i + 1
            elif b == delim:
                list_push(cur_row, cur)
                cur = ""
                had_data = 1
                i = i + 1
            elif b == 13 or b == 10:
                if b == 13 and i + 1 < n and (byte_at(text, i + 1) & 255) == 10:
                    i = i + 2
                else:
                    i = i + 1
                list_push(cur_row, cur)
                list_push(rows, cur_row)
                cur_row = vector[string]()
                cur = ""
                had_data = 0
            else:
                cur = cur + substring(text, i, 1)
                had_data = 1
                i = i + 1
    if had_data == 1 or list_size(cur_row) > 0:
        list_push(cur_row, cur)
        list_push(rows, cur_row)
    return rows

fn csv_parse_headers(text: string, delim: int = 44) -> CsvTable:
    tbl := CsvTable()
    tbl.headers = vector[string]()
    tbl.rows = vector[vector[string]]()
    all := csv_parse(text, delim)
    if list_size(all) == 0:
        return tbl
    tbl.headers = all[(0)]
    ri := 1
    while ri < list_size(all):
        list_push(tbl.rows, all[(ri)])
        ri = ri + 1
    return tbl

fn _csv_escape_field(s: string, delim: int) -> string:
    need_q := 0
    n := string_length(s)
    i := 0
    while i < n:
        b := byte_at(s, i) & 255
        if b == 34 or b == 10 or b == 13 or b == delim:
            need_q = 1
            i = n
        i = i + 1
    if need_q == 0:
        return s
    out := "\""
    i = 0
    while i < n:
        b := byte_at(s, i) & 255
        if b == 34:
            out = out + "\"\""
        else:
            out = out + substring(s, i, 1)
        i = i + 1
    return out + "\""

fn csv_stringify(&rows: vector[vector[string]], delim: int = 44) -> string:
    out := ""
    dch := chr(delim)
    ri := 0
    while ri < list_size(rows):
        if ri > 0:
            out = out + "\n"
        r := rows[(ri)]
        ci := 0
        while ci < list_size(r):
            if ci > 0:
                out = out + dch
            out = out + _csv_escape_field(r[(ci)], delim)
            ci = ci + 1
        ri = ri + 1
    return out

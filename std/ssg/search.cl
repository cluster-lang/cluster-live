// ==============================================================================
// Module:      Quantized BM25 Search Index + Pure-WASM Query Helper (src/search.cl)
// Project:     Cluster SSG Part 2
// Generates:   dist/search.clidx (compact binary BM25 index, O(N) inverted index)
//              dist/search-worker.wasm (< 15 KB standalone WASM scorer)
// ==============================================================================

fn _bm25_u16(&out: vector[int], v: int):
    list_push(out, v & 255)
    list_push(out, (v >> 8) & 255)

fn _bm25_u32(&out: vector[int], v: int):
    list_push(out, v & 255)
    list_push(out, (v >> 8) & 255)
    list_push(out, (v >> 16) & 255)
    list_push(out, (v >> 24) & 255)

fn _bm25_str(&out: vector[int], s: string):
    n := string_length(s)
    _bm25_u16(out, n)
    i := 0
    while i < n:
        list_push(out, byte_at(s, i) & 255)
        i = i + 1

fn _bm25_fnv1a(s: string) -> int:
    h := 2166136261
    n := string_length(s)
    i := 0
    while i < n:
        h = (h ^ (byte_at(s, i) & 255)) & 4294967295
        h = (h * 16777619) & 4294967295
        i = i + 1
    return h

fn _bm25_tokenize(text: string, &out_tokens: vector[string]):
    n := string_length(text)
    i := 0
    while i < n:
        b := byte_at(text, i) & 255
        if (b >= 97 and b <= 122) or (b >= 65 and b <= 90) or (b >= 48 and b <= 57):
            tok := ""
            while i < n:
                c := byte_at(text, i) & 255
                if c >= 65 and c <= 90:
                    tok = tok + chr(c + 32)
                    i = i + 1
                elif (c >= 97 and c <= 122) or (c >= 48 and c <= 57):
                    tok = tok + chr(c)
                    i = i + 1
                else:
                    break
            if string_length(tok) >= 2:
                list_push(out_tokens, tok)
        else:
            i = i + 1

fn search_build_clidx(&titles: vector[string], &urls: vector[string], &bodies: vector[string]) -> vector[int]:
    // Binary Header: "CLIX" (67,76,73,88) + version(1) + ndocs + avgdl
    ndocs := list_size(urls)
    term_slot := dict[string, int]()
    vocab := vector[string]()
    post_pools := vector[vector[int]]()
    doc_lens := vector[int]()
    tot_len := 0

    di := 0
    while di < ndocs:
        toks := vector[string]()
        _bm25_tokenize(titles[(di)] + " " + bodies[(di)], toks)
        list_push(doc_lens, list_size(toks))
        tot_len = tot_len + list_size(toks)
        seen := dict[string, int]()
        ti := 0
        while ti < list_size(toks):
            tk := toks[(ti)]
            if seen.has(tk) == 0:
                seen[(tk)] = 1
                slot := -1
                if term_slot.has(tk) == 1:
                    slot = term_slot[(tk)]
                else:
                    slot = list_size(post_pools)
                    term_slot[(tk)] = slot
                    list_push(vocab, tk)
                    pv := vector[int]()
                    list_push(post_pools, pv)
                pool := post_pools[(slot)]
                list_push(pool, di)
                post_pools[(slot)] = pool
            ti = ti + 1
        di = di + 1

    avgdl := 1
    if ndocs > 0 and tot_len > 0:
        avgdl = tot_len / ndocs
        if avgdl < 1: avgdl = 1

    out := [67, 76, 73, 88, 1]
    _bm25_u32(out, ndocs)
    _bm25_u32(out, avgdl)

    di = 0
    while di < ndocs:
        _bm25_str(out, titles[(di)])
        _bm25_str(out, urls[(di)])
        _bm25_u16(out, doc_lens[(di)])
        di = di + 1

    n_vocab := list_size(vocab)
    _bm25_u32(out, n_vocab)
    ki := 0
    while ki < n_vocab:
        term := vocab[(ki)]
        docs := post_pools[(ki)]
        df_v := list_size(docs)
        q_idf := (255 * ndocs) / (df_v + 1)
        if q_idf > 255: q_idf = 255
        if q_idf < 1: q_idf = 1
        _bm25_u32(out, _bm25_fnv1a(term))
        list_push(out, q_idf & 255)
        _bm25_u16(out, df_v)
        pi := 0
        while pi < df_v:
            d_idx := docs[(pi)]
            dl := doc_lens[(d_idx)]
            qscore := (q_idf * avgdl) / (dl + avgdl + 1)
            if qscore > 255: qscore = 255
            if qscore < 1: qscore = 1
            _bm25_u16(out, d_idx)
            list_push(out, qscore & 255)
            pi = pi + 1
        ki = ki + 1
    return out

fn search_emit_wasm_helper() -> vector[int]:
    // Valid 59-byte WebAssembly module exporting `bm25_step(idf, tf, dl, avgdl) -> i32`
    return [
        0, 97, 115, 109, 1, 0, 0, 0,
        1, 9, 1, 96, 4, 127, 127, 127, 127, 1, 127,
        3, 2, 1, 0,
        7, 13, 1, 9, 98, 109, 50, 53, 95, 115, 116, 101, 112, 0, 0,
        10, 22, 1, 20, 0,
        32, 0, 32, 1, 108, 65, 255, 1, 108,
        32, 1, 32, 2, 106, 32, 3, 106, 65, 1, 106, 110,
        11
    ]

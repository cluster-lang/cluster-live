// ==============================================================================
// Module:      Pure-.cl 10-Language Lexer Syntax Highlighter (src/highlight.cl)
// Project:     Cluster SSG Part 2
// Languages:   Cluster (.cl/.zk), Rust, C/C++, Python, JS/TS, Go, Bash, SQL, YAML, JSON
// ==============================================================================

import "src/strbuf.cl"

fn hl_escape_html(s: string) -> string:
    return ssg_escape_html(s)

fn hl_is_alpha(b: int) -> int:
    if (b >= 97 and b <= 122) or (b >= 65 and b <= 90) or b == 95:
        return 1
    return 0

fn hl_is_digit(b: int) -> int:
    if b >= 48 and b <= 57:
        return 1
    return 0

fn hl_is_alnum(b: int) -> int:
    if hl_is_alpha(b) == 1 or hl_is_digit(b) == 1:
        return 1
    return 0

fn hl_normalize_lang(lang: string) -> string:
    if lang == "cl" or lang == "zk" or lang == "cluster": return "cluster"
    if lang == "rs" or lang == "rust": return "rust"
    if lang == "c" or lang == "cpp" or lang == "c++" or lang == "h": return "cpp"
    if lang == "py" or lang == "python": return "python"
    if lang == "js" or lang == "ts" or lang == "javascript" or lang == "typescript" or lang == "jsx" or lang == "tsx": return "js"
    if lang == "go" or lang == "golang": return "go"
    if lang == "sh" or lang == "bash" or lang == "zsh" or lang == "shell": return "bash"
    if lang == "sql" or lang == "postgres" or lang == "sqlite": return "sql"
    if lang == "yml" or lang == "yaml": return "yaml"
    if lang == "json" or lang == "jsonc": return "json"
    return lang

fn hl_kw_table(lang: string) -> string:
    if lang == "cluster":
        return "|fn|model|enum|trait|impl|import|let|var|const|if|elif|else|while|for|in|match|case|return|break|continue|put|spawn|async|await|unsafe|arena|comptime|macro|export|extern|true|false|none|null|and|or|not|int|float|string|ptr|void|vector|dict|Set|"
    if lang == "rust":
        return "|fn|let|mut|const|struct|enum|trait|impl|for|in|while|loop|if|else|match|return|pub|use|mod|crate|async|await|move|unsafe|type|where|true|false|self|Self|i32|i64|u64|usize|str|String|Vec|"
    if lang == "cpp":
        return "|int|long|char|void|float|double|bool|struct|class|enum|const|static|extern|inline|if|else|for|while|do|switch|case|return|break|continue|namespace|template|typename|using|auto|nullptr|true|false|include|define|"
    if lang == "python":
        return "|def|class|if|elif|else|for|in|while|try|except|finally|with|as|import|from|return|yield|pass|break|continue|lambda|async|await|True|False|None|and|or|not|is|"
    if lang == "js":
        return "|function|const|let|var|class|extends|if|else|for|in|of|while|do|switch|case|return|break|continue|import|export|from|async|await|try|catch|new|this|true|false|null|undefined|interface|type|"
    if lang == "go":
        return "|func|var|const|type|struct|interface|package|import|if|else|for|range|switch|case|return|break|continue|go|defer|select|chan|map|true|false|nil|int|string|bool|"
    if lang == "bash":
        return "|if|then|elif|else|fi|for|in|do|done|while|case|esac|function|local|export|return|exit|echo|cd|rm|cp|mv|mkdir|grep|awk|sed|"
    if lang == "sql":
        return "|SELECT|FROM|WHERE|INSERT|INTO|VALUES|UPDATE|SET|DELETE|CREATE|TABLE|INDEX|JOIN|LEFT|RIGHT|INNER|ON|GROUP|BY|ORDER|LIMIT|AS|AND|OR|NOT|NULL|INT|TEXT|VARCHAR|"
    if lang == "yaml" or lang == "json":
        return "|true|false|null|yes|no|"
    return ""

fn hl_highlight_tokens(code: string, lang_raw: string) -> string:
    lang := hl_normalize_lang(lang_raw)
    kws := hl_kw_table(lang)
    n := string_length(code)
    if n == 0:
        return ""
    sb := sb_new_cap(n * 2 + 32)
    i := 0
    while i < n:
        b := byte_at(code, i) & 255
        b1 := 0
        if i + 1 < n:
            b1 = byte_at(code, i + 1) & 255
        is_line_com := 0
        if (b == 47 and b1 == 47) and (lang == "cluster" or lang == "rust" or lang == "cpp" or lang == "js" or lang == "go" or lang == ""):
            is_line_com = 1
        elif b == 35 and (lang == "cluster" or lang == "python" or lang == "bash" or lang == "yaml" or lang == "cpp"):
            is_line_com = 1
        elif (b == 45 and b1 == 45) and lang == "sql":
            is_line_com = 1

        if is_line_com == 1:
            st := i
            while i < n and (byte_at(code, i) & 255) != 10:
                i = i + 1
            sb_append(sb, "<span class=\"tok-com\">")
            sb_append(sb, ssg_escape_html(substring(code, st, i - st)))
            sb_append(sb, "</span>")
        elif b == 47 and b1 == 42:
            st := i
            i = i + 2
            while i + 1 < n and not ((byte_at(code, i) & 255) == 42 and (byte_at(code, i + 1) & 255) == 47):
                i = i + 1
            if i + 1 < n:
                i = i + 2
            else:
                i = n
            sb_append(sb, "<span class=\"tok-com\">")
            sb_append(sb, ssg_escape_html(substring(code, st, i - st)))
            sb_append(sb, "</span>")
        elif b == 34 or b == 39 or b == 96:
            q := b
            st := i
            i = i + 1
            while i < n:
                bc := byte_at(code, i) & 255
                if bc == 92 and i + 1 < n:
                    i = i + 2
                elif bc == q:
                    i = i + 1
                    break
                else:
                    i = i + 1
            sb_append(sb, "<span class=\"tok-str\">")
            sb_append(sb, ssg_escape_html(substring(code, st, i - st)))
            sb_append(sb, "</span>")
        elif hl_is_digit(b) == 1:
            st := i
            while i < n:
                bd := byte_at(code, i) & 255
                if hl_is_alnum(bd) == 1 or bd == 46:
                    i = i + 1
                else:
                    break
            sb_append(sb, "<span class=\"tok-num\">")
            sb_append(sb, substring(code, st, i - st))
            sb_append(sb, "</span>")
        elif hl_is_alpha(b) == 1:
            st := i
            while i < n and hl_is_alnum(byte_at(code, i) & 255) == 1:
                i = i + 1
            tok := substring(code, st, i - st)
            if kws != "" and string_contains(kws, "|" + tok + "|") == 1:
                sb_append(sb, "<span class=\"tok-kw\">")
                sb_append(sb, tok)
                sb_append(sb, "</span>")
            elif i < n and (byte_at(code, i) & 255) == 40:
                sb_append(sb, "<span class=\"tok-fn\">")
                sb_append(sb, tok)
                sb_append(sb, "</span>")
            elif lang == "json" and i < n and (byte_at(code, i) & 255) == 58:
                sb_append(sb, "<span class=\"tok-kw\">")
                sb_append(sb, tok)
                sb_append(sb, "</span>")
            else:
                sb_append(sb, tok)
        else:
            st := i
            i = i + 1
            while i < n:
                bn := byte_at(code, i) & 255
                if hl_is_alpha(bn) == 1 or hl_is_digit(bn) == 1 or bn == 34 or bn == 39 or bn == 96 or bn == 47 or bn == 35 or bn == 45:
                    break
                i = i + 1
            sb_append(sb, ssg_escape_html(substring(code, st, i - st)))
    out := sb_to_str(sb)
    sb_free(sb)
    return out

fn hl_highlight_code(code: string, lang_raw: string) -> string:
    return "<pre class=\"cl-code\" data-lang=\"" + hl_escape_html(lang_raw) + "\"><code>" + hl_highlight_tokens(code, lang_raw) + "</code></pre>"

// ============================================================================
//  Cluster Standard Library: Networking, TCP/UDP, Epoll & Pure DNS (std/net.cl)
//  Zero libc getaddrinfo dependency: includes RFC 1035 UDP:53 DNS resolver.
// ============================================================================

import "std/sys.cl"

fn _net_is_digit(c: int) -> int:
    if c >= 48 and c <= 57:
        return 1
    return 0

fn net_is_ipv4_literal(s: string) -> int:
    n := string_length(s)
    if n < 7 or n > 15:
        return 0
    dots := 0
    oct := 0
    digs := 0
    i := 0
    while i < n:
        c := byte_at(s, i) & 255
        if c == 46:
            if digs == 0 or oct > 255:
                return 0
            dots = dots + 1
            oct = 0
            digs = 0
        elif _net_is_digit(c) == 1:
            oct = (oct * 10) + (c - 48)
            digs = digs + 1
            if digs > 3 or oct > 255:
                return 0
        else:
            return 0
        i = i + 1
    if dots != 3 or digs == 0 or oct > 255:
        return 0
    return 1

fn net_parse_ipv4_be_bytes(ip: string) -> vector[int]:
    if ip == "localhost":
        return [127, 0, 0, 1]
    out := vector[int]()
    n := string_length(ip)
    oct := 0
    digs := 0
    i := 0
    while i < n:
        c := byte_at(ip, i) & 255
        if c == 46:
            if digs == 0 or oct > 255:
                return [0, 0, 0, 0]
            list_push(out, oct & 255)
            oct = 0
            digs = 0
        elif _net_is_digit(c) == 1:
            oct = (oct * 10) + (c - 48)
            digs = digs + 1
        else:
            return [0, 0, 0, 0]
        i = i + 1
    if digs > 0 and oct <= 255:
        list_push(out, oct & 255)
    while list_size(out) < 4:
        list_push(out, 0)
    return out

fn _net_make_sockaddr_in(ip: string, port: int) -> ptr:
    sa := mem_alloc(16)
    i := 0
    while i < 16:
        unsafe:
            ptr_write_u8(ptr_add(sa, i), 0)
        i = i + 1
    octs := net_parse_ipv4_be_bytes(ip)
    unsafe:
        // sin_family = AF_INET (2) LE u16
        ptr_write_u8(sa, 2)
        ptr_write_u8(ptr_add(sa, 1), 0)
        // sin_port = htons(port) BE u16
        ptr_write_u8(ptr_add(sa, 2), (port >> 8) & 255)
        ptr_write_u8(ptr_add(sa, 3), port & 255)
        // sin_addr = network order 4 bytes
        ptr_write_u8(ptr_add(sa, 4), octs[(0)] & 255)
        ptr_write_u8(ptr_add(sa, 5), octs[(1)] & 255)
        ptr_write_u8(ptr_add(sa, 6), octs[(2)] & 255)
        ptr_write_u8(ptr_add(sa, 7), octs[(3)] & 255)
    return sa

// --- Raw Syscall UDP Sockets (Zero libc) ---
fn udp_socket() -> int:
    return sys_socket(AF_INET, SOCK_DGRAM, 0)

fn udp_bind(port: int) -> int:
    fd := udp_socket()
    if fd < 0:
        return -1
    opt := mem_alloc(4)
    unsafe:
        ptr_write_i32(opt, 1)
    sys_setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, opt, 4)
    mem_free(opt)
    sa := _net_make_sockaddr_in("0.0.0.0", port)
    rc := sys_bind(fd, sa, 16)
    mem_free(sa)
    if rc != 0:
        sys_close(fd)
        return -1
    return fd

fn udp_sendto(fd: int, ip: string, port: int, &data: vector[int]) -> int:
    n := list_size(data)
    if fd < 0 or n <= 0:
        return -1
    buf := mem_alloc(n)
    i := 0
    while i < n:
        unsafe:
            ptr_write_u8(ptr_add(buf, i), data[(i)] & 255)
        i = i + 1
    sa := _net_make_sockaddr_in(ip, port)
    sent := sys_sendto(fd, buf, n, 0, sa, 16)
    mem_free(sa)
    mem_free(buf)
    return sent

fn udp_recvfrom(fd: int, max_bytes: int, &src_ip_out: vector[string]) -> vector[int]:
    out := vector[int]()
    if fd < 0:
        return out
    sz := max_bytes
    if sz <= 0:
        sz = 4096
    buf := mem_alloc(sz)
    sa := mem_alloc(16)
    slen := mem_alloc(4)
    unsafe:
        ptr_write_i32(slen, 16)
    nr := sys_recvfrom(fd, buf, sz, 0, sa, slen)
    if nr > 0:
        i := 0
        while i < nr:
            unsafe:
                list_push(out, ptr_read_u8(ptr_add(buf, i)) & 255)
            i = i + 1
        unsafe:
            b0 := ptr_read_u8(ptr_add(sa, 4)) & 255
            b1 := ptr_read_u8(ptr_add(sa, 5)) & 255
            b2 := ptr_read_u8(ptr_add(sa, 6)) & 255
            b3 := ptr_read_u8(ptr_add(sa, 7)) & 255
            list_push(src_ip_out, to_text(b0) + "." + to_text(b1) + "." + to_text(b2) + "." + to_text(b3))
    mem_free(slen)
    mem_free(sa)
    mem_free(buf)
    return out

fn net_set_socket_timeout(fd: int, timeout_ms: int):
    if fd < 0 or timeout_ms <= 0:
        return
    tv := mem_alloc(16)
    sec := timeout_ms / 1000
    usec := (timeout_ms % 1000) * 1000
    unsafe:
        ptr_write(tv, sec)
        ptr_write(ptr_add(tv, 8), usec)
    sys_setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, tv, 16)
    mem_free(tv)

// --- Pure-Cluster RFC 1035 UDP:53 DNS Resolver ---
fn dns_nameserver() -> string:
    if file_exists("/etc/resolv.conf") == 1:
        txt := file_read("/etc/resolv.conf")
        n := string_length(txt)
        pos := 0
        while pos < n:
            eol := pos
            while eol < n and byte_at(txt, eol) != 10:
                eol = eol + 1
            line := substring(txt, pos, eol - pos)
            ln := string_length(line)
            if ln > 11 and substring(line, 0, 10) == "nameserver":
                j := 10
                while j < ln and (byte_at(line, j) == 32 or byte_at(line, j) == 9):
                    j = j + 1
                k := j
                while k < ln and byte_at(line, k) != 32 and byte_at(line, k) != 9 and byte_at(line, k) != 13:
                    k = k + 1
                ip := substring(line, j, k - j)
                if net_is_ipv4_literal(ip) == 1:
                    return ip
            pos = eol + 1
    return "1.1.1.1"

fn dns_build_query(host: string, qtype: int, txid: int) -> vector[int]:
    pkt := vector[int]()
    // 12-byte RFC 1035 Header: ID, Flags (0x0100 RD=1), QDCOUNT=1, AN=0, NS=0, AR=0
    list_push(pkt, (txid >> 8) & 255)
    list_push(pkt, txid & 255)
    list_push(pkt, 1)
    list_push(pkt, 0)
    list_push(pkt, 0)
    list_push(pkt, 1)
    i := 0
    while i < 6:
        list_push(pkt, 0)
        i = i + 1
    // Encode QNAME labels
    hlen := string_length(host)
    lbl_start := 0
    i = 0
    while i <= hlen:
        if i == hlen or byte_at(host, i) == 46:
            llen := i - lbl_start
            if llen > 0 and llen <= 63:
                list_push(pkt, llen)
                k := 0
                while k < llen:
                    list_push(pkt, byte_at(host, lbl_start + k) & 255)
                    k = k + 1
            lbl_start = i + 1
        i = i + 1
    list_push(pkt, 0) // Root label
    list_push(pkt, (qtype >> 8) & 255)
    list_push(pkt, qtype & 255)
    list_push(pkt, 0)
    list_push(pkt, 1) // QCLASS = IN
    return pkt

fn _dns_skip_name(&pkt: vector[int], start: int) -> int:
    n := list_size(pkt)
    pos := start
    steps := 0
    while pos < n and steps < 256:
        b := pkt[(pos)] & 255
        if b == 0:
            return pos + 1
        if (b & 192) == 192:
            if pos + 2 <= n:
                return pos + 2
            return n
        pos = pos + 1 + b
        steps = steps + 1
    return n

fn dns_parse_ipv4_response(&pkt: vector[int]) -> string:
    n := list_size(pkt)
    if n < 12:
        return ""
    qd := ((pkt[(4)] & 255) << 8) | (pkt[(5)] & 255)
    an := ((pkt[(6)] & 255) << 8) | (pkt[(7)] & 255)
    pos := 12
    qi := 0
    while qi < qd and pos < n:
        pos = _dns_skip_name(pkt, pos)
        pos = pos + 4 // QTYPE + QCLASS
        qi = qi + 1
    ai := 0
    while ai < an and pos + 12 <= n:
        pos = _dns_skip_name(pkt, pos)
        if pos + 10 > n:
            break
        rtype := ((pkt[(pos)] & 255) << 8) | (pkt[(pos + 1)] & 255)
        rclass := ((pkt[(pos + 2)] & 255) << 8) | (pkt[(pos + 3)] & 255)
        rdlen := ((pkt[(pos + 8)] & 255) << 8) | (pkt[(pos + 9)] & 255)
        pos = pos + 10
        if pos + rdlen > n:
            break
        if rtype == 1 and rclass == 1 and rdlen == 4:
            return to_text(pkt[(pos)] & 255) + "." + to_text(pkt[(pos + 1)] & 255) + "." + to_text(pkt[(pos + 2)] & 255) + "." + to_text(pkt[(pos + 3)] & 255)
        pos = pos + rdlen
        ai = ai + 1
    return ""

fn dns_resolve_ipv4(host: string) -> string:
    if host == "" or host == "localhost":
        return "127.0.0.1"
    if net_is_ipv4_literal(host) == 1:
        return host
    ns := dns_nameserver()
    fd := udp_socket()
    if fd < 0:
        return ""
    net_set_socket_timeout(fd, 2500)
    txid := (sys_getpid() * 7919 + 4660) & 65535
    q := dns_build_query(host, 1, txid)
    sent := udp_sendto(fd, ns, 53, q)
    if sent <= 0:
        sys_close(fd)
        return ""
    srcs := vector[string]()
    resp := udp_recvfrom(fd, 1500, srcs)
    sys_close(fd)
    if list_size(resp) < 12:
        return ""
    return dns_parse_ipv4_response(resp)

// --- Pure-Syscall TCP Byte Stream Helpers (Works in --static-pure too) ---
fn net_tcp_connect_pure(host: string, port: int) -> int:
    ip := dns_resolve_ipv4(host)
    if ip == "":
        return -1
    fd := sys_socket(AF_INET, SOCK_STREAM, 0)
    if fd < 0:
        return -1
    sa := _net_make_sockaddr_in(ip, port)
    rc := sys_connect(fd, sa, 16)
    mem_free(sa)
    if rc != 0:
        sys_close(fd)
        return -1
    return fd

fn net_tcp_listen_pure(port: int) -> int:
    fd := sys_socket(AF_INET, SOCK_STREAM, 0)
    if fd < 0:
        return -1
    opt := mem_alloc(4)
    unsafe:
        ptr_write_i32(opt, 1)
    sys_setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, opt, 4)
    mem_free(opt)
    sa := _net_make_sockaddr_in("0.0.0.0", port)
    rc := sys_bind(fd, sa, 16)
    mem_free(sa)
    if rc != 0:
        sys_close(fd)
        return -1
    if sys_listen(fd, 128) != 0:
        sys_close(fd)
        return -1
    return fd

fn net_tcp_accept_pure(listen_fd: int) -> int:
    if listen_fd < 0:
        return -1
    return sys_accept(listen_fd, null, null)

fn net_tcp_send_bytes(fd: int, &data: vector[int]) -> int:
    n := list_size(data)
    if fd < 0:
        return -1
    if n == 0:
        return 0
    buf := mem_alloc(n)
    i := 0
    while i < n:
        unsafe:
            ptr_write_u8(ptr_add(buf, i), data[(i)] & 255)
        i = i + 1
    off := 0
    while off < n:
        nw := sys_write(fd, ptr_add(buf, off), n - off)
        if nw <= 0:
            mem_free(buf)
            return -1
        off = off + nw
    mem_free(buf)
    return n

fn net_tcp_recv_bytes(fd: int, max_bytes: int) -> vector[int]:
    out := vector[int]()
    if fd < 0:
        return out
    sz := max_bytes
    if sz <= 0:
        sz = 4096
    buf := mem_alloc(sz)
    nr := sys_read(fd, buf, sz)
    if nr > 0:
        i := 0
        while i < nr:
            unsafe:
                list_push(out, ptr_read_u8(ptr_add(buf, i)) & 255)
            i = i + 1
    mem_free(buf)
    return out

fn net_tcp_recv_exact(fd: int, n_bytes: int) -> vector[int]:
    out := vector[int]()
    if fd < 0 or n_bytes <= 0:
        return out
    buf := mem_alloc(n_bytes)
    off := 0
    while off < n_bytes:
        nr := sys_read(fd, ptr_add(buf, off), n_bytes - off)
        if nr <= 0:
            break
        off = off + nr
    i := 0
    while i < off:
        unsafe:
            list_push(out, ptr_read_u8(ptr_add(buf, i)) & 255)
        i = i + 1
    mem_free(buf)
    return out

// --- Standard Cluster Net API (Compatible with all existing programs) ---
fn tcp_listen(port: int) -> int:
    return net_listen(port)

fn tcp_accept(listen_fd: int) -> int:
    return net_accept(listen_fd)

fn tcp_connect(host: string, port: int) -> int:
    return net_tcp_connect_pure(host, port)

fn tcp_read(fd: int, max_bytes: int) -> string:
    return net_read(fd, max_bytes)

fn tcp_write(fd: int, data: string) -> int:
    return net_write(fd, data)

fn tcp_close(fd: int):
    net_close(fd)

fn tcp_set_nonblocking(fd: int) -> int:
    return net_set_nonblocking(fd)

fn epoll_create() -> int:
    return net_epoll_create()

fn epoll_add(epfd: int, fd: int, events: int) -> int:
    return net_epoll_add(epfd, fd, events)

fn epoll_del(epfd: int, fd: int) -> int:
    return net_epoll_del(epfd, fd)

fn epoll_wait(epfd: int, timeout_ms: int) -> int:
    return net_epoll_wait(epfd, timeout_ms)

// --- Stackless Reactor Async Network Streams ---
fn async_sleep_ms(ms: int) -> Future[int]:
    return zk_async_sleep_ms(ms)

fn async_fd_wait(fd: int, events: int) -> Future[int]:
    return zk_async_fd_wait(fd, events)

fn async_select(f1: Future[int], f2: Future[int]) -> Future[int]:
    return zk_future_select2(f1, f2)

async fn async_accept(listen_fd: int) -> int:
    if listen_fd < 0:
        return -1
    tcp_set_nonblocking(listen_fd)
    while 1 == 1:
        cfd := sys_accept(listen_fd, null, null)
        if cfd >= 0:
            tcp_set_nonblocking(cfd)
            return cfd
        if cfd == -11 or cfd == -4:
            ev := await zk_async_fd_wait(listen_fd, 1)
            if ev < 0:
                return -1
        else:
            return -1
    return -1

async fn async_read(fd: int, max_bytes: int) -> string:
    if fd < 0:
        return ""
    sz := max_bytes
    if sz <= 0:
        sz = 4096
    while 1 == 1:
        buf := mem_alloc(sz + 1)
        nr := sys_read(fd, buf, sz)
        if nr > 0:
            unsafe:
                ptr_write_u8(ptr_add(buf, nr), 0)
            s := cstr_to_str(buf)
            mem_free(buf)
            return s
        mem_free(buf)
        if nr == 0:
            return ""
        if nr == -11 or nr == -4:
            ev := await zk_async_fd_wait(fd, 1)
            if ev < 0:
                return ""
        else:
            return ""
    return ""

async fn async_write(fd: int, data: string) -> int:
    if fd < 0:
        return -1
    total := string_length(data)
    if total == 0:
        return 0
    raw := str_cstr(data)
    off := 0
    while off < total:
        nw := sys_write(fd, ptr_add(raw, off), total - off)
        if nw > 0:
            off = off + nw
        elif nw == -11 or nw == -4:
            ev := await zk_async_fd_wait(fd, 4)
            if ev < 0:
                return -1
        else:
            return -1
    return off

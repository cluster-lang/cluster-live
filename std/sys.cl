// Cluster Standard Library: Direct Linux Kernel Syscalls (std/sys.cl)
// Zero libc bindings — routes straight to Linux x86-64 ABI via syscall0..syscall6.

// Syscall Numbers (Linux x86-64)
SYS_READ: int := 0
SYS_WRITE: int := 1
SYS_OPEN: int := 2
SYS_CLOSE: int := 3
SYS_STAT: int := 4
SYS_FSTAT: int := 5
SYS_LSEEK: int := 8
SYS_MMAP: int := 9
SYS_MPROTECT: int := 10
SYS_MUNMAP: int := 11
SYS_BRK: int := 12
SYS_IOCTL: int := 16
SYS_ACCESS: int := 21
SYS_PIPE: int := 22
SYS_SCHED_YIELD: int := 24
SYS_DUP2: int := 33
SYS_NANOSLEEP: int := 35
SYS_GETPID: int := 39
SYS_SOCKET: int := 41
SYS_CONNECT: int := 42
SYS_ACCEPT: int := 43
SYS_SENDTO: int := 44
SYS_RECVFROM: int := 45
SYS_SHUTDOWN: int := 48
SYS_BIND: int := 49
SYS_LISTEN: int := 50
SYS_GETSOCKNAME: int := 51
SYS_SETSOCKOPT: int := 54
SYS_GETSOCKOPT: int := 55
SYS_EXIT: int := 60
SYS_FCNTL: int := 72
SYS_GETCWD: int := 79
SYS_MKDIR: int := 83
SYS_RMDIR: int := 84
SYS_UNLINK: int := 87
SYS_RENAME: int := 82
SYS_CHMOD: int := 90
SYS_GETUID: int := 102
SYS_FUTEX: int := 202
SYS_CLOCK_GETTIME: int := 228
SYS_EXIT_GROUP: int := 231
SYS_EPOLL_WAIT: int := 232
SYS_EPOLL_CTL: int := 233
SYS_EPOLL_CREATE1: int := 291

// Open / Seek / Protection / Mapping Flags
O_RDONLY: int := 0
O_WRONLY: int := 1
O_RDWR: int := 2
O_CREAT: int := 64
O_EXCL: int := 128
O_TRUNC: int := 512
O_APPEND: int := 1024
O_NONBLOCK: int := 2048

SEEK_SET: int := 0
SEEK_CUR: int := 1
SEEK_END: int := 2

PROT_NONE: int := 0
PROT_READ: int := 1
PROT_WRITE: int := 2
PROT_EXEC: int := 4

MAP_SHARED: int := 1
MAP_PRIVATE: int := 2
MAP_FIXED: int := 16
MAP_ANONYMOUS: int := 32

// Socket / Epoll / Clock / Futex Constants
AF_UNIX: int := 1
AF_INET: int := 2
AF_INET6: int := 10
SOCK_STREAM: int := 1
SOCK_DGRAM: int := 2
SOL_SOCKET: int := 1
SO_REUSEADDR: int := 2
SO_RCVTIMEO: int := 20
SO_SNDTIMEO: int := 21

F_GETFL: int := 3
F_SETFL: int := 4

EPOLLIN: int := 1
EPOLLOUT: int := 4
EPOLLERR: int := 8
EPOLLHUP: int := 16
EPOLLET: int := -2147483648
EPOLL_CTL_ADD: int := 1
EPOLL_CTL_DEL: int := 2
EPOLL_CTL_MOD: int := 3

CLOCK_REALTIME: int := 0
CLOCK_MONOTONIC: int := 1

FUTEX_WAIT: int := 0
FUTEX_WAKE: int := 1

fn sys_read(fd: int, buf: ptr, count: int) -> int:
    unsafe:
        return syscall3(SYS_READ, fd, ptr_to_int(buf), count)

fn sys_write(fd: int, buf: ptr, count: int) -> int:
    unsafe:
        return syscall3(SYS_WRITE, fd, ptr_to_int(buf), count)

fn sys_open(path_cstr: ptr, flags: int, mode: int) -> int:
    unsafe:
        return syscall3(SYS_OPEN, ptr_to_int(path_cstr), flags, mode)

fn sys_open_str(path: string, flags: int, mode: int) -> int:
    unsafe:
        cs := str_cstr(path)
        return syscall3(SYS_OPEN, ptr_to_int(cs), flags, mode)

fn sys_close(fd: int) -> int:
    unsafe:
        return syscall1(SYS_CLOSE, fd)

fn sys_lseek(fd: int, offset: int, whence: int) -> int:
    unsafe:
        return syscall3(SYS_LSEEK, fd, offset, whence)

fn sys_access(path: string, mode: int) -> int:
    unsafe:
        cs := str_cstr(path)
        return syscall2(SYS_ACCESS, ptr_to_int(cs), mode)

fn sys_mkdir(path: string, mode: int) -> int:
    unsafe:
        cs := str_cstr(path)
        return syscall2(SYS_MKDIR, ptr_to_int(cs), mode)

fn sys_rmdir(path: string) -> int:
    unsafe:
        cs := str_cstr(path)
        return syscall1(SYS_RMDIR, ptr_to_int(cs))

fn sys_unlink(path: string) -> int:
    unsafe:
        cs := str_cstr(path)
        return syscall1(SYS_UNLINK, ptr_to_int(cs))

fn sys_rename(old_path: string, new_path: string) -> int:
    unsafe:
        co := str_cstr(old_path)
        cn := str_cstr(new_path)
        return syscall2(SYS_RENAME, ptr_to_int(co), ptr_to_int(cn))

fn sys_mmap(addr: int, length: int, prot: int, flags: int, fd: int, offset: int) -> ptr:
    unsafe:
        r := syscall6(SYS_MMAP, addr, length, prot, flags, fd, offset)
        if r < 0 and r >= -4095:
            return null
        return int_to_ptr(r)

fn sys_mmap_anon(length: int) -> ptr:
    return sys_mmap(0, length, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0)

fn sys_munmap(addr: ptr, length: int) -> int:
    unsafe:
        return syscall2(SYS_MUNMAP, ptr_to_int(addr), length)

fn sys_mprotect(addr: ptr, length: int, prot: int) -> int:
    unsafe:
        return syscall3(SYS_MPROTECT, ptr_to_int(addr), length, prot)

fn sys_brk(addr: int) -> int:
    unsafe:
        return syscall1(SYS_BRK, addr)

fn sys_getpid() -> int:
    unsafe:
        return syscall0(SYS_GETPID)

fn sys_sched_yield() -> int:
    unsafe:
        return syscall0(SYS_SCHED_YIELD)

fn sys_clock_gettime(clk_id: int, tp_out: ptr) -> int:
    unsafe:
        return syscall2(SYS_CLOCK_GETTIME, clk_id, ptr_to_int(tp_out))

fn sys_monotonic_ns() -> int:
    unsafe:
        ts := sys_mmap_anon(4096)
        if ts == null:
            return 0
        rc := syscall2(SYS_CLOCK_GETTIME, CLOCK_MONOTONIC, ptr_to_int(ts))
        ns := 0
        if rc == 0:
            sec := ptr_read(ts)
            nsec := ptr_read(ptr_add(ts, 8))
            ns = sec * 1000000000 + nsec
        syscall2(SYS_MUNMAP, ptr_to_int(ts), 4096)
        return ns

fn sys_unix_time_s() -> int:
    unsafe:
        ts := sys_mmap_anon(4096)
        if ts == null:
            return 0
        rc := syscall2(SYS_CLOCK_GETTIME, CLOCK_REALTIME, ptr_to_int(ts))
        sec := 0
        if rc == 0:
            sec = ptr_read(ts)
        syscall2(SYS_MUNMAP, ptr_to_int(ts), 4096)
        return sec

fn sys_nanosleep(sec: int, nsec: int) -> int:
    unsafe:
        req := mem_alloc(16)
        ptr_write(req, sec)
        ptr_write(ptr_add(req, 8), nsec)
        rc := syscall2(SYS_NANOSLEEP, ptr_to_int(req), 0)
        mem_free(req)
        return rc

fn sys_socket(domain: int, typ: int, protocol: int) -> int:
    unsafe:
        return syscall3(SYS_SOCKET, domain, typ, protocol)

fn sys_connect(fd: int, sockaddr: ptr, addrlen: int) -> int:
    unsafe:
        return syscall3(SYS_CONNECT, fd, ptr_to_int(sockaddr), addrlen)

fn sys_bind(fd: int, sockaddr: ptr, addrlen: int) -> int:
    unsafe:
        return syscall3(SYS_BIND, fd, ptr_to_int(sockaddr), addrlen)

fn sys_listen(fd: int, backlog: int) -> int:
    unsafe:
        return syscall2(SYS_LISTEN, fd, backlog)

fn sys_accept(fd: int, addr_out: ptr, addrlen_out: ptr) -> int:
    unsafe:
        return syscall3(SYS_ACCEPT, fd, ptr_to_int(addr_out), ptr_to_int(addrlen_out))

fn sys_sendto(fd: int, buf: ptr, len: int, flags: int, dest_addr: ptr, addrlen: int) -> int:
    unsafe:
        return syscall6(SYS_SENDTO, fd, ptr_to_int(buf), len, flags, ptr_to_int(dest_addr), addrlen)

fn sys_recvfrom(fd: int, buf: ptr, len: int, flags: int, src_addr: ptr, addrlen_ptr: ptr) -> int:
    unsafe:
        return syscall6(SYS_RECVFROM, fd, ptr_to_int(buf), len, flags, ptr_to_int(src_addr), ptr_to_int(addrlen_ptr))

fn sys_setsockopt(fd: int, level: int, optname: int, optval: ptr, optlen: int) -> int:
    unsafe:
        return syscall5(SYS_SETSOCKOPT, fd, level, optname, ptr_to_int(optval), optlen)

fn sys_fcntl(fd: int, cmd: int, arg: int) -> int:
    unsafe:
        return syscall3(SYS_FCNTL, fd, cmd, arg)

fn sys_epoll_create1(flags: int) -> int:
    unsafe:
        return syscall1(SYS_EPOLL_CREATE1, flags)

fn sys_epoll_ctl(epfd: int, op: int, fd: int, event_ptr: ptr) -> int:
    unsafe:
        return syscall4(SYS_EPOLL_CTL, epfd, op, fd, ptr_to_int(event_ptr))

fn sys_epoll_wait(epfd: int, events: ptr, maxevents: int, timeout: int) -> int:
    unsafe:
        return syscall4(SYS_EPOLL_WAIT, epfd, ptr_to_int(events), maxevents, timeout)

fn sys_futex(uaddr: ptr, futex_op: int, val: int, timeout: ptr, uaddr2: ptr, val3: int) -> int:
    unsafe:
        return syscall6(SYS_FUTEX, ptr_to_int(uaddr), futex_op, val, ptr_to_int(timeout), ptr_to_int(uaddr2), val3)

fn sys_exit_group(code: int):
    unsafe:
        syscall1(SYS_EXIT_GROUP, code)

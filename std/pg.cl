// ============================================================================
// Cluster Standard Library: PostgreSQL v3 Driver, Pool & Migrations (std/pg.cl)
// Pure Cluster PG v3 binary wire protocol (Startup, Query, DataRow, ReadyForQuery),
// connection pool over std/net.cl, and SQL migration runner.
// ============================================================================

import "std/net.cl"
import "std/sql.cl"

fn _pg_read_u32_be(&b: vector[int], off: int) -> int:
    return ((b[off] & 255) << 24) | ((b[off + 1] & 255) << 16) | ((b[off + 2] & 255) << 8) | (b[off + 3] & 255)

fn pg_encode_startup(user: string, database: string) -> vector[int]:
    return pg_build_startup(user, database)

fn pg_encode_query(sql: string) -> vector[int]:
    return pg_build_query(sql)

fn pg_encode_ready_for_query(status_byte: int = 73) -> vector[int]:
    let out: vector[int] = []
    out.push(90) // 'Z'
    _pg_push_u32(out, 5)
    out.push(status_byte & 255) // 'I'=73 Idle
    return out

fn pg_encode_data_row(&cols: vector[string]) -> vector[int]:
    let body: vector[int] = []
    _pg_push_u16(body, len(cols))
    let mut i: int = 0
    while i < len(cols):
        c := cols[i]
        cn := string_length(c)
        _pg_push_u32(body, cn)
        let mut j: int = 0
        while j < cn:
            body.push(byte_at(c, j) & 255)
            j = j + 1
        i = i + 1
    let out: vector[int] = []
    out.push(68) // 'D'
    _pg_push_u32(out, 4 + len(body))
    i = 0
    while i < len(body):
        out.push(body[i])
        i = i + 1
    return out

model PgWireMsg:
    mtype: int
    payload: vector[int]

fn pg_decode_msg(&buf: vector[int], &pos: int) -> PgWireMsg:
    let emp: vector[int] = []
    if pos + 5 > len(buf):
        return PgWireMsg(mtype=0, payload=emp)
    mt := buf[pos] & 255
    ln := _pg_read_u32_be(buf, pos + 1)
    pos = pos + 5
    plen := ln - 4
    let pay: vector[int] = []
    let mut i: int = 0
    while i < plen and pos < len(buf):
        pay.push(buf[pos] & 255)
        pos = pos + 1
        i = i + 1
    return PgWireMsg(mtype=mt, payload=pay)

fn pg_decode_data_row(&payload: vector[int]) -> vector[string]:
    let out: vector[string] = []
    if len(payload) < 2: return out
    ncols := ((payload[0] & 255) << 8) | (payload[1] & 255)
    let mut pos: int = 2
    let mut i: int = 0
    while i < ncols and pos + 4 <= len(payload):
        clen := _pg_read_u32_be(payload, pos)
        pos = pos + 4
        if clen < 0:
            out.push("")
        else:
            let mut s: string = ""
            let mut j: int = 0
            while j < clen and pos < len(payload):
                s = s + chr(payload[pos] & 255)
                pos = pos + 1
                j = j + 1
            out.push(s)
        i = i + 1
    return out

// Pooled PostgreSQL Connection Manager
model PgPool:
    host: string
    port: int
    user: string
    database: string
    fds: vector[int]
    in_use: vector[int]

fn pg_pool_new(host: string, port: int = 5432, user: string = "postgres", database: string = "postgres") -> PgPool:
    let fs: vector[int] = []
    let iu: vector[int] = []
    return PgPool(host=host, port=port, user=user, database=database, fds=fs, in_use=iu)

fn pg_acquire(&pool: PgPool) -> int:
    let mut i: int = 0
    while i < len(pool.fds):
        if pool.in_use[i] == 0:
            pool.in_use[i] = 1
            return pool.fds[i]
        i = i + 1
    fd := net_tcp_connect_pure(pool.host, pool.port)
    if fd >= 0:
        sp := pg_encode_startup(pool.user, pool.database)
        net_tcp_send_bytes(fd, sp)
        net_tcp_recv_bytes(fd, 4096)
        pool.fds.push(fd)
        pool.in_use.push(1)
    return fd

fn pg_release(&pool: PgPool, fd: int):
    let mut i: int = 0
    while i < len(pool.fds):
        if pool.fds[i] == fd:
            pool.in_use[i] = 0
            return
        i = i + 1

// SQL Schema Migration Runner (tracks applied versions cleanly)
model PgMigration:
    version: int
    name: string
    sql: string

model PgMigrator:
    migs: vector[PgMigration]
    applied_versions: vector[int]

fn pg_migrator_new() -> PgMigrator:
    let ms: vector[PgMigration] = []
    let av: vector[int] = []
    return PgMigrator(migs=ms, applied_versions=av)

fn pg_add_migration(&m: PgMigrator, version: int, name: string, sql: string):
    m.migs.push(PgMigration(version=version, name=name, sql=sql))

fn _pg_is_applied(&m: PgMigrator, ver: int) -> int:
    let mut i: int = 0
    while i < len(m.applied_versions):
        if m.applied_versions[i] == ver: return 1
        i = i + 1
    return 0

fn pg_apply_migrations_embedded(&m: PgMigrator, db_path: string) -> int:
    // Executes pending migrations idempotently against Cluster's pure ACID B+Tree/WAL engine
    db := sql_open(db_path)
    if db.sql_find_table("_pg_migrations") < 0:
        db.sql_exec("CREATE TABLE _pg_migrations (version INT, name TEXT)")
    res := db.sql_exec("SELECT version FROM _pg_migrations")
    let mut r: int = 0
    while r < res.nrows:
        vs := res.sql_cell(r, 0)
        if vs != "":
            v := to_int(vs)
            if _pg_is_applied(m, v) == 0:
                m.applied_versions.push(v)
        r = r + 1
    let mut applied_now: int = 0
    let mut i: int = 0
    while i < len(m.migs):
        ver := m.migs[i].version
        if _pg_is_applied(m, ver) == 0:
            db.sql_exec(m.migs[i].sql)
            db.sql_exec("INSERT INTO _pg_migrations (version, name) VALUES (" + str(ver) + ", '" + m.migs[i].name + "')")
            m.applied_versions.push(ver)
            applied_now = applied_now + 1
        i = i + 1
    db.sql_save()
    return applied_now

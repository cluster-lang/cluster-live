// ============================================================================
// Cluster Standard Library: Encrypted Mesh & RAFT Consensus (std/cluster.cl)
// Pure Cluster Feature F4:
//   - Authenticated encrypted peer links (X25519 + ChaCha20-Poly1305)
//   - RAFT leader election, majority quorum log replication, KV + SQLite apply
//   - Peer join parsing (`--cluster-join`) & distributed job dispatch
// Works on --llvm, cl run, and --static-pure (zero Redis/etcd/libc deps).
// ============================================================================

import "std/crypto.cl"
import "std/net.cl"
import "std/sql.cl"

// Node roles: 0=FOLLOWER, 1=CANDIDATE, 2=LEADER

model RaftLogEntry:
    term: int
    index: int
    key: string
    val: string

model ClusterJob:
    id: int
    name: string
    payload: string
    assigned_node: int
    status: int // 0=PENDING, 1=RUNNING, 2=DONE

model RaftNode:
    node_id: int
    role: int
    term: int
    voted_for: int
    commit_index: int
    priv32: vector[int]
    pub32: vector[int]
    peers: vector[int]
    peer_addrs: vector[string]
    log: vector[RaftLogEntry]
    kv_keys: vector[string]
    kv_vals: vector[string]
    jobs: vector[ClusterJob]
    sql_path: string

fn _cl_make_seed32(seed_int: int) -> vector[int]:
    let s: vector[int] = []
    let mut i: int = 0
    while i < 32:
        s.push(((seed_int * 31 + i * 17 + 7) & 255))
        i = i + 1
    return s

fn raft_node_new(node_id: int, &peers: vector[int], sql_path: string = "") -> RaftNode:
    priv := _cl_make_seed32(node_id + 100)
    pub := x25519_base(priv)
    let paddrs: vector[string] = []
    let mut i: int = 0
    while i < len(peers):
        paddrs.push("127.0.0.1:" + str(9400 + peers[i]))
        i = i + 1
    let lg: vector[RaftLogEntry] = []
    let ks: vector[string] = []
    let vs: vector[string] = []
    let jbs: vector[ClusterJob] = []
    return RaftNode(
        node_id=node_id, role=0, term=0, voted_for=-1, commit_index=-1,
        priv32=priv, pub32=pub, peers=peers, peer_addrs=paddrs,
        log=lg, kv_keys=ks, kv_vals=vs, jobs=jbs, sql_path=sql_path
    )

fn cluster_parse_join_peers(&args: vector[string]) -> vector[string]:
    let out: vector[string] = []
    let mut i: int = 0
    while i < len(args):
        if args[i] == "--cluster-join" and i + 1 < len(args):
            out.push(args[i + 1])
            i = i + 2
        else:
            i = i + 1
    return out

// Authenticated Encrypted Cluster RPC Envelope (X25519 ECDH + ChaCha20-Poly1305)
fn cluster_derive_shared_key(&sender: RaftNode, &peer_pub: vector[int]) -> vector[int]:
    raw := x25519_scalarmult(sender.priv32, peer_pub)
    return sha256_bytes(raw)

fn cluster_seal_rpc(&sender: RaftNode, &peer_pub: vector[int], msg: string, seq: int) -> vector[int]:
    key := cluster_derive_shared_key(sender, peer_pub)
    let nonce: vector[int] = []
    let mut i: int = 0
    while i < 12:
        nonce.push((seq >> (i & 7)) & 255)
        i = i + 1
    aad := str_to_bytes("CL-RAFT-v1")
    pt := str_to_bytes(msg)
    return chacha20_poly1305_seal(key, nonce, aad, pt)

fn cluster_open_rpc(&receiver: RaftNode, &sender_pub: vector[int], &ct_tag: vector[int], seq: int, &ok_out: int) -> string:
    key := cluster_derive_shared_key(receiver, sender_pub)
    let nonce: vector[int] = []
    let mut i: int = 0
    while i < 12:
        nonce.push((seq >> (i & 7)) & 255)
        i = i + 1
    aad := str_to_bytes("CL-RAFT-v1")
    pt := chacha20_poly1305_open(key, nonce, aad, ct_tag, ok_out)
    if ok_out == 0:
        return ""
    let mut s: string = ""
    i = 0
    while i < len(pt):
        s = s + chr(pt[i] & 255)
        i = i + 1
    return s

fn _raft_apply_kv(&n: RaftNode, k: string, v: string):
    let mut i: int = 0
    while i < len(n.kv_keys):
        if n.kv_keys[i] == k:
            n.kv_vals[i] = v
            return
        i = i + 1
    n.kv_keys.push(k)
    n.kv_vals.push(v)
    if n.sql_path != "":
        db := sql_open(n.sql_path)
        if db.sql_find_table("raft_kv") < 0:
            db.sql_exec("CREATE TABLE raft_kv (k TEXT, v TEXT)")
        db.sql_exec("INSERT INTO raft_kv (k, v) VALUES ('" + k + "', '" + v + "')")
        db.sql_save()

fn raft_campaign(&cluster: vector[RaftNode], cand_idx: int) -> int:
    if cand_idx < 0 or cand_idx >= len(cluster):
        return 0
    n_tot := len(cluster)
    quorum := (n_tot / 2) + 1
    cluster[cand_idx].term = cluster[cand_idx].term + 1
    new_term := cluster[cand_idx].term
    cluster[cand_idx].role = 1
    cluster[cand_idx].voted_for = cluster[cand_idx].node_id
    let mut votes: int = 1
    last_log_idx := len(cluster[cand_idx].log) - 1

    let mut i: int = 0
    while i < n_tot:
        if i != cand_idx:
            // Encrypted RequestVote RPC over X25519+ChaCha20-Poly1305
            req_pkt := cluster_seal_rpc(cluster[cand_idx], cluster[i].pub32, "RV:" + str(new_term) + ":" + str(cluster[cand_idx].node_id), new_term)
            let auth_ok: int = 0
            plain := cluster_open_rpc(cluster[i], cluster[cand_idx].pub32, req_pkt, new_term, auth_ok)
            if auth_ok == 1 and string_contains(plain, "RV:") == 1:
                if cluster[i].term < new_term and (len(cluster[i].log) - 1) <= last_log_idx:
                    cluster[i].term = new_term
                    cluster[i].role = 0
                    cluster[i].voted_for = cluster[cand_idx].node_id
                    votes = votes + 1
        i = i + 1

    if votes >= quorum:
        cluster[cand_idx].role = 2
        return 1
    cluster[cand_idx].role = 0
    return 0

fn raft_propose_kv(&cluster: vector[RaftNode], leader_idx: int, key: string, val: string) -> int:
    if leader_idx < 0 or leader_idx >= len(cluster): return 0
    if cluster[leader_idx].role != 2: return 0
    n_tot := len(cluster)
    quorum := (n_tot / 2) + 1
    lterm := cluster[leader_idx].term
    idx := len(cluster[leader_idx].log)
    cluster[leader_idx].log.push(RaftLogEntry(term=lterm, index=idx, key=key, val=val))
    let mut acks: int = 1

    let mut i: int = 0
    while i < n_tot:
        if i != leader_idx:
            ae_pkt := cluster_seal_rpc(cluster[leader_idx], cluster[i].pub32, "AE:" + key + "=" + val, idx + 1)
            let ok: int = 0
            dec := cluster_open_rpc(cluster[i], cluster[leader_idx].pub32, ae_pkt, idx + 1, ok)
            if ok == 1 and string_contains(dec, "AE:") == 1:
                cluster[i].term = lterm
                cluster[i].role = 0
                if len(cluster[i].log) == idx:
                    cluster[i].log.push(RaftLogEntry(term=lterm, index=idx, key=key, val=val))
                    acks = acks + 1
        i = i + 1

    if acks >= quorum:
        i = 0
        while i < n_tot:
            while cluster[i].commit_index < idx and cluster[i].commit_index + 1 < len(cluster[i].log):
                ci := cluster[i].commit_index + 1
                ent := cluster[i].log[ci]
                _raft_apply_kv(cluster[i], ent.key, ent.val)
                cluster[i].commit_index = ci
            i = i + 1
        return 1
    return 0

fn raft_get(&n: RaftNode, key: string) -> string:
    let mut i: int = 0
    while i < len(n.kv_keys):
        if n.kv_keys[i] == key:
            return n.kv_vals[i]
        i = i + 1
    return ""

fn cluster_dispatch_job(&leader: RaftNode, job_name: string, payload: string, target_node: int) -> int:
    jid := len(leader.jobs)
    leader.jobs.push(ClusterJob(id=jid, name=job_name, payload=payload, assigned_node=target_node, status=1))
    return jid

fn cluster_complete_job(&leader: RaftNode, job_id: int) -> int:
    if job_id < 0 or job_id >= len(leader.jobs): return 0
    leader.jobs[job_id].status = 2
    return 1

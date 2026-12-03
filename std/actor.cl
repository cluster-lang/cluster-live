// ============================================================================
// Cluster Standard Library: Supervised Actor System (std/actor.cl)
// Pure Cluster Erlang-style actors with typed mailboxes, isolation,
// and ONE_FOR_ONE / ONE_FOR_ALL supervision trees.
// Works on --llvm, cl run (cl-il), and --static-pure.
// ============================================================================

// Built-in behavior IDs
// 0 = MANUAL (user pops messages via actor_recv)
// 1 = COUNTER (adds msg.ival to state_i; crashes if kind == MSG_CRASH)
// 2 = PING_PONG (replies to sender with kind=MSG_PONG, ival=msg.ival + 1)
// 3 = FORWARDER (forwards message to state_i actor ID)

// Supervisor strategies
// 1 = SUP_ONE_FOR_ONE
// 2 = SUP_ONE_FOR_ALL

// Standard message kinds
// 1 = MSG_DATA
// 2 = MSG_ADD
// 3 = MSG_PING
// 4 = MSG_PONG
// 99 = MSG_CRASH

model ActorMsg:
    kind: int
    sender: int
    payload: string
    ival: int

model ActorSlot:
    id: int
    name: string
    sup_id: int
    behavior_id: int
    init_i: int
    init_s: string
    state_i: int
    state_s: string
    alive: int
    restarts: int
    inbox_kinds: vector[int]
    inbox_senders: vector[int]
    inbox_payloads: vector[string]
    inbox_ivals: vector[int]
    inbox_head: int

model Supervisor:
    id: int
    strategy: int
    max_restarts: int
    total_restarts: int
    children: vector[int]

model ActorSystem:
    actors: vector[ActorSlot]
    sups: vector[Supervisor]
    dead_letters: int

fn actor_sys_new() -> ActorSystem:
    let acs: vector[ActorSlot] = []
    let sups: vector[Supervisor] = []
    return ActorSystem(actors=acs, sups=sups, dead_letters=0)

fn actor_sup_new(&sys: ActorSystem, strategy: int = 1, max_restarts: int = 3) -> int:
    sid := len(sys.sups)
    let ch: vector[int] = []
    sys.sups.push(Supervisor(id=sid, strategy=strategy, max_restarts=max_restarts, total_restarts=0, children=ch))
    return sid

fn actor_spawn(&sys: ActorSystem, name: string, sup_id: int = -1, behavior_id: int = 0, init_i: int = 0, init_s: string = "") -> int:
    aid := len(sys.actors)
    let ik: vector[int] = []
    let isd: vector[int] = []
    let ip: vector[string] = []
    let iv: vector[int] = []
    sys.actors.push(ActorSlot(
        id=aid, name=name, sup_id=sup_id, behavior_id=behavior_id,
        init_i=init_i, init_s=init_s, state_i=init_i, state_s=init_s,
        alive=1, restarts=0,
        inbox_kinds=ik, inbox_senders=isd, inbox_payloads=ip, inbox_ivals=iv, inbox_head=0
    ))
    if sup_id >= 0 and sup_id < len(sys.sups):
        sys.sups[sup_id].children.push(aid)
    return aid

fn actor_send(&sys: ActorSystem, to_id: int, kind: int, payload: string = "", ival: int = 0, sender: int = -1) -> int:
    if to_id < 0 or to_id >= len(sys.actors):
        sys.dead_letters = sys.dead_letters + 1
        return 0
    if sys.actors[to_id].alive == 0:
        sys.dead_letters = sys.dead_letters + 1
        return 0
    sys.actors[to_id].inbox_kinds.push(kind)
    sys.actors[to_id].inbox_senders.push(sender)
    sys.actors[to_id].inbox_payloads.push(payload)
    sys.actors[to_id].inbox_ivals.push(ival)
    return 1

fn actor_inbox_len(&sys: ActorSystem, aid: int) -> int:
    if aid < 0 or aid >= len(sys.actors):
        return 0
    return len(sys.actors[aid].inbox_kinds) - sys.actors[aid].inbox_head

fn actor_recv(&sys: ActorSystem, aid: int, &out: ActorMsg) -> int:
    if aid < 0 or aid >= len(sys.actors):
        return 0
    h := sys.actors[aid].inbox_head
    if h >= len(sys.actors[aid].inbox_kinds):
        return 0
    out.kind = sys.actors[aid].inbox_kinds[h]
    out.sender = sys.actors[aid].inbox_senders[h]
    out.payload = sys.actors[aid].inbox_payloads[h]
    out.ival = sys.actors[aid].inbox_ivals[h]
    sys.actors[aid].inbox_head = h + 1
    return 1

fn _actor_reset_one(&sys: ActorSystem, aid: int):
    sys.actors[aid].state_i = sys.actors[aid].init_i
    sys.actors[aid].state_s = sys.actors[aid].init_s
    sys.actors[aid].alive = 1
    sys.actors[aid].restarts = sys.actors[aid].restarts + 1

fn actor_crash(&sys: ActorSystem, aid: int):
    if aid < 0 or aid >= len(sys.actors):
        return
    sys.actors[aid].alive = 0
    sid := sys.actors[aid].sup_id
    if sid < 0 or sid >= len(sys.sups):
        return
    if sys.sups[sid].total_restarts >= sys.sups[sid].max_restarts:
        // Escalation / max restarts exceeded: shut down all children
        if sys.sups[sid].strategy == 2:
            let mut k: int = 0
            while k < len(sys.sups[sid].children):
                cid := sys.sups[sid].children[k]
                sys.actors[cid].alive = 0
                k = k + 1
        return
    sys.sups[sid].total_restarts = sys.sups[sid].total_restarts + 1
    if sys.sups[sid].strategy == 1:
        _actor_reset_one(sys, aid)
    elif sys.sups[sid].strategy == 2:
        let mut i: int = 0
        while i < len(sys.sups[sid].children):
            cid := sys.sups[sid].children[i]
            _actor_reset_one(sys, cid)
            i = i + 1

fn actor_step(&sys: ActorSystem, aid: int) -> int:
    if aid < 0 or aid >= len(sys.actors):
        return 0
    if sys.actors[aid].alive == 0 or sys.actors[aid].behavior_id == 0:
        return 0
    m := ActorMsg(kind=0, sender=-1, payload="", ival=0)
    if actor_recv(sys, aid, m) == 0:
        return 0
    if m.kind == 99:
        actor_crash(sys, aid)
        return 1
    bid := sys.actors[aid].behavior_id
    if bid == 1:
        if m.kind == 2:
            sys.actors[aid].state_i = sys.actors[aid].state_i + m.ival
    elif bid == 2:
        if m.kind == 3 and m.sender >= 0:
            actor_send(sys, m.sender, 4, m.payload, m.ival + 1, aid)
            sys.actors[aid].state_i = sys.actors[aid].state_i + 1
    elif bid == 3:
        target := sys.actors[aid].state_i
        if target >= 0:
            actor_send(sys, target, m.kind, m.payload, m.ival, aid)
    return 1

fn actor_run_until_idle(&sys: ActorSystem, max_steps: int = 1000) -> int:
    let mut steps: int = 0
    while steps < max_steps:
        let mut did: int = 0
        let mut i: int = 0
        while i < len(sys.actors):
            if actor_step(sys, i) == 1:
                did = 1
                steps = steps + 1
            i = i + 1
        if did == 0:
            break
    return steps

fn actor_alive(&sys: ActorSystem, aid: int) -> int:
    return sys.actors[aid].alive

fn actor_restarts(&sys: ActorSystem, aid: int) -> int:
    return sys.actors[aid].restarts

fn actor_state_int(&sys: ActorSystem, aid: int) -> int:
    return sys.actors[aid].state_i

fn actor_set_state_int(&sys: ActorSystem, aid: int, v: int):
    sys.actors[aid].state_i = v

fn actor_find(&sys: ActorSystem, name: string) -> int:
    let mut i: int = 0
    while i < len(sys.actors):
        if sys.actors[i].name == name:
            return i
        i = i + 1
    return -1

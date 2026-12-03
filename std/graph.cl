// Cluster Standard Library: Graph Theory & Network Algorithms (std/graph.cl)
// Pure Cluster: BFS, DFS, Topological Sort, Tarjan SCC, Dijkstra, Bellman-Ford,
// Floyd-Warshall, A*, Kruskal MST, Prim MST, Dinic Max-Flow/Min-Cut, Hopcroft-Karp.

import "std/collections.cl"

model Graph:
    n: int
    directed: int
    adj_to: vector[vector[int]]
    adj_w: vector[vector[int]]
    edge_u: vector[int]
    edge_v: vector[int]
    edge_w: vector[int]

fn graph_new(n_verts: int, directed: int = 1) -> Graph:
    let at: vector[vector[int]] = []
    let aw: vector[vector[int]] = []
    let mut i: int = 0
    while i < n_verts:
        let r1: vector[int] = []
        let r2: vector[int] = []
        at.push(r1)
        aw.push(r2)
        i = i + 1
    return Graph(n=n_verts, directed=directed, adj_to=at, adj_w=aw)

fn graph_add_edge(&g: Graph, u: int, v: int, w: int = 1):
    if u < 0 or u >= g.n or v < 0 or v >= g.n:
        return
    r_to := g.adj_to[u]
    r_w := g.adj_w[u]
    r_to.push(v)
    r_w.push(w)
    g.adj_to[u] = r_to
    g.adj_w[u] = r_w
    g.edge_u.push(u)
    g.edge_v.push(v)
    g.edge_w.push(w)
    if g.directed == 0 and u != v:
        r2_to := g.adj_to[v]
        r2_w := g.adj_w[v]
        r2_to.push(u)
        r2_w.push(w)
        g.adj_to[v] = r2_to
        g.adj_w[v] = r2_w

fn graph_bfs(&g: Graph, src: int) -> vector[int]:
    let order: vector[int] = []
    if src < 0 or src >= g.n:
        return order
    let vis: vector[int] = []
    let mut i: int = 0
    while i < g.n:
        vis.push(0)
        i = i + 1
    q := Queue()
    vis[src] = 1
    q.enqueue(src)
    while q.is_empty() == 0:
        u := q.dequeue()
        order.push(u)
        nbrs := g.adj_to[u]
        let mut ni: int = 0
        while ni < len(nbrs):
            v := nbrs[ni]
            if vis[v] == 0:
                vis[v] = 1
                q.enqueue(v)
            ni = ni + 1
    return order

fn _dfs_rec(&g: Graph, u: int, &vis: vector[int], &order: vector[int]):
    vis[u] = 1
    order.push(u)
    nbrs := g.adj_to[u]
    let mut i: int = 0
    while i < len(nbrs):
        v := nbrs[i]
        if vis[v] == 0:
            _dfs_rec(g, v, vis, order)
        i = i + 1

fn graph_dfs(&g: Graph, src: int) -> vector[int]:
    let order: vector[int] = []
    if src < 0 or src >= g.n:
        return order
    let vis: vector[int] = []
    let mut i: int = 0
    while i < g.n:
        vis.push(0)
        i = i + 1
    _dfs_rec(g, src, vis, order)
    return order

fn graph_toposort(&g: Graph) -> vector[int]:
    let indeg: vector[int] = []
    let mut i: int = 0
    while i < g.n:
        indeg.push(0)
        i = i + 1
    i = 0
    while i < g.n:
        nbrs := g.adj_to[i]
        let mut j: int = 0
        while j < len(nbrs):
            v := nbrs[j]
            indeg[v] = indeg[v] + 1
            j = j + 1
        i = i + 1
    q := Queue()
    i = 0
    while i < g.n:
        if indeg[i] == 0:
            q.enqueue(i)
        i = i + 1
    let res: vector[int] = []
    while q.is_empty() == 0:
        u := q.dequeue()
        res.push(u)
        nbrs := g.adj_to[u]
        let mut j: int = 0
        while j < len(nbrs):
            v := nbrs[j]
            indeg[v] = indeg[v] - 1
            if indeg[v] == 0:
                q.enqueue(v)
            j = j + 1
    return res

fn _tarjan_dfs(&g: Graph, u: int, &timer: int, &num_comps: int, &dfn: vector[int], &low: vector[int], &in_st: vector[int], &st: vector[int], &comp: vector[int]):
    timer = timer + 1
    dfn[u] = timer
    low[u] = timer
    st.push(u)
    in_st[u] = 1
    nbrs := g.adj_to[u]
    let mut i: int = 0
    while i < len(nbrs):
        v := nbrs[i]
        if dfn[v] == 0:
            _tarjan_dfs(g, v, timer, num_comps, dfn, low, in_st, st, comp)
            if low[v] < low[u]:
                low[u] = low[v]
        elif in_st[v] == 1:
            if dfn[v] < low[u]:
                low[u] = dfn[v]
        i = i + 1
    if low[u] == dfn[u]:
        cid := num_comps
        num_comps = num_comps + 1
        while len(st) > 0:
            w := st.pop()
            in_st[w] = 0
            comp[w] = cid
            if w == u:
                break

fn graph_tarjan_scc(&g: Graph) -> vector[int]:
    let dfn: vector[int] = []
    let low: vector[int] = []
    let in_st: vector[int] = []
    let comp: vector[int] = []
    let st: vector[int] = []
    let mut i: int = 0
    while i < g.n:
        dfn.push(0)
        low.push(0)
        in_st.push(0)
        comp.push(-1)
        i = i + 1
    let mut timer: int = 0
    let mut num_comps: int = 0
    i = 0
    while i < g.n:
        if dfn[i] == 0:
            _tarjan_dfs(g, i, timer, num_comps, dfn, low, in_st, st, comp)
        i = i + 1
    return comp

fn _gheap_push(&hd: vector[int], &hn: vector[int], d: int, u: int):
    hd.push(d)
    hn.push(u)
    let mut idx: int = len(hd) - 1
    while idx > 0:
        p := (idx - 1) / 2
        if hd[idx] < hd[p]:
            td := hd[idx]
            tu := hn[idx]
            hd[idx] = hd[p]
            hn[idx] = hn[p]
            hd[p] = td
            hn[p] = tu
            idx = p
        else:
            break

fn _gheap_pop(&hd: vector[int], &hn: vector[int], &out_d: int, &out_u: int):
    out_d = hd[0]
    out_u = hn[0]
    ld := hd.pop()
    lu := hn.pop()
    n := len(hd)
    if n > 0:
        hd[0] = ld
        hn[0] = lu
        let mut idx: int = 0
        while 1 == 1:
            l := idx * 2 + 1
            r := idx * 2 + 2
            let mut sm: int = idx
            if l < n and hd[l] < hd[sm]: sm = l
            if r < n and hd[r] < hd[sm]: sm = r
            if sm == idx:
                break
            td := hd[idx]
            tu := hn[idx]
            hd[idx] = hd[sm]
            hn[idx] = hn[sm]
            hd[sm] = td
            hn[sm] = tu
            idx = sm

fn graph_dijkstra(&g: Graph, src: int) -> vector[int]:
    inf := 1000000000000000
    let dist: vector[int] = []
    let mut i: int = 0
    while i < g.n:
        dist.push(inf)
        i = i + 1
    if src < 0 or src >= g.n:
        return dist
    dist[src] = 0
    let hd: vector[int] = []
    let hn: vector[int] = []
    _gheap_push(hd, hn, 0, src)
    while len(hd) > 0:
        let mut d: int = 0
        let mut u: int = 0
        _gheap_pop(hd, hn, d, u)
        if d > dist[u]:
            continue
        nbrs := g.adj_to[u]
        wts := g.adj_w[u]
        let mut j: int = 0
        while j < len(nbrs):
            v := nbrs[j]
            nd := d + wts[j]
            if nd < dist[v]:
                dist[v] = nd
                _gheap_push(hd, hn, nd, v)
            j = j + 1
    return dist

fn graph_astar(&g: Graph, src: int, dst: int, &h: vector[int]) -> int:
    inf := 1000000000000000
    if src < 0 or src >= g.n or dst < 0 or dst >= g.n:
        return -1
    let gscore: vector[int] = []
    let mut i: int = 0
    while i < g.n:
        gscore.push(inf)
        i = i + 1
    gscore[src] = 0
    let hd: vector[int] = []
    let hn: vector[int] = []
    let mut h0: int = 0
    if src < len(h): h0 = h[src]
    _gheap_push(hd, hn, h0, src)
    while len(hd) > 0:
        let mut f: int = 0
        let mut u: int = 0
        _gheap_pop(hd, hn, f, u)
        if u == dst:
            return gscore[dst]
        let mut hu: int = 0
        if u < len(h): hu = h[u]
        if f - hu > gscore[u]:
            continue
        nbrs := g.adj_to[u]
        wts := g.adj_w[u]
        let mut j: int = 0
        while j < len(nbrs):
            v := nbrs[j]
            ng := gscore[u] + wts[j]
            if ng < gscore[v]:
                gscore[v] = ng
                let mut hv: int = 0
                if v < len(h): hv = h[v]
                _gheap_push(hd, hn, ng + hv, v)
            j = j + 1
    return -1

fn graph_bellman_ford(&g: Graph, src: int, &has_neg_cycle: int) -> vector[int]:
    inf := 1000000000000000
    has_neg_cycle = 0
    let dist: vector[int] = []
    let mut i: int = 0
    while i < g.n:
        dist.push(inf)
        i = i + 1
    if src < 0 or src >= g.n:
        return dist
    dist[src] = 0
    m := len(g.edge_u)
    let mut it: int = 0
    while it < g.n - 1:
        let mut changed: int = 0
        let mut ei: int = 0
        while ei < m:
            u := g.edge_u[ei]
            v := g.edge_v[ei]
            w := g.edge_w[ei]
            if dist[u] < inf and dist[u] + w < dist[v]:
                dist[v] = dist[u] + w
                changed = 1
            if g.directed == 0 and dist[v] < inf and dist[v] + w < dist[u]:
                dist[u] = dist[v] + w
                changed = 1
            ei = ei + 1
        if changed == 0:
            break
        it = it + 1
    let mut ei2: int = 0
    while ei2 < m:
        u := g.edge_u[ei2]
        v := g.edge_v[ei2]
        w := g.edge_w[ei2]
        if dist[u] < inf and dist[u] + w < dist[v]:
            has_neg_cycle = 1
            break
        ei2 = ei2 + 1
    return dist

fn graph_floyd_warshall(&g: Graph) -> vector[int]:
    inf := 1000000000000000
    n := g.n
    let mat: vector[int] = []
    let mut i: int = 0
    while i < n * n:
        mat.push(inf)
        i = i + 1
    i = 0
    while i < n:
        mat[i * n + i] = 0
        nbrs := g.adj_to[i]
        wts := g.adj_w[i]
        let mut j: int = 0
        while j < len(nbrs):
            v := nbrs[j]
            if wts[j] < mat[i * n + v]:
                mat[i * n + v] = wts[j]
            j = j + 1
        i = i + 1
    let mut k: int = 0
    while k < n:
        i = 0
        while i < n:
            dik := mat[i * n + k]
            if dik < inf:
                let mut j: int = 0
                while j < n:
                    dkj := mat[k * n + j]
                    if dkj < inf and dik + dkj < mat[i * n + j]:
                        mat[i * n + j] = dik + dkj
                    j = j + 1
            i = i + 1
        k = k + 1
    return mat

fn graph_kruskal_mst(&g: Graph) -> int:
    m := len(g.edge_u)
    let eidx: vector[int] = []
    let mut i: int = 0
    while i < m:
        eidx.push(i)
        i = i + 1
    // Insertion/selection sort by edge_w (fast & compact; heap-sort if large)
    let hd: vector[int] = []
    let hn: vector[int] = []
    i = 0
    while i < m:
        _gheap_push(hd, hn, g.edge_w[i], i)
        i = i + 1
    dsu := disjoint_set_new(g.n)
    let mut total: int = 0
    while len(hd) > 0:
        let mut w: int = 0
        let mut eid: int = 0
        _gheap_pop(hd, hn, w, eid)
        if dsu.union(g.edge_u[eid], g.edge_v[eid]) == 1:
            total = total + w
    return total

fn graph_prim_mst(&g: Graph, root: int = 0) -> int:
    let in_mst: vector[int] = []
    let mut i: int = 0
    while i < g.n:
        in_mst.push(0)
        i = i + 1
    let hd: vector[int] = []
    let hn: vector[int] = []
    _gheap_push(hd, hn, 0, root)
    let mut total: int = 0
    while len(hd) > 0:
        let mut w: int = 0
        let mut u: int = 0
        _gheap_pop(hd, hn, w, u)
        if in_mst[u] == 1:
            continue
        in_mst[u] = 1
        total = total + w
        nbrs := g.adj_to[u]
        wts := g.adj_w[u]
        let mut j: int = 0
        while j < len(nbrs):
            v := nbrs[j]
            if in_mst[v] == 0:
                _gheap_push(hd, hn, wts[j], v)
            j = j + 1
    return total

// Dinic's Max-Flow Algorithm (O(V^2 E))
fn _dinic_bfs(n: int, s: int, t: int, &head: vector[int], &to: vector[int], &nxt: vector[int], &cap: vector[int], &lvl: vector[int]) -> int:
    let mut i: int = 0
    while i < n:
        lvl[i] = -1
        i = i + 1
    q := Queue()
    lvl[s] = 0
    q.enqueue(s)
    while q.is_empty() == 0:
        u := q.dequeue()
        let mut e: int = head[u]
        while e != -1:
            if cap[e] > 0 and lvl[to[e]] < 0:
                lvl[to[e]] = lvl[u] + 1
                q.enqueue(to[e])
            e = nxt[e]
    if lvl[t] >= 0:
        return 1
    return 0

fn _dinic_dfs(u: int, t: int, pushed: int, &ptr: vector[int], &to: vector[int], &nxt: vector[int], &cap: vector[int], &lvl: vector[int]) -> int:
    if pushed == 0 or u == t:
        return pushed
    while ptr[u] != -1:
        eid := ptr[u]
        v := to[eid]
        if lvl[u] + 1 == lvl[v] and cap[eid] > 0:
            let mut tr_cap: int = pushed
            if cap[eid] < tr_cap:
                tr_cap = cap[eid]
            tr := _dinic_dfs(v, t, tr_cap, ptr, to, nxt, cap, lvl)
            if tr > 0:
                cap[eid] = cap[eid] - tr
                cap[eid ^ 1] = cap[eid ^ 1] + tr
                return tr
        ptr[u] = nxt[eid]
    return 0

fn graph_dinic_maxflow(&g: Graph, s: int, t: int) -> int:
    if s < 0 or s >= g.n or t < 0 or t >= g.n or s == t:
        return 0
    let head: vector[int] = []
    let lvl: vector[int] = []
    let ptr: vector[int] = []
    let mut i: int = 0
    while i < g.n:
        head.push(-1)
        lvl.push(-1)
        ptr.push(-1)
        i = i + 1
    let to: vector[int] = []
    let nxt: vector[int] = []
    let cap: vector[int] = []
    m := len(g.edge_u)
    i = 0
    while i < m:
        u := g.edge_u[i]
        v := g.edge_v[i]
        c := g.edge_w[i]
        // Forward edge
        e1 := len(to)
        to.push(v)
        nxt.push(head[u])
        cap.push(c)
        head[u] = e1
        // Reverse edge
        e2 := len(to)
        to.push(u)
        nxt.push(head[v])
        if g.directed == 0: cap.push(c)
        else: cap.push(0)
        head[v] = e2
        i = i + 1
    inf := 1000000000000000
    let mut flow: int = 0
    while _dinic_bfs(g.n, s, t, head, to, nxt, cap, lvl) == 1:
        i = 0
        while i < g.n:
            ptr[i] = head[i]
            i = i + 1
        while 1 == 1:
            pushed := _dinic_dfs(s, t, inf, ptr, to, nxt, cap, lvl)
            if pushed == 0:
                break
            flow = flow + pushed
    return flow

// Hopcroft-Karp Maximum Bipartite Matching (O(E sqrt(V)))
fn _hk_bfs(n_left: int, &adj: vector[vector[int]], &pair_u: vector[int], &pair_v: vector[int], &dist: vector[int], inf: int) -> int:
    q := Queue()
    let mut u: int = 0
    while u < n_left:
        if pair_u[u] == -1:
            dist[u] = 0
            q.enqueue(u)
        else:
            dist[u] = inf
        u = u + 1
    let mut found_aug: int = 0
    while q.is_empty() == 0:
        cur := q.dequeue()
        nbrs := adj[cur]
        let mut j: int = 0
        while j < len(nbrs):
            v := nbrs[j]
            pu := pair_v[v]
            if pu == -1:
                found_aug = 1
            elif dist[pu] == inf:
                dist[pu] = dist[cur] + 1
                q.enqueue(pu)
            j = j + 1
    return found_aug

fn _hk_dfs(u: int, &adj: vector[vector[int]], &pair_u: vector[int], &pair_v: vector[int], &dist: vector[int], inf: int) -> int:
    nbrs := adj[u]
    let mut j: int = 0
    while j < len(nbrs):
        v := nbrs[j]
        pu := pair_v[v]
        if pu == -1:
            pair_v[v] = u
            pair_u[u] = v
            return 1
        if dist[pu] == dist[u] + 1:
            if _hk_dfs(pu, adj, pair_u, pair_v, dist, inf) == 1:
                pair_v[v] = u
                pair_u[u] = v
                return 1
        j = j + 1
    dist[u] = inf
    return 0

fn graph_hopcroft_karp(n_left: int, n_right: int, &edges_u: vector[int], &edges_v: vector[int]) -> int:
    let adj: vector[vector[int]] = []
    let pair_u: vector[int] = []
    let dist: vector[int] = []
    let pair_v: vector[int] = []
    let mut i: int = 0
    while i < n_left:
        let r: vector[int] = []
        adj.push(r)
        pair_u.push(-1)
        dist.push(0)
        i = i + 1
    i = 0
    while i < n_right:
        pair_v.push(-1)
        i = i + 1
    i = 0
    while i < len(edges_u):
        u := edges_u[i]
        v := edges_v[i]
        if u >= 0 and u < n_left and v >= 0 and v < n_right:
            row := adj[u]
            row.push(v)
            adj[u] = row
        i = i + 1
    inf := 1000000000
    let mut matching: int = 0
    while _hk_bfs(n_left, adj, pair_u, pair_v, dist, inf) == 1:
        let mut u: int = 0
        while u < n_left:
            if pair_u[u] == -1:
                if _hk_dfs(u, adj, pair_u, pair_v, dist, inf) == 1:
                    matching = matching + 1
            u = u + 1
    return matching

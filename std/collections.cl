// Cluster Standard Library: Full CS Algorithms & Containers (std/collections.cl)
// Pure Cluster: O(1)/O(log N) generic HashMap, HashSet, BTreeMap, BTreeSet,
// BinaryHeap, Deque, plus Trie, RadixTree, Rope, DisjointSet, SkipList,
// BloomFilter, HyperLogLog, LRUCache, BitSet, and legacy Stack/Queue/StringMap.

// ----------------------------------------------------------------------------
// 1. Legacy Compatibility Containers (Stack, Queue, StringMap)
// ----------------------------------------------------------------------------

model Stack:
    data: vector[int]

    fn push(&self, val: int):
        list_push(self.data, val)

    fn size(&self) -> int:
        return list_size(self.data)

    fn is_empty(&self) -> int:
        if list_size(self.data) == 0:
            return 1
        return 0

    fn pop(&self) -> int:
        if list_size(self.data) == 0:
            return 0
        return list_pop(self.data)

    fn peek(&self) -> int:
        sz := list_size(self.data)
        if sz == 0:
            return 0
        return self.data[(sz - 1)]

model Queue:
    data: vector[int]
    head: int := 0

    fn enqueue(&self, val: int):
        list_push(self.data, val)

    fn size(&self) -> int:
        return list_size(self.data) - self.head

    fn is_empty(&self) -> int:
        if self.size() <= 0:
            return 1
        return 0

    fn dequeue(&self) -> int:
        if self.is_empty() == 1:
            return 0
        val := self.data[(self.head)]
        self.head = self.head + 1
        return val

model StringMap:
    keys: vector[string]
    vals: vector[string]

    fn size(&self) -> int:
        return list_size(self.keys)

    fn index_of(&self, key: string) -> int:
        let mut i: int = 0
        sz := list_size(self.keys)
        while i < sz:
            if self.keys[i] == key:
                return i
            i = i + 1
        return -1

    fn contains(&self, key: string) -> int:
        if self.index_of(key) >= 0:
            return 1
        return 0

    fn get(&self, key: string) -> string:
        idx := self.index_of(key)
        if idx >= 0:
            return self.vals[idx]
        return ""

    fn set(&self, key: string, val: string):
        idx := self.index_of(key)
        if idx >= 0:
            self.vals[idx] = val
        else:
            list_push(self.keys, key)
            list_push(self.vals, val)

// ----------------------------------------------------------------------------
// 2. Generic O(1) HashMap[K, V] & HashSet[T]
// ----------------------------------------------------------------------------

model HashMap[K, V]:
    inner: dict[K, V]

impl[K, V] HashMap[K, V]:
    fn set(&self, key: K, val: V):
        self.inner[key] = val

    fn get_or(&self, key: K, fallback: V) -> V:
        if self.inner.has(key) == 1:
            return self.inner[key]
        return fallback

    fn get(&self, key: K) -> V:
        return self.inner[key]

    fn has(&self, key: K) -> int:
        return self.inner.has(key)

    fn remove(&self, key: K) -> int:
        return self.inner.remove(key)

    fn len(&self) -> int:
        return len(self.inner)

    fn keys(&self) -> vector[K]:
        return self.inner.keys()

    fn values(&self) -> vector[V]:
        return self.inner.values()

fn hashmap_new[K, V]() -> HashMap[K, V]:
    d := dict[K, V]()
    return HashMap[K, V](inner=d)

model HashSet[T]:
    inner: dict[T, int]

impl[T] HashSet[T]:
    fn add(&self, item: T):
        self.inner[item] = 1

    fn has(&self, item: T) -> int:
        return self.inner.has(item)

    fn remove(&self, item: T) -> int:
        return self.inner.remove(item)

    fn len(&self) -> int:
        return len(self.inner)

    fn items(&self) -> vector[T]:
        return self.inner.keys()

fn hashset_new[T]() -> HashSet[T]:
    d := dict[T, int]()
    return HashSet[T](inner=d)

// ----------------------------------------------------------------------------
// 3. Generic O(log N) Ordered BTreeMap[K, V] & BTreeSet[T] (AVL-balanced arena tree)
// ----------------------------------------------------------------------------

model BTreeMap[K, V]:
    keys: vector[K]
    vals: vector[V]
    left: vector[int]
    right: vector[int]
    height: vector[int]
    root: int := -1
    count: int := 0

impl[K, V] BTreeMap[K, V]:
    fn _h(&self, n: int) -> int:
        if n < 0:
            return 0
        return self.height[n]

    fn _upd_h(&self, n: int):
        hl := self._h(self.left[n])
        hr := self._h(self.right[n])
        if hl > hr:
            self.height[n] = hl + 1
        else:
            self.height[n] = hr + 1

    fn _rot_right(&self, y: int) -> int:
        x := self.left[y]
        t2 := self.right[x]
        self.right[x] = y
        self.left[y] = t2
        self._upd_h(y)
        self._upd_h(x)
        return x

    fn _rot_left(&self, x: int) -> int:
        y := self.right[x]
        t2 := self.left[y]
        self.left[y] = x
        self.right[x] = t2
        self._upd_h(x)
        self._upd_h(y)
        return y

    fn _insert_rec(&self, node: int, key: K, val: V) -> int:
        if node < 0:
            idx := len(self.keys)
            self.keys.push(key)
            self.vals.push(val)
            self.left.push(-1)
            self.right.push(-1)
            self.height.push(1)
            self.count = self.count + 1
            return idx
        if key == self.keys[node]:
            self.vals[node] = val
            return node
        if key < self.keys[node]:
            self.left[node] = self._insert_rec(self.left[node], key, val)
        else:
            self.right[node] = self._insert_rec(self.right[node], key, val)
        self._upd_h(node)
        bal := self._h(self.left[node]) - self._h(self.right[node])
        if bal > 1:
            ln := self.left[node]
            if key < self.keys[ln]:
                return self._rot_right(node)
            self.left[node] = self._rot_left(ln)
            return self._rot_right(node)
        if bal < -1:
            rn := self.right[node]
            if self.keys[rn] < key:
                return self._rot_left(node)
            self.right[node] = self._rot_right(rn)
            return self._rot_left(node)
        return node

    fn set(&self, key: K, val: V):
        self.root = self._insert_rec(self.root, key, val)

    fn _find_idx(&self, key: K) -> int:
        let mut cur: int = self.root
        while cur >= 0:
            ck := self.keys[cur]
            if key == ck:
                return cur
            if key < ck:
                cur = self.left[cur]
            else:
                cur = self.right[cur]
        return -1

    fn has(&self, key: K) -> int:
        if self._find_idx(key) >= 0:
            return 1
        return 0

    fn get_or(&self, key: K, fallback: V) -> V:
        idx := self._find_idx(key)
        if idx >= 0:
            return self.vals[idx]
        return fallback

    fn len(&self) -> int:
        return self.count

    fn _inorder_rec(&self, node: int, &out: vector[K]):
        if node < 0:
            return
        self._inorder_rec(self.left[node], out)
        out.push(self.keys[node])
        self._inorder_rec(self.right[node], out)

    fn keys_sorted(&self) -> vector[K]:
        let out: vector[K] = []
        self._inorder_rec(self.root, out)
        return out

fn btreemap_new[K, V]() -> BTreeMap[K, V]:
    return BTreeMap[K, V](root=-1, count=0)

model BTreeSet[T]:
    map: BTreeMap[T, int]

impl[T] BTreeSet[T]:
    fn add(&self, item: T):
        self.map.set(item, 1)

    fn has(&self, item: T) -> int:
        return self.map.has(item)

    fn len(&self) -> int:
        return self.map.len()

    fn items(&self) -> vector[T]:
        return self.map.keys_sorted()

fn btreeset_new[T]() -> BTreeSet[T]:
    return BTreeSet[T](map=btreemap_new[T, int]())

// ----------------------------------------------------------------------------
// 4. Generic BinaryHeap[T] (Min-Heap) & Deque[T] (Circular Ring Buffer)
// ----------------------------------------------------------------------------

model BinaryHeap[T]:
    data: vector[T]

impl[T] BinaryHeap[T]:
    fn len(&self) -> int:
        return len(self.data)

    fn is_empty(&self) -> int:
        if len(self.data) == 0:
            return 1
        return 0

    fn push(&self, item: T):
        self.data.push(item)
        let mut idx: int = len(self.data) - 1
        while idx > 0:
            p := (idx - 1) / 2
            cur_v := self.data[idx]
            p_v := self.data[p]
            if cur_v < p_v:
                self.data[idx] = p_v
                self.data[p] = cur_v
                idx = p
            else:
                break

    fn peek(&self) -> T:
        return self.data[0]

    fn pop(&self) -> T:
        top := self.data[0]
        last := self.data.pop()
        n := len(self.data)
        if n > 0:
            self.data[0] = last
            let mut idx: int = 0
            while 1 == 1:
                l := idx * 2 + 1
                r := idx * 2 + 2
                let mut sm: int = idx
                if l < n and self.data[l] < self.data[sm]:
                    sm = l
                if r < n and self.data[r] < self.data[sm]:
                    sm = r
                if sm == idx:
                    break
                tmp := self.data[idx]
                self.data[idx] = self.data[sm]
                self.data[sm] = tmp
                idx = sm
        return top

fn binary_heap_new[T]() -> BinaryHeap[T]:
    return BinaryHeap[T]()

model Deque[T]:
    buf: vector[T]
    head: int := 0
    tail: int := 0
    count: int := 0
    cap: int := 0

impl[T] Deque[T]:
    fn len(&self) -> int:
        return self.count

    fn is_empty(&self) -> int:
        if self.count == 0:
            return 1
        return 0

    fn _grow(&self, seed: T):
        let mut new_cap: int = self.cap * 2
        if new_cap < 16:
            new_cap = 16
        let nb: vector[T] = []
        let mut i: int = 0
        while i < new_cap:
            nb.push(seed)
            i = i + 1
        let mut j: int = 0
        while j < self.count:
            idx := (self.head + j) % self.cap
            nb[j] = self.buf[idx]
            j = j + 1
        self.buf = nb
        self.head = 0
        self.tail = self.count
        self.cap = new_cap

    fn push_back(&self, val: T):
        if self.count == self.cap:
            self._grow(val)
        self.buf[self.tail] = val
        self.tail = (self.tail + 1) % self.cap
        self.count = self.count + 1

    fn push_front(&self, val: T):
        if self.count == self.cap:
            self._grow(val)
        self.head = (self.head - 1 + self.cap) % self.cap
        self.buf[self.head] = val
        self.count = self.count + 1

    fn pop_front(&self) -> T:
        v := self.buf[self.head]
        self.head = (self.head + 1) % self.cap
        self.count = self.count - 1
        return v

    fn pop_back(&self) -> T:
        self.tail = (self.tail - 1 + self.cap) % self.cap
        v := self.buf[self.tail]
        self.count = self.count - 1
        return v

    fn get(&self, idx: int) -> T:
        return self.buf[(self.head + idx) % self.cap]

fn deque_new[T]() -> Deque[T]:
    return Deque[T](head=0, tail=0, count=0, cap=0)

// ----------------------------------------------------------------------------
// 5. Trie & RadixTree (Compressed Prefix Tree)
// ----------------------------------------------------------------------------

model Trie:
    // Flat node pool: each node stores (ch_bytes, child_ids) encoded via edge dict "node:byte" -> child
    edges: dict[string, int]
    term_vals: vector[int]
    has_val: vector[int]

    fn _alloc_node(&self) -> int:
        id := len(self.term_vals)
        self.term_vals.push(0)
        self.has_val.push(0)
        return id

    fn insert(&self, word: string, val: int = 1):
        if len(self.term_vals) == 0:
            self._alloc_node()
        let mut cur: int = 0
        n := string_length(word)
        let mut i: int = 0
        while i < n:
            b := byte_at(word, i) & 255
            ek := str(cur) + ":" + str(b)
            if self.edges.has(ek) == 1:
                cur = self.edges[ek]
            else:
                nxt := self._alloc_node()
                self.edges[ek] = nxt
                cur = nxt
            i = i + 1
        self.has_val[cur] = 1
        self.term_vals[cur] = val

    fn search(&self, word: string) -> int:
        if len(self.term_vals) == 0:
            return 0
        let mut cur: int = 0
        n := string_length(word)
        let mut i: int = 0
        while i < n:
            b := byte_at(word, i) & 255
            ek := str(cur) + ":" + str(b)
            if self.edges.has(ek) == 0:
                return 0
            cur = self.edges[ek]
            i = i + 1
        return self.has_val[cur]

    fn get_or(&self, word: string, fallback: int) -> int:
        if self.search(word) == 0:
            return fallback
        let mut cur: int = 0
        n := string_length(word)
        let mut i: int = 0
        while i < n:
            b := byte_at(word, i) & 255
            cur = self.edges[str(cur) + ":" + str(b)]
            i = i + 1
        return self.term_vals[cur]

    fn starts_with(&self, prefix: string) -> int:
        if len(self.term_vals) == 0:
            return 0
        let mut cur: int = 0
        n := string_length(prefix)
        let mut i: int = 0
        while i < n:
            b := byte_at(prefix, i) & 255
            ek := str(cur) + ":" + str(b)
            if self.edges.has(ek) == 0:
                return 0
            cur = self.edges[ek]
            i = i + 1
        return 1

fn trie_new() -> Trie:
    t := Trie()
    t._alloc_node()
    return t

model RadixTree:
    labels: vector[string]
    vals: vector[int]
    is_leaf: vector[int]
    children_start: vector[vector[int]]

    fn _new_node(&self, lbl: string, leaf: int, val: int) -> int:
        id := len(self.labels)
        self.labels.push(lbl)
        self.is_leaf.push(leaf)
        self.vals.push(val)
        let ch: vector[int] = []
        self.children_start.push(ch)
        return id

    fn insert(&self, key: string, val: int = 1):
        if len(self.labels) == 0:
            self._new_node("", 0, 0)
        let mut cur: int = 0
        let mut rem: string = key
        while string_length(rem) > 0:
            let mut matched_child: int = -1
            let mut lcp: int = 0
            ch_list := self.children_start[cur]
            let mut ci: int = 0
            while ci < len(ch_list):
                cid := ch_list[ci]
                clbl := self.labels[cid]
                let mut k: int = 0
                mn := string_length(rem)
                clen := string_length(clbl)
                let mut lim: int = mn
                if clen < lim:
                    lim = clen
                while k < lim and byte_at(rem, k) == byte_at(clbl, k):
                    k = k + 1
                if k > 0:
                    matched_child = cid
                    lcp = k
                    break
                ci = ci + 1
            if matched_child == -1:
                nid := self._new_node(rem, 1, val)
                cvec := self.children_start[cur]
                cvec.push(nid)
                self.children_start[cur] = cvec
                return
            clbl := self.labels[matched_child]
            clen := string_length(clbl)
            if lcp == clen:
                rem = substring(rem, lcp, string_length(rem) - lcp)
                cur = matched_child
                if string_length(rem) == 0:
                    self.is_leaf[cur] = 1
                    self.vals[cur] = val
                    return
            else:
                // Split edge matched_child at lcp
                prefix := substring(clbl, 0, lcp)
                suffix := substring(clbl, lcp, clen - lcp)
                split_id := self._new_node(suffix, self.is_leaf[matched_child], self.vals[matched_child])
                self.children_start[split_id] = self.children_start[matched_child]
                self.labels[matched_child] = prefix
                let new_ch: vector[int] = []
                new_ch.push(split_id)
                self.children_start[matched_child] = new_ch
                if lcp == string_length(rem):
                    self.is_leaf[matched_child] = 1
                    self.vals[matched_child] = val
                    return
                self.is_leaf[matched_child] = 0
                self.vals[matched_child] = 0
                rest_rem := substring(rem, lcp, string_length(rem) - lcp)
                rem_id := self._new_node(rest_rem, 1, val)
                c2 := self.children_start[matched_child]
                c2.push(rem_id)
                self.children_start[matched_child] = c2
                return
        self.is_leaf[cur] = 1
        self.vals[cur] = val

    fn search(&self, key: string) -> int:
        if len(self.labels) == 0:
            return 0
        let mut cur: int = 0
        let mut rem: string = key
        while string_length(rem) > 0:
            let mut found: int = -1
            ch_list := self.children_start[cur]
            let mut ci: int = 0
            while ci < len(ch_list):
                cid := ch_list[ci]
                clbl := self.labels[cid]
                clen := string_length(clbl)
                if string_length(rem) >= clen and substring(rem, 0, clen) == clbl:
                    found = cid
                    rem = substring(rem, clen, string_length(rem) - clen)
                    break
                ci = ci + 1
            if found == -1:
                return 0
            cur = found
        return self.is_leaf[cur]

fn radix_tree_new() -> RadixTree:
    r := RadixTree()
    r._new_node("", 0, 0)
    return r

// ----------------------------------------------------------------------------
// 6. Rope (Balanced String Concatenation / O(log N) Split & Index)
// ----------------------------------------------------------------------------

model RopePool:
    left: vector[int]
    right: vector[int]
    weight: vector[int]
    total_len: vector[int]
    text: vector[string]

    fn new_leaf(&self, s: string) -> int:
        id := len(self.weight)
        sl := string_length(s)
        self.left.push(-1)
        self.right.push(-1)
        self.weight.push(sl)
        self.total_len.push(sl)
        self.text.push(s)
        return id

    fn concat(&self, l: int, r: int) -> int:
        if l < 0: return r
        if r < 0: return l
        id := len(self.weight)
        self.left.push(l)
        self.right.push(r)
        lw := self.total_len[l]
        rw := self.total_len[r]
        self.weight.push(lw)
        self.total_len.push(lw + rw)
        self.text.push("")
        return id

    fn char_at(&self, node: int, idx: int) -> int:
        let mut cur: int = node
        let mut k: int = idx
        while cur >= 0:
            if self.left[cur] < 0 and self.right[cur] < 0:
                if k < 0 or k >= string_length(self.text[cur]):
                    return 0
                return byte_at(self.text[cur], k)
            w := self.weight[cur]
            if k < w:
                cur = self.left[cur]
            else:
                k = k - w
                cur = self.right[cur]
        return 0

    fn _flatten_rec(&self, node: int, &chunks: vector[string]):
        if node < 0:
            return
        if self.left[node] < 0 and self.right[node] < 0:
            chunks.push(self.text[node])
            return
        self._flatten_rec(self.left[node], chunks)
        self._flatten_rec(self.right[node], chunks)

    fn to_str(&self, node: int) -> string:
        let chunks: vector[string] = []
        self._flatten_rec(node, chunks)
        let mut total: int = 0
        let mut i: int = 0
        while i < len(chunks):
            total = total + string_length(chunks[i])
            i = i + 1
        if total == 0:
            return ""
        buf := mem_alloc(total + 1)
        let mut off: int = 0
        i = 0
        while i < len(chunks):
            s := chunks[i]
            sl := string_length(s)
            if sl > 0:
                mem_copy(ptr_add(buf, off), str_cstr(s), sl)
                off = off + sl
            i = i + 1
        ptr_write_u8(ptr_add(buf, off), 0)
        res := "" + str_from_parts(buf, total)
        mem_free(buf)
        return res

fn rope_pool_new() -> RopePool:
    return RopePool()

// ----------------------------------------------------------------------------
// 7. DisjointSet (Union-Find with Path Compression & Rank)
// ----------------------------------------------------------------------------

model DisjointSet:
    parent: vector[int]
    sz: vector[int]
    components: int := 0

    fn find(&self, x: int) -> int:
        let mut cur: int = x
        while self.parent[cur] != cur:
            p := self.parent[cur]
            self.parent[cur] = self.parent[p]
            cur = self.parent[cur]
        return cur

    fn union(&self, a: int, b: int) -> int:
        let mut ra: int = self.find(a)
        let mut rb: int = self.find(b)
        if ra == rb:
            return 0
        if self.sz[ra] < self.sz[rb]:
            tmp := ra
            ra = rb
            rb = tmp
        self.parent[rb] = ra
        self.sz[ra] = self.sz[ra] + self.sz[rb]
        self.components = self.components - 1
        return 1

    fn connected(&self, a: int, b: int) -> int:
        if self.find(a) == self.find(b):
            return 1
        return 0

    fn size_of(&self, x: int) -> int:
        return self.sz[self.find(x)]

fn disjoint_set_new(n: int) -> DisjointSet:
    d := DisjointSet(components=n)
    let mut i: int = 0
    while i < n:
        d.parent.push(i)
        d.sz.push(1)
        i = i + 1
    return d

// ----------------------------------------------------------------------------
// 8. SkipList (O(log N) Ordered Int -> Int Map)
// ----------------------------------------------------------------------------

model SkipList:
    keys: vector[int]
    vals: vector[int]
    nexts: vector[vector[int]]
    level: int := 1
    rng: int := 88172645463325252
    count: int := 0

    fn _new_node(&self, k: int, v: int, lvl: int) -> int:
        id := len(self.keys)
        self.keys.push(k)
        self.vals.push(v)
        let fw: vector[int] = []
        let mut i: int = 0
        while i < 16:
            fw.push(-1)
            i = i + 1
        self.nexts.push(fw)
        return id

    fn _rand_level(&self) -> int:
        let mut lvl: int = 1
        while lvl < 16:
            self.rng = (self.rng * 6364136223846793005 + 1442695040888963407) & 4294967295
            if (self.rng & 1) == 0:
                break
            lvl = lvl + 1
        return lvl

    fn insert(&self, key: int, val: int):
        let upd: vector[int] = []
        let mut i: int = 0
        while i < 16:
            upd.push(0)
            i = i + 1
        let mut cur: int = 0
        i = self.level - 1
        while i >= 0:
            while 1 == 1:
                nxt := self.nexts[cur][i]
                if nxt != -1 and self.keys[nxt] < key:
                    cur = nxt
                else:
                    break
            upd[i] = cur
            i = i - 1
        cand := self.nexts[cur][0]
        if cand != -1 and self.keys[cand] == key:
            self.vals[cand] = val
            return
        nl := self._rand_level()
        if nl > self.level:
            let mut li: int = self.level
            while li < nl:
                upd[li] = 0
                li = li + 1
            self.level = nl
        nid := self._new_node(key, val, nl)
        i = 0
        while i < nl:
            u := upd[i]
            nfw := self.nexts[nid]
            ufw := self.nexts[u]
            nfw[i] = ufw[i]
            ufw[i] = nid
            self.nexts[nid] = nfw
            self.nexts[u] = ufw
            i = i + 1
        self.count = self.count + 1

    fn get_or(&self, key: int, fallback: int) -> int:
        let mut cur: int = 0
        let mut i: int = self.level - 1
        while i >= 0:
            while 1 == 1:
                nxt := self.nexts[cur][i]
                if nxt != -1 and self.keys[nxt] < key:
                    cur = nxt
                else:
                    break
            i = i - 1
        cand := self.nexts[cur][0]
        if cand != -1 and self.keys[cand] == key:
            return self.vals[cand]
        return fallback

    fn len(&self) -> int:
        return self.count

fn skiplist_new() -> SkipList:
    sl := SkipList(level=1, rng=88172645463325252, count=0)
    sl._new_node(-9223372036854775807, 0, 16)
    return sl

// ----------------------------------------------------------------------------
// 9. BitSet, BloomFilter & HyperLogLog
// ----------------------------------------------------------------------------

model BitSet:
    words: vector[int]
    nbits: int

    fn set(&self, idx: int):
        w := idx / 64
        b := idx % 64
        if w >= 0 and w < len(self.words):
            self.words[w] = self.words[w] | (1 << b)

    fn clear(&self, idx: int):
        w := idx / 64
        b := idx % 64
        if w >= 0 and w < len(self.words):
            self.words[w] = self.words[w] & ((1 << b) ^ -1)

    fn test(&self, idx: int) -> int:
        w := idx / 64
        b := idx % 64
        if w < 0 or w >= len(self.words):
            return 0
        if ((self.words[w] >> b) & 1) == 1:
            return 1
        return 0

    fn popcount(&self) -> int:
        let mut cnt: int = 0
        let mut i: int = 0
        while i < len(self.words):
            let v: int = self.words[i]
            let mut bit: int = 0
            while bit < 64:
                cnt = cnt + ((v >> bit) & 1)
                bit = bit + 1
            i = i + 1
        return cnt

fn bitset_new(nbits: int) -> BitSet:
    nw := (nbits + 63) / 64
    let w: vector[int] = []
    let mut i: int = 0
    while i < nw:
        w.push(0)
        i = i + 1
    return BitSet(words=w, nbits=nbits)

fn _col_hash_str(s: string, seed: int) -> int:
    let mut h: int = 2166136261 ^ seed
    n := string_length(s)
    let mut i: int = 0
    while i < n:
        h = (h ^ (byte_at(s, i) & 255)) * 16777619
        h = (h ^ (h >> 17)) & 9223372036854775807
        i = i + 1
    return h

model BloomFilter:
    bits: BitSet
    m_bits: int
    k_hashes: int

    fn add(&self, item: string):
        h1 := _col_hash_str(item, 0)
        h2 := _col_hash_str(item, 1337) | 1
        let mut i: int = 0
        while i < self.k_hashes:
            pos := ((h1 + i * h2) & 9223372036854775807) % self.m_bits
            self.bits.set(pos)
            i = i + 1

    fn might_contain(&self, item: string) -> int:
        h1 := _col_hash_str(item, 0)
        h2 := _col_hash_str(item, 1337) | 1
        let mut i: int = 0
        while i < self.k_hashes:
            pos := ((h1 + i * h2) & 9223372036854775807) % self.m_bits
            if self.bits.test(pos) == 0:
                return 0
            i = i + 1
        return 1

fn bloom_new(m_bits: int = 1024, k_hashes: int = 4) -> BloomFilter:
    return BloomFilter(bits=bitset_new(m_bits), m_bits=m_bits, k_hashes=k_hashes)

model HyperLogLog:
    regs: vector[int]
    p: int := 10
    m: int := 1024

    fn _add_hash(&self, h: int):
        // p bits index, remaining bits leading zeros (rho)
        idx := h & (self.m - 1)
        let mut w: int = h >> self.p
        let mut rho: int = 1
        let max_r: int = 62 - self.p
        while rho < max_r and (w & 1) == 0:
            rho = rho + 1
            w = w >> 1
        if rho > self.regs[idx]:
            self.regs[idx] = rho

    fn add_str(&self, item: string):
        h := _col_hash_str(item, 2654435761)
        self._add_hash(h)

    fn add_int(&self, v: int):
        let mut x: int = (v ^ 6364136223846793005) * 1442695040888963407
        x = (x ^ (x >> 30)) & 9223372036854775807
        self._add_hash(x)

    fn count(&self) -> int:
        let mut inv_sum: float = 0.0
        let mut zeros: int = 0
        let mut i: int = 0
        while i < self.m:
            r := self.regs[i]
            if r == 0:
                zeros = zeros + 1
            let mut pow2: float = 1.0
            let mut k: int = 0
            while k < r:
                pow2 = pow2 * 2.0
                k = k + 1
            inv_sum = inv_sum + (1.0 / pow2)
            i = i + 1
        mf := to_float(self.m)
        alpha := 0.7213 / (1.0 + 1.079 / mf)
        est := alpha * mf * mf / inv_sum
        if est <= 2.5 * mf and zeros > 0:
            // Small range correction approximation: m * ln(m / zeros) using Taylor/harmonic
            ratio := mf / to_float(zeros)
            // Compute ln(ratio) cleanly via range reduction to [1, 2)
            let mut rval: float = ratio
            let mut exp2: int = 0
            while rval >= 2.0:
                rval = rval * 0.5
                exp2 = exp2 + 1
            u := (rval - 1.0) / (rval + 1.0)
            u2 := u * u
            lnr := 2.0 * u * (1.0 + u2 / 3.0 + (u2 * u2) / 5.0) + to_float(exp2) * 0.6931471805599453
            return to_int(mf * lnr + 0.5)
        return to_int(est + 0.5)

fn hyperloglog_new(p: int = 10) -> HyperLogLog:
    let mut pp: int = p
    if pp < 4: pp = 4
    if pp > 14: pp = 14
    m := 1 << pp
    let r: vector[int] = []
    let mut i: int = 0
    while i < m:
        r.push(0)
        i = i + 1
    return HyperLogLog(regs=r, p=pp, m=m)

// ----------------------------------------------------------------------------
// 10. O(1) LRUCache (Hash Map + Intrusive Doubly-Linked Pool)
// ----------------------------------------------------------------------------

model LRUCache:
    idx_map: dict[string, int]
    keys: vector[string]
    vals: vector[int]
    prev: vector[int]
    nxt: vector[int]
    alive: vector[int]
    head: int := -1
    tail: int := -1
    cap: int := 16
    count: int := 0

    fn _detach(&self, slot: int):
        p := self.prev[slot]
        n := self.nxt[slot]
        if p >= 0: self.nxt[p] = n
        else: self.head = n
        if n >= 0: self.prev[n] = p
        else: self.tail = p
        self.prev[slot] = -1
        self.nxt[slot] = -1

    fn _push_front(&self, slot: int):
        self.prev[slot] = -1
        self.nxt[slot] = self.head
        if self.head >= 0:
            self.prev[self.head] = slot
        self.head = slot
        if self.tail < 0:
            self.tail = slot

    fn get_or(&self, key: string, fallback: int) -> int:
        if self.idx_map.has(key) == 0:
            return fallback
        slot := self.idx_map[key]
        if slot != self.head:
            self._detach(slot)
            self._push_front(slot)
        return self.vals[slot]

    fn set(&self, key: string, val: int):
        if self.idx_map.has(key) == 1:
            slot := self.idx_map[key]
            self.vals[slot] = val
            if slot != self.head:
                self._detach(slot)
                self._push_front(slot)
            return
        if self.count >= self.cap and self.tail >= 0:
            ev := self.tail
            old_k := self.keys[ev]
            self.idx_map.remove(old_k)
            self._detach(ev)
            self.keys[ev] = key
            self.vals[ev] = val
            self.idx_map[key] = ev
            self._push_front(ev)
            return
        slot := len(self.keys)
        self.keys.push(key)
        self.vals.push(val)
        self.prev.push(-1)
        self.nxt.push(-1)
        self.alive.push(1)
        self.idx_map[key] = slot
        self._push_front(slot)
        self.count = self.count + 1

    fn len(&self) -> int:
        return self.count

fn lru_cache_new(cap: int = 64) -> LRUCache:
    return LRUCache(head=-1, tail=-1, cap=cap, count=0)

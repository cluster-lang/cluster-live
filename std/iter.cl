// ============================================================================
//  Cluster Standard Library: Iterators & Functional Pipelines (std/iter.cl)
//  Pure Cluster zero-dependency higher-order pipelines over vector[T] & ranges.
// ============================================================================

fn range_vec(start: int, stop: int) -> vector[int]:
    out := vector[int]()
    i := start
    while i < stop:
        list_push(out, i)
        i = i + 1
    return out

fn iter_map_i64(xs: vector[int], cb: ptr) -> vector[int]:
    out := vector[int]()
    i := 0
    n := list_size(xs)
    while i < n:
        v := xs[(i)]
        list_push(out, cb(v))
        i = i + 1
    return out

fn iter_filter_i64(xs: vector[int], pred: ptr) -> vector[int]:
    out := vector[int]()
    i := 0
    n := list_size(xs)
    while i < n:
        v := xs[(i)]
        if pred(v) != 0:
            list_push(out, v)
        i = i + 1
    return out

fn iter_fold_i64(xs: vector[int], init: int, step_fn: ptr) -> int:
    acc := init
    i := 0
    n := list_size(xs)
    while i < n:
        v := xs[(i)]
        acc = step_fn(acc, v)
        i = i + 1
    return acc

fn iter_any_i64(xs: vector[int], pred: ptr) -> bool:
    i := 0
    n := list_size(xs)
    while i < n:
        if pred(xs[(i)]) != 0:
            return true
        i = i + 1
    return false

fn iter_all_i64(xs: vector[int], pred: ptr) -> bool:
    i := 0
    n := list_size(xs)
    while i < n:
        if pred(xs[(i)]) == 0:
            return false
        i = i + 1
    return true

fn iter_count_i64(xs: vector[int], pred: ptr) -> int:
    c := 0
    i := 0
    n := list_size(xs)
    while i < n:
        if pred(xs[(i)]) != 0:
            c = c + 1
        i = i + 1
    return c

fn iter_sum_i64(xs: vector[int]) -> int:
    s := 0
    i := 0
    n := list_size(xs)
    while i < n:
        s = s + xs[(i)]
        i = i + 1
    return s

fn iter_map[T](xs: vector[T], cb: ptr) -> vector[int]:
    out := vector[int]()
    i := 0
    n := list_size(xs)
    while i < n:
        v := xs[(i)]
        list_push(out, cb(v))
        i = i + 1
    return out

fn iter_filter[T](xs: vector[T], pred: ptr) -> vector[T]:
    out := vector[T]()
    i := 0
    n := list_size(xs)
    while i < n:
        v := xs[(i)]
        if pred(v) != 0:
            list_push(out, v)
        i = i + 1
    return out

model IntIter:
    data: vector[int]

    fn map(& self, cb: ptr) -> IntIter:
        return IntIter(data=iter_map_i64(self.data, cb))

    fn filter(& self, pred: ptr) -> IntIter:
        return IntIter(data=iter_filter_i64(self.data, pred))

    fn fold(& self, init: int, step_fn: ptr) -> int:
        return iter_fold_i64(self.data, init, step_fn)

    fn sum(& self) -> int:
        return iter_sum_i64(self.data)

    fn count(& self, pred: ptr) -> int:
        return iter_count_i64(self.data, pred)

    fn any(& self, pred: ptr) -> bool:
        return iter_any_i64(self.data, pred)

    fn all(& self, pred: ptr) -> bool:
        return iter_all_i64(self.data, pred)

    fn collect(& self) -> vector[int]:
        return self.data

fn iter_ints(xs: vector[int]) -> IntIter:
    return IntIter(data=xs)

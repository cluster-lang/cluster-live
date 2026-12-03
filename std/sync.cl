// ==============================================================================
// Cluster Standard Library: Synchronization & Async Primitives (std/sync.cl)
// ==============================================================================

fn mutex_create() -> int:
    return mutex_new()

fn mutex_acquire(m: int):
    mutex_lock(m)

fn mutex_release(m: int):
    mutex_unlock(m)

fn mutex_destroy(m: int):
    mutex_free(m)

model RwLock:
    handle: int

    fn new() -> RwLock:
        return RwLock(handle=rwlock_new())

    fn read_lock(&self):
        rwlock_read(self.handle)

    fn read_unlock(&self):
        rwlock_unlock_read(self.handle)

    fn write_lock(&self):
        rwlock_write(self.handle)

    fn write_unlock(&self):
        rwlock_unlock_write(self.handle)

    fn close(&self):
        rwlock_free(self.handle)

model Barrier:
    handle: int

    fn new(parties: int) -> Barrier:
        return Barrier(handle=barrier_new(parties))

    fn wait(&self) -> int:
        return barrier_wait(self.handle)

    fn close(&self):
        barrier_free(self.handle)

model Once:
    handle: int

    fn new() -> Once:
        return Once(handle=once_new())

    fn try_enter(&self) -> int:
        return once_enter(self.handle)

    fn close(&self):
        once_free(self.handle)

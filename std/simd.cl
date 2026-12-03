// ==============================================================================
// Cluster Standard Library: Portable Explicit SIMD (std/simd.cl)
// Lowers to LLVM <4 x float>, <8 x float>, <16 x i8>, <32 x i8> & AVX2/FMA
// ==============================================================================

model F32x4:
    p: ptr

    fn alloc() -> F32x4:
        unsafe:
            return F32x4(p=mem_alloc(16))

    fn set(&self, lane: int, val: float):
        unsafe:
            ptr_write_f32(ptr_add(self.p, lane * 4), val)

    fn get(&self, lane: int) -> float:
        unsafe:
            return ptr_read_f32(ptr_add(self.p, lane * 4))

    fn add_into(&self, &other: F32x4, &dst: F32x4):
        simd_f32x4_add(dst.p, self.p, other.p)

    fn mul_into(&self, &other: F32x4, &dst: F32x4):
        simd_f32x4_mul(dst.p, self.p, other.p)

    fn fma_into(&self, &b: F32x4, &c: F32x4, &dst: F32x4):
        simd_f32x4_fma(dst.p, self.p, b.p, c.p)

    fn hsum(&self) -> float:
        return simd_f32x4_sum(self.p)

    fn release(&self):
        unsafe:
            mem_free(self.p)

model F32x8:
    p: ptr

    fn alloc() -> F32x8:
        unsafe:
            return F32x8(p=mem_alloc(32))

    fn set(&self, lane: int, val: float):
        unsafe:
            ptr_write_f32(ptr_add(self.p, lane * 4), val)

    fn get(&self, lane: int) -> float:
        unsafe:
            return ptr_read_f32(ptr_add(self.p, lane * 4))

    fn add_into(&self, &other: F32x8, &dst: F32x8):
        simd_f32x8_add(dst.p, self.p, other.p)

    fn mul_into(&self, &other: F32x8, &dst: F32x8):
        simd_f32x8_mul(dst.p, self.p, other.p)

    fn fma_into(&self, &b: F32x8, &c: F32x8, &dst: F32x8):
        simd_f32x8_fma(dst.p, self.p, b.p, c.p)

    fn hsum(&self) -> float:
        return simd_f32x8_sum(self.p)

    fn release(&self):
        unsafe:
            mem_free(self.p)

model I8x16:
    p: ptr

    fn alloc() -> I8x16:
        unsafe:
            return I8x16(p=mem_alloc(16))

    fn set(&self, lane: int, val: int):
        unsafe:
            ptr_write_u8(ptr_add(self.p, lane), val)

    fn get(&self, lane: int) -> int:
        unsafe:
            return ptr_read_u8(ptr_add(self.p, lane))

    fn add_into(&self, &other: I8x16, &dst: I8x16):
        simd_i8x16_add(dst.p, self.p, other.p)

    fn release(&self):
        unsafe:
            mem_free(self.p)

model U8x32:
    p: ptr

    fn alloc() -> U8x32:
        unsafe:
            return U8x32(p=mem_alloc(32))

    fn set(&self, lane: int, val: int):
        unsafe:
            ptr_write_u8(ptr_add(self.p, lane), val)

    fn get(&self, lane: int) -> int:
        unsafe:
            return ptr_read_u8(ptr_add(self.p, lane))

    fn xor_into(&self, &other: U8x32, &dst: U8x32):
        simd_u8x32_xor(dst.p, self.p, other.p)

    fn eq_mask(&self, &other: U8x32) -> int:
        return simd_u8x32_eq_mask(self.p, other.p)

    fn release(&self):
        unsafe:
            mem_free(self.p)

fn simd_dot_f32_buf(a: ptr, b: ptr, n: int) -> float:
    return simd_dot_f32(a, b, n)

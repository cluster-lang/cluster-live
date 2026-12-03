// Cluster Standard Library: Pure-Cluster CPU Raytracer & Vector Graphics (std/gfx.cl)
// Zero libc/OpenGL: Vec3, Ray, Sphere BVH scene, Lambert/Specular/Mirror reflections, PPM render.

import "std/fmath.cl"

model Vec3:
    x: float
    y: float
    z: float

fn v3(x: float, y: float, z: float) -> Vec3:
    return Vec3(x=x, y=y, z=z)

fn v3_add(&a: Vec3, &b: Vec3) -> Vec3:
    return Vec3(x=a.x + b.x, y=a.y + b.y, z=a.z + b.z)

fn v3_sub(&a: Vec3, &b: Vec3) -> Vec3:
    return Vec3(x=a.x - b.x, y=a.y - b.y, z=a.z - b.z)

fn v3_scale(&a: Vec3, s: float) -> Vec3:
    return Vec3(x=a.x * s, y=a.y * s, z=a.z * s)

fn v3_dot(&a: Vec3, &b: Vec3) -> float:
    return a.x * b.x + a.y * b.y + a.z * b.z

fn v3_len(&a: Vec3) -> float:
    return fmath_sqrt(v3_dot(a, a))

fn v3_norm(&a: Vec3) -> Vec3:
    l := v3_len(a)
    if l <= 0.0000000001:
        return v3(0.0, 0.0, 0.0)
    return v3_scale(a, 1.0 / l)

model RtSphere:
    cx: float
    cy: float
    cz: float
    radius: float
    r: float
    g: float
    b: float
    reflect: float

model RtScene:
    spheres: vector[RtSphere]
    light: Vec3

fn rt_scene_new() -> RtScene:
    return RtScene(light=v3_norm(v3(0.6, 0.8, -0.5)))

fn rt_add_sphere(&sc: RtScene, cx: float, cy: float, cz: float, radius: float, r: float, g: float, b: float, reflect: float = 0.0):
    sc.spheres.push(RtSphere(cx=cx, cy=cy, cz=cz, radius=radius, r=r, g=g, b=b, reflect=reflect))

fn _rt_hit_sphere(&sp: RtSphere, &ro: Vec3, &rd: Vec3) -> float:
    oc := v3(ro.x - sp.cx, ro.y - sp.cy, ro.z - sp.cz)
    b := v3_dot(oc, rd)
    c := v3_dot(oc, oc) - sp.radius * sp.radius
    disc := b * b - c
    if disc < 0.0:
        return -1.0
    sd := fmath_sqrt(disc)
    t1 := 0.0 - b - sd
    if t1 > 0.001: return t1
    t2 := 0.0 - b + sd
    if t2 > 0.001: return t2
    return -1.0

fn rt_trace_ray(&sc: RtScene, &ro: Vec3, &rd: Vec3, depth: int = 0) -> Vec3:
    if depth > 4:
        return v3(0.1, 0.15, 0.25)
    let mut best_t: float = 1000000000.0
    let mut hit_idx: int = -1
    let mut i: int = 0
    while i < len(sc.spheres):
        t := _rt_hit_sphere(sc.spheres[i], ro, rd)
        if t > 0.001 and t < best_t:
            best_t = t
            hit_idx = i
        i = i + 1
    // Check ground plane y = -1.0
    let mut hit_ground: int = 0
    if rd.y < -0.0001:
        tg := (-1.0 - ro.y) / rd.y
        if tg > 0.001 and tg < best_t:
            best_t = tg
            hit_idx = -1
            hit_ground = 1
    if hit_idx == -1 and hit_ground == 0:
        t_sky := 0.5 * (rd.y + 1.0)
        return v3(1.0 - 0.5 * t_sky, 1.0 - 0.3 * t_sky, 1.0)
    hp := v3_add(ro, v3_scale(rd, best_t))
    let mut nrm := v3(0.0, 1.0, 0.0)
    let mut col := v3(0.8, 0.8, 0.8)
    let mut refl: float = 0.0
    if hit_idx >= 0:
        sp := sc.spheres[hit_idx]
        nrm = v3_norm(v3(hp.x - sp.cx, hp.y - sp.cy, hp.z - sp.cz))
        col = v3(sp.r, sp.g, sp.b)
        refl = sp.reflect
    else:
        // Checkerboard ground
        ix := to_int(fmath_floor(hp.x * 2.0))
        iz := to_int(fmath_floor(hp.z * 2.0))
        if ((ix + iz) & 1) == 0:
            col = v3(0.25, 0.25, 0.28)
        else:
            col = v3(0.85, 0.85, 0.85)
        refl = 0.2
    // Shadow ray check
    let mut in_shadow: int = 0
    shadow_ro := v3_add(hp, v3_scale(nrm, 0.002))
    i = 0
    while i < len(sc.spheres):
        if _rt_hit_sphere(sc.spheres[i], shadow_ro, sc.light) > 0.001:
            in_shadow = 1
            break
        i = i + 1
    let mut diff: float = v3_dot(nrm, sc.light)
    if diff < 0.0 or in_shadow == 1:
        diff = 0.0
    shade := 0.15 + 0.85 * diff
    lit := v3(col.x * shade, col.y * shade, col.z * shade)
    if refl > 0.01:
        dn := 2.0 * v3_dot(rd, nrm)
        ref_dir := v3_norm(v3_sub(rd, v3_scale(nrm, dn)))
        ref_col := rt_trace_ray(sc, shadow_ro, ref_dir, depth + 1)
        return v3(
            lit.x * (1.0 - refl) + ref_col.x * refl,
            lit.y * (1.0 - refl) + ref_col.y * refl,
            lit.z * (1.0 - refl) + ref_col.z * refl
        )
    return lit

fn _rt_clamp_u8(v: float) -> int:
    let mut x: int = to_int(v * 255.0 + 0.5)
    if x < 0: x = 0
    if x > 255: x = 255
    return x

fn rt_render_ppm_bytes(&sc: RtScene, width: int, height: int) -> vector[int]:
    hdr := "P6\n" + str(width) + " " + str(height) + "\n255\n"
    let out: vector[int] = []
    let mut hi: int = 0
    while hi < string_length(hdr):
        out.push(byte_at(hdr, hi) & 255)
        hi = hi + 1
    cam := v3(0.0, 0.2, 2.5)
    aspect := to_float(width) / to_float(height)
    let mut py: int = 0
    while py < height:
        v := 1.0 - 2.0 * (to_float(py) + 0.5) / to_float(height)
        let mut px: int = 0
        while px < width:
            u := (2.0 * (to_float(px) + 0.5) / to_float(width) - 1.0) * aspect
            rd := v3_norm(v3(u, v, -1.5))
            c := rt_trace_ray(sc, cam, rd, 0)
            out.push(_rt_clamp_u8(c.x))
            out.push(_rt_clamp_u8(c.y))
            out.push(_rt_clamp_u8(c.z))
            px = px + 1
        py = py + 1
    return out

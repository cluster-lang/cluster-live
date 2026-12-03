// ==============================================================================
// Cluster UI: Cross-Platform Rendering Backends (Win32/WGL, macOS Cocoa/Metal,
// Android NativeActivity/EGL, Browser WASM/WebGPU)
// Pure Cluster code generators + runtime descriptors (zero external SDKs at build time).
// ==============================================================================

import src/core/layout_engine.cl

fn ui_render_win32_wgl_descriptor(title: string, width: int, height: int, &root: Widget) -> string:
    boxes := ui_layout_compute(root, width, height, 0)
    let mut cmds: string = "// Cluster Win32/WGL Surface Spec\n"
    cmds = cmds + "WIN32_WNDCLASS: " + title + " (" + str(width) + "x" + str(height) + ") SWAP_BUFFER=WGL_DOUBLEBUFFER\n"
    let mut i: int = 0
    while i < len(boxes):
        bx := boxes[i]
        cmds = cmds + "RECT kind=" + str(bx.kind) + " pos=(" + str(bx.x) + "," + str(bx.y) + ") size=(" + str(bx.w) + "," + str(bx.h) + ") bg=" + bx.bg_color + " text=" + bx.text + "\n"
        i = i + 1
    return cmds

fn ui_render_macos_metal_pipeline(title: string, width: int, height: int, &root: Widget) -> string:
    boxes := ui_layout_compute(root, width, height, 0)
    let mut out: string = "// Cluster Cocoa NSWindow + Metal MTLRenderPipeline\n"
    out = out + "#include <metal_stdlib>\nusing namespace metal;\n"
    out = out + "struct UiVertex { float2 pos [[attribute(0)]]; float4 color [[attribute(1)]]; };\n"
    out = out + "vertex float4 ui_vs(UiVertex in [[stage_in]]) { return float4(in.pos, 0.0, 1.0); }\n"
    out = out + "fragment float4 ui_fs(float4 col [[stage_in]]) { return col; }\n"
    out = out + "// Window: " + title + " " + str(width) + "x" + str(height) + " Boxes=" + str(len(boxes)) + "\n"
    return out

fn ui_render_android_egl_manifest(app_name: string, width: int, height: int, &root: Widget) -> string:
    boxes := ui_layout_compute(root, width, height, 0)
    let mut out: string = "// Cluster Android NativeActivity + EGL 1.4 / GLES 3.0\n"
    out = out + "EGL_CONFIG: RED=8 GREEN=8 BLUE=8 ALPHA=8 SURFACE=EGL_WINDOW_BIT\n"
    out = out + "APP=" + app_name + " VIEW=" + str(width) + "x" + str(height) + " DRAW_CALLS=" + str(len(boxes)) + "\n"
    return out

fn ui_render_wasm_webgpu_html(title: string, width: int, height: int, &root: Widget) -> string:
    boxes := ui_layout_compute(root, width, height, 0)
    wgsl := "@vertex fn vs(@builtin(vertex_index) vi: u32) -> @builtin(position) vec4<f32> { return vec4<f32>(0.0, 0.0, 0.0, 1.0); } @fragment fn fs() -> @location(0) vec4<f32> { return vec4<f32>(0.14, 0.53, 0.21, 1.0); }"
    let mut html: string = "<!doctype html><html><head><meta charset='utf-8'><title>" + title + "</title></head>"
    html = html + "<body><canvas id='cluster-ui' width='" + str(width) + "' height='" + str(height) + "'></canvas>"
    html = html + "<script>const CLUSTER_WGSL=" + chr(34) + wgsl + chr(34) + ";const UI_BOX_COUNT=" + str(len(boxes)) + ";</script></body></html>"
    return html

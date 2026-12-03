// ============================================================================
// Cluster Standard Library: OpenTelemetry Observability (std/obs.cl)
// Structured JSON logs, Counters/Gauges/Histograms (Prometheus /metrics),
// and W3C TraceContext spans. Pure Cluster across all backends.
// ============================================================================

model ObsSpan:
    trace_id: string
    span_id: string
    parent_id: string
    name: string
    start_us: int
    end_us: int
    status: string

model ObsMetric:
    kind: int // 0=counter, 1=gauge, 2=histogram
    name: string
    val_f: float
    count_i: int
    sum_f: float
    b_bounds: vector[float]
    b_counts: vector[int]

model ObsRegistry:
    service: string
    metrics: vector[ObsMetric]
    spans: vector[ObsSpan]
    logs: vector[string]

fn obs_new(service: string) -> ObsRegistry:
    let ms: vector[ObsMetric] = []
    let ss: vector[ObsSpan] = []
    let ls: vector[string] = []
    return ObsRegistry(service=service, metrics=ms, spans=ss, logs=ls)

fn obs_log_json(&reg: ObsRegistry, level: string, msg: string, trace_id: string = "", span_id: string = "") -> string:
    q := chr(34)
    lb := chr(123)
    rb := chr(125)
    entry := lb + q + "service" + q + ":" + q + reg.service + q + "," + q + "level" + q + ":" + q + level + q + "," + q + "msg" + q + ":" + q + msg + q
    if trace_id != "":
        entry = entry + "," + q + "trace_id" + q + ":" + q + trace_id + q
    if span_id != "":
        entry = entry + "," + q + "span_id" + q + ":" + q + span_id + q
    entry = entry + rb
    reg.logs.push(entry)
    return entry

fn _obs_find_metric(&reg: ObsRegistry, name: string) -> int:
    let mut i: int = 0
    while i < len(reg.metrics):
        if reg.metrics[i].name == name:
            return i
        i = i + 1
    return -1

fn obs_counter_inc(&reg: ObsRegistry, name: string, delta: float = 1.0):
    idx := _obs_find_metric(reg, name)
    if idx < 0:
        let bb: vector[float] = []
        let bc: vector[int] = []
        reg.metrics.push(ObsMetric(kind=0, name=name, val_f=delta, count_i=0, sum_f=0.0, b_bounds=bb, b_counts=bc))
    else:
        reg.metrics[idx].val_f = reg.metrics[idx].val_f + delta

fn obs_gauge_set(&reg: ObsRegistry, name: string, v: float):
    idx := _obs_find_metric(reg, name)
    if idx < 0:
        let bb: vector[float] = []
        let bc: vector[int] = []
        reg.metrics.push(ObsMetric(kind=1, name=name, val_f=v, count_i=0, sum_f=0.0, b_bounds=bb, b_counts=bc))
    else:
        reg.metrics[idx].val_f = v

fn obs_histogram_observe(&reg: ObsRegistry, name: string, v: float):
    idx := _obs_find_metric(reg, name)
    if idx < 0:
        let bb: vector[float] = [5.0, 25.0, 100.0, 500.0, 1000.0]
        let bc: vector[int] = [0, 0, 0, 0, 0]
        reg.metrics.push(ObsMetric(kind=2, name=name, val_f=0.0, count_i=0, sum_f=0.0, b_bounds=bb, b_counts=bc))
        idx = len(reg.metrics) - 1
    reg.metrics[idx].count_i = reg.metrics[idx].count_i + 1
    reg.metrics[idx].sum_f = reg.metrics[idx].sum_f + v
    let mut b: int = 0
    while b < len(reg.metrics[idx].b_bounds):
        if v <= reg.metrics[idx].b_bounds[b]:
            reg.metrics[idx].b_counts[b] = reg.metrics[idx].b_counts[b] + 1
        b = b + 1

fn obs_render_prometheus(&reg: ObsRegistry) -> string:
    let mut out: string = ""
    let mut i: int = 0
    while i < len(reg.metrics):
        nm := reg.metrics[i].name
        kd := reg.metrics[i].kind
        if kd == 0:
            out = out + "# TYPE " + nm + " counter\n" + nm + " " + to_text(reg.metrics[i].val_f) + "\n"
        elif kd == 1:
            out = out + "# TYPE " + nm + " gauge\n" + nm + " " + to_text(reg.metrics[i].val_f) + "\n"
        else:
            out = out + "# TYPE " + nm + " histogram\n"
            let mut b: int = 0
            while b < len(reg.metrics[i].b_bounds):
                out = out + nm + "_bucket" + chr(123) + "le=" + chr(34) + to_text(reg.metrics[i].b_bounds[b]) + chr(34) + chr(125) + " " + str(reg.metrics[i].b_counts[b]) + "\n"
                b = b + 1
            out = out + nm + "_bucket" + chr(123) + "le=" + chr(34) + "+Inf" + chr(34) + chr(125) + " " + str(reg.metrics[i].count_i) + "\n"
            out = out + nm + "_sum " + to_text(reg.metrics[i].sum_f) + "\n"
            out = out + nm + "_count " + str(reg.metrics[i].count_i) + "\n"
        i = i + 1
    return out

fn obs_span_start(&reg: ObsRegistry, trace_id: string, span_id: string, parent_id: string, name: string, start_us: int) -> int:
    sid := len(reg.spans)
    reg.spans.push(ObsSpan(trace_id=trace_id, span_id=span_id, parent_id=parent_id, name=name, start_us=start_us, end_us=start_us, status="UNSET"))
    return sid

fn obs_span_end(&reg: ObsRegistry, idx: int, end_us: int, status: string = "OK"):
    if idx >= 0 and idx < len(reg.spans):
        reg.spans[idx].end_us = end_us
        reg.spans[idx].status = status

fn obs_format_traceparent(trace_id: string, span_id: string, sampled: int = 1) -> string:
    fl := "00"
    if sampled == 1: fl = "01"
    return "00-" + trace_id + "-" + span_id + "-" + fl

fn obs_parse_traceparent_tid(header: string) -> string:
    // Format: 00-<32hex>-<16hex>-<2hex>
    if string_length(header) < 55: return ""
    let mut out: string = ""
    let mut i: int = 3
    while i < 35:
        out = out + chr(byte_at(header, i))
        i = i + 1
    return out

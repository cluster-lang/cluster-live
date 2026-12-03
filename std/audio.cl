// Cluster Standard Library: Audio Synthesis & DSP Engine (std/audio.cl)
// Pure Cluster (zero libc): Sine/Saw/Square/Triangle oscillators, ADSR envelopes,
// 1-pole Lowpass filter, Gain mixing, and RIFF/WAVE 16-bit PCM binary serialization.

import "std/fmath.cl"

model AudioBuffer:
    sample_rate: int
    samples: vector[float]

fn audio_buf_new(sample_rate: int, duration_sec: float) -> AudioBuffer:
    n := to_int(to_float(sample_rate) * duration_sec)
    let s: vector[float] = []
    let mut i: int = 0
    while i < n:
        s.push(0.0)
        i = i + 1
    return AudioBuffer(sample_rate=sample_rate, samples=s)

fn audio_osc_sine(&buf: AudioBuffer, freq_hz: float, amp: float = 0.5):
    tau := 6.28318530717958647692
    sr := to_float(buf.sample_rate)
    let mut i: int = 0
    while i < len(buf.samples):
        t := to_float(i) / sr
        buf.samples[i] = buf.samples[i] + amp * fmath_sin(tau * freq_hz * t)
        i = i + 1

fn audio_osc_square(&buf: AudioBuffer, freq_hz: float, amp: float = 0.5):
    sr := to_float(buf.sample_rate)
    let mut i: int = 0
    while i < len(buf.samples):
        ph := fmath_fmod(to_float(i) * freq_hz / sr, 1.0)
        if ph < 0.5: buf.samples[i] = buf.samples[i] + amp
        else: buf.samples[i] = buf.samples[i] - amp
        i = i + 1

fn audio_osc_saw(&buf: AudioBuffer, freq_hz: float, amp: float = 0.5):
    sr := to_float(buf.sample_rate)
    let mut i: int = 0
    while i < len(buf.samples):
        ph := fmath_fmod(to_float(i) * freq_hz / sr, 1.0)
        buf.samples[i] = buf.samples[i] + amp * (2.0 * ph - 1.0)
        i = i + 1

fn audio_apply_adsr(&buf: AudioBuffer, a_s: float, d_s: float, sustain: float, r_s: float):
    n := len(buf.samples)
    sr := to_float(buf.sample_rate)
    a_n := to_int(a_s * sr)
    d_n := to_int(d_s * sr)
    r_n := to_int(r_s * sr)
    let mut i: int = 0
    while i < n:
        let mut env: float = sustain
        if i < a_n and a_n > 0:
            env = to_float(i) / to_float(a_n)
        elif i < a_n + d_n and d_n > 0:
            frac := to_float(i - a_n) / to_float(d_n)
            env = 1.0 - frac * (1.0 - sustain)
        elif i >= n - r_n and r_n > 0:
            frac := to_float(n - i) / to_float(r_n)
            env = sustain * frac
        buf.samples[i] = buf.samples[i] * env
        i = i + 1

fn audio_lowpass(&buf: AudioBuffer, cutoff_hz: float):
    tau := 6.28318530717958647692
    dt := 1.0 / to_float(buf.sample_rate)
    rc := 1.0 / (tau * cutoff_hz)
    alpha := dt / (rc + dt)
    let mut prev: float = 0.0
    let mut i: int = 0
    while i < len(buf.samples):
        prev = prev + alpha * (buf.samples[i] - prev)
        buf.samples[i] = prev
        i = i + 1

fn _wav_push_u32(&out: vector[int], v: int):
    out.push(v & 255)
    out.push((v >> 8) & 255)
    out.push((v >> 16) & 255)
    out.push((v >> 24) & 255)

fn _wav_push_u16(&out: vector[int], v: int):
    out.push(v & 255)
    out.push((v >> 8) & 255)

fn _wav_push_str(&out: vector[int], s: string):
    let mut i: int = 0
    while i < string_length(s):
        out.push(byte_at(s, i) & 255)
        i = i + 1

fn audio_to_wav_bytes(&buf: AudioBuffer) -> vector[int]:
    n := len(buf.samples)
    data_sz := n * 2
    let out: vector[int] = []
    _wav_push_str(out, "RIFF")
    _wav_push_u32(out, 36 + data_sz)
    _wav_push_str(out, "WAVE")
    _wav_push_str(out, "fmt ")
    _wav_push_u32(out, 16)
    _wav_push_u16(out, 1) // PCM
    _wav_push_u16(out, 1) // mono
    _wav_push_u32(out, buf.sample_rate)
    _wav_push_u32(out, buf.sample_rate * 2)
    _wav_push_u16(out, 2)
    _wav_push_u16(out, 16)
    _wav_push_str(out, "data")
    _wav_push_u32(out, data_sz)
    let mut i: int = 0
    while i < n:
        let mut s: float = buf.samples[i]
        if s > 1.0: s = 1.0
        if s < -1.0: s = -1.0
        pcm := to_int(s * 32767.0)
        _wav_push_u16(out, pcm & 65535)
        i = i + 1
    return out

// The synthesiser behind make-sounds.js and make-music.js: tones, noise, struck things, detuned saws, filters, a room.
const fs = require("fs");
const SR = 32000, TAU = Math.PI * 2;

// ---------------------------------------------------------------- basics
let seed = 1;
const rnd = () => { seed = (seed * 1664525 + 1013904223) >>> 0; return seed / 4294967296; };
const rr = (a, b) => a + (b - a) * rnd();
const clamp = (x, a, b) => Math.min(b, Math.max(a, x));
const smooth = x => { x = clamp(x, 0, 1); return x * x * (3 - 2 * x); };
/** Value of a curve [[time, value], ...] at t. */
function at(c, t, ease = x => x) {
  if (typeof c === "number") return c;
  if (t <= c[0][0]) return c[0][1];
  for (let i = 1; i < c.length; i++) if (t < c[i][0]) return c[i - 1][1] + (c[i][1] - c[i - 1][1]) * ease((t - c[i - 1][0]) / (c[i][0] - c[i - 1][0]));
  return c[c.length - 1][1];
}
/** State variable filter: low, band and high pass with a moving cutoff. */
function filter() {
  let a = 0, b = 0;
  return (x, f, q, kind) => {
    const g = Math.tan(Math.PI * clamp(f, 20, SR * 0.46) / SR), k = 1 / q, h = 1 / (1 + g * (g + k));
    const v1 = h * (a + g * (x - b)), v2 = b + g * v1;
    a = 2 * v1 - a; b = 2 * v2 - b;
    return kind === "low" ? v2 : kind === "band" ? v1 * k : x - k * v1 - v2;
  };
}
class Sound {
  constructor() { this.d = []; }
  put(i, x) { while (this.d.length <= i) this.d.push(0); this.d[i] += x; }
  /** Filtered noise. f may be [start, end]. */
  noise({ t = 0, len, f, q = 0.8, kind = "band", vol = 1, attack = 0.001, curve = 3, rough = 0, rate = 0 }) {
    const n = Math.round(len * SR), o = Math.round(t * SR), fl = filter(), [f0, f1] = Array.isArray(f) ? f : [f, f];
    let hold = 0;
    for (let i = 0; i < n; i++) {
      const k = i / n, s = i / SR;
      if (rough && i % Math.round(SR / rough) === 0) hold = rnd();
      const am = rough ? hold * 1.6 : 1;
      const w = rate ? 0.6 + 0.4 * Math.sin(TAU * rate * s) : 1;
      this.put(o + i, fl(rnd() * 2 - 1, f0 * Math.pow(f1 / f0, k), q, kind) * vol * am * w * Math.min(1, s / attack) * Math.pow(1 - k, curve) * 1.6);
    }
    return this;
  }
  /** A tone whose pitch falls (or rises) quickly at first. drive > 0 makes it fatter. */
  tone({ t = 0, len, f, bend = 5, vol = 1, attack = 0.002, curve = 2, drive = 0, wave = "sine", fm = 0, ratio = 1.41, vib = 0, rate = 0 }) {
    const n = Math.round(len * SR), o = Math.round(t * SR), [f0, f1] = Array.isArray(f) ? f : [f, f];
    let p = 0, m = 0;
    for (let i = 0; i < n; i++) {
      const k = i / n, s = i / SR;
      const hz = (f1 + (f0 - f1) * Math.exp(-bend * k)) * (1 + vib * Math.sin(TAU * rate * s));
      p += hz / SR; m += hz * ratio / SR;
      const a = TAU * p + fm * (1 - k) * Math.sin(TAU * m);
      let x = wave === "sine" ? Math.sin(a) : wave === "tri" ? Math.asin(Math.sin(a)) * 0.6366 : Math.tanh(3 * Math.sin(a));
      if (drive) x = Math.tanh(x * (1 + drive)) / Math.tanh(1 + drive);
      this.put(o + i, x * vol * Math.min(1, s / attack) * Math.pow(1 - k, curve));
    }
    return this;
  }
  /** A struck object: [frequency, loudness, ring time] for each of its modes. */
  struck({ t = 0, modes, vol = 1, spread = 0 }) {
    for (const [f, a, d] of modes) {
      const n = Math.round(d * 5 * SR), o = Math.round(t * SR), ff = f * (1 + rr(-spread, spread)), ph = rr(0, 1);
      for (let i = 0; i < n; i++) this.put(o + i, Math.sin(TAU * (ff * i / SR + ph)) * a * vol * Math.exp(-i / SR / d) * Math.min(1, i / 40));
    }
    return this;
  }
  /** Something soft and heavy that is struck: a short press of noise makes damped resonances swing, [frequency, loudness, ring time]. */
  body({ t = 0, press = 0.012, modes, vol = 1 }) {
    const o = Math.round(t * SR), len = Math.max(...modes.map(m => m[2])) * 6, n = Math.round(len * SR), ex = [];
    let lp = 0;
    for (let i = 0; i < n; i++) { const s = i / SR; lp += ((s < press ? Math.sin(Math.PI * s / press) * (1 + rr(-0.7, 0.7)) : 0) - lp) * 0.25; ex.push(lp); }
    for (const [f, a, d] of modes) {
      const r = Math.exp(-1 / (d * SR)), c1 = 2 * r * Math.cos(TAU * f / SR), c2 = -r * r, g = Math.sin(TAU * f / SR) * a * vol / (press * SR * 0.4);
      let y1 = 0, y2 = 0;
      for (let i = 0; i < n; i++) { const y = ex[i] * g + c1 * y1 + c2 * y2; y2 = y1; y1 = y; this.put(o + i, y); }
    }
    return this;
  }
  /** Skin and cloth: two or three quick contacts that do not land at quite the same moment. */
  slap({ t = 0, f, vol = 1, len = 0.03, n = 3, gap = 0.006 }) {
    for (let i = 0; i < n; i++) this.noise({ t: t + (i ? rr(0.4, 1.4) * gap * i : 0), len: len * rr(0.7, 1.3), f: [f * rr(0.85, 1.2), f * 0.5], q: 0.7, vol: vol * (i ? rr(0.3, 0.65) : 1), attack: 0.0012, curve: 3.2 });
    return this;
  }
  /** Little cracks and drops scattered over a while. */
  bits({ t = 0, len, count, f, vol = 1, size = 0.02, q = 3 }) {
    for (let i = 0; i < count; i++) this.noise({ t: t + len * Math.pow(rnd(), 1.4), len: size * rr(0.5, 1.6), f: rr(f[0], f[1]), q, vol: vol * rr(0.3, 1), curve: 2 });
    return this;
  }
  add(s, t = 0, vol = 1) { const o = Math.round(t * SR); s.d.forEach((x, i) => this.put(o + i, x * vol)); return this; }
  /** A small room around the sound. */
  room(wet = 0.12, size = 1) {
    const n = this.d.length + Math.round(0.22 * size * SR), dry = this.d.concat(new Array(n - this.d.length).fill(0)), sum = new Float64Array(n);
    for (const [ms, g] of [[23.1, 0.62], [29.3, 0.58], [34.7, 0.55], [41.9, 0.5]]) {
      const l = Math.round(ms * size * SR / 1000), b = new Float64Array(l);
      let lp = 0;
      for (let i = 0; i < n; i++) { const y = b[i % l]; lp += (y - lp) * 0.45; b[i % l] = dry[i] + lp * g; sum[i] += y * 0.25; }
    }
    for (const ms of [5.3, 1.9]) {
      const l = Math.round(ms * SR / 1000), b = new Float64Array(l);
      for (let i = 0; i < n; i++) { const y = b[i % l], x = sum[i] + y * 0.6; b[i % l] = x; sum[i] = y - 0.6 * x; }
    }
    this.d = dry.map((x, i) => x + sum[i] * wet * 2.2);
    return this;
  }
  /** A modern synthesiser voice: several slightly detuned saws through a low-pass that opens or closes. cut = Hz or [[time, Hz], ...] */
  saw({ t = 0, len, f, vol = 1, voices = 5, wide = 0.012, cut = 4000, q = 0.8, attack = 0.004, hold = 0, curve = 2, glide = 0, square = false }) {
    const n = Math.round(len * SR), o = Math.round(t * SR), fl = filter(), ph = [], dt = [], [f0, f1] = Array.isArray(f) ? f : [f, f];
    for (let v = 0; v < voices; v++) { ph.push(rnd()); dt.push(voices > 1 ? 1 + wide * (v / (voices - 1) * 2 - 1) : 1); }
    const blep = (p, d) => p < d ? (p /= d, p + p - p * p - 1) : p > 1 - d ? (p = (p - 1) / d, p * p + p + p + 1) : 0;
    for (let i = 0; i < n; i++) {
      const s = i / SR, k = s < hold ? 0 : (s - hold) / (len - hold), hz = f0 * Math.pow(f1 / f0, glide ? Math.min(1, s / glide) : i / n);
      let x = 0;
      for (let v = 0; v < voices; v++) {
        const d = hz * dt[v] / SR; ph[v] = (ph[v] + d) % 1; const p = ph[v];
        x += square ? (p < 0.5 ? 1 : -1) + blep(p, d) - blep((p + 0.5) % 1, d) : 2 * p - 1 - blep(p, d);
      }
      this.put(o + i, fl(x / Math.sqrt(voices), at(cut, s), q, "low") * vol * 0.5 * Math.min(1, s / attack) * Math.pow(1 - k, curve));
    }
    return this;
  }
  /** Louder (gain > 1) or softer above f Hz. */
  shelf(f, gain) { const h = filter(); this.d = this.d.map(x => x + (gain - 1) * h(x, f, 0.6, "high")); return this; }
  /** Starts just before its loudest moment, so that a blow is heard when it lands. */
  onset(ms) {
    let p = 0; this.d.forEach((x, i) => { if (Math.abs(x) > Math.abs(this.d[p])) p = i; });
    const a = Math.max(0, p - Math.round(ms * SR / 1000)), n = Math.round(0.003 * SR);
    this.d = this.d.slice(a).map((x, i) => i < n ? x * i / n : x); return this;
  }
  /** Dies away: untouched for t seconds, then down to a third every d seconds. */
  fade(t, d) { this.d = this.d.slice(0, Math.round((t + d * 6) * SR)).map((x, i) => i / SR < t ? x : x * Math.exp(-(i / SR - t) / d)); return this; }
  /** Every sound brought to the same strength before it is layered. */
  level(v = 1) { let e = 0; for (const x of this.d) e = Math.max(e, Math.abs(x)); this.d = this.d.map(x => x * v / (e || 1)); return this; }
  low(f) { const h = filter(); this.d = this.d.map(x => h(x, f, 0.7, "low")); return this; }
}

/** A recording (16 bit mono wav), played at another speed if wanted, from its first loud moment on. */
function load(file, speed = 1) {
  const b = fs.readFileSync(file), from = b.readUInt32LE(24), at0 = b.indexOf("data") + 8, n = (b.length - at0) >> 1;
  if (b.readUInt16LE(22) !== 1 || b.readUInt16LE(34) !== 16) throw new Error(file + " is not 16 bit mono");
  const x = i => i >= 0 && i < n ? b.readInt16LE(at0 + i * 2) / 32768 : 0, step = from * speed / SR, s = new Sound(), W = 12, fc = Math.min(1, 1 / step);
  let a = 0; while (a < n - 1 && Math.abs(x(a)) < 0.02) a++; a = Math.max(0, a - 60);
  for (let i = 0; i < (n - a) / step; i++) {
    const p = a + i * step, c = Math.floor(p); let y = 0;
    for (let j = c - W + 1; j <= c + W; j++) { const d = p - j, z = Math.PI * d; y += x(j) * (d ? Math.sin(z * fc) / z : fc) * (0.5 + 0.5 * Math.cos(z / W)); }
    s.d.push(y);
  }
  return s;
}

/** Same loudness for every sound, no rumble, no clicks at the ends, silence trimmed. */
function master(d, loud) {
  const hp = filter(); let x = d.map(v => hp(v, 45, 0.7, "high"));
  const w = Math.round(0.05 * SR); let best = 0, e = 0;
  for (let i = 0; i < x.length; i++) { e += x[i] * x[i]; if (i >= w) e -= x[i - w] * x[i - w]; best = Math.max(best, e / w); }
  const g = loud / Math.sqrt(best + 1e-12);
  x = x.map(v => { v *= g; return Math.abs(v) < 0.6 ? v : Math.sign(v) * (0.6 + 0.36 * Math.tanh((Math.abs(v) - 0.6) / 0.36)); });
  let end = x.length; while (end > 100 && Math.abs(x[end - 1]) < 0.004) end--;
  x = x.slice(0, end); const f = Math.min(x.length, Math.round(0.02 * SR));
  for (let i = 0; i < f; i++) x[x.length - 1 - i] *= i / f;
  return x;
}
/** One channel, or several as a list of channels. */
function wav(d) {
  const ch = Array.isArray(d[0]) || ArrayBuffer.isView(d[0]) ? d : [d], c = ch.length, n = ch[0].length, size = n * c * 2, b = Buffer.alloc(44 + size);
  b.write("RIFF", 0); b.writeUInt32LE(36 + size, 4); b.write("WAVEfmt ", 8); b.writeUInt32LE(16, 16); b.writeUInt16LE(1, 20); b.writeUInt16LE(c, 22);
  b.writeUInt32LE(SR, 24); b.writeUInt32LE(SR * 2 * c, 28); b.writeUInt16LE(2 * c, 32); b.writeUInt16LE(16, 34); b.write("data", 36); b.writeUInt32LE(size, 40);
  for (let i = 0; i < n; i++) for (let k = 0; k < c; k++) b.writeInt16LE(Math.round(clamp(ch[k][i], -1, 1) * 32767), 44 + (i * c + k) * 2);
  return b;
}

module.exports = { SR, TAU, rnd, rr, clamp, smooth, at, filter, Sound, load, master, wav, reseed: n => { seed = n; } };

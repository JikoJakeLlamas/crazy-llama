// Writes the two tunes from formulas: build/music/music_menu.wav and music_battle.wav, stereo loops without a seam.
// Usage: node tools/make-music.js, then import_audio.gd as with the sounds.
const fs = require("fs"), path = require("path");
const { SR, rnd, rr, filter, Sound, wav, reseed } = require("./synth.js");
const OUT = path.join(__dirname, "..", "build", "music");
const hz = n => 440 * Math.pow(2, (n - 69) / 12);      // MIDI number to pitch

class Track {
  constructor(bpm, bars) {
    this.step = 60 / bpm / 4; this.steps = bars * 16; this.n = Math.round(this.step * this.steps * SR);
    this.dry = this.pair(); this.music = this.pair(); this.send = this.pair(); this.kicks = []; this.made = {};
  }
  pair() { return [new Float32Array(this.n), new Float32Array(this.n)]; }
  /** Sounds are rendered once and then stamped. Whatever rings past the end continues at the start. */
  stamp(bus, key, make, step, vol, pan = 0, wet = 0) {
    const s = this.made[key] || (this.made[key] = [make().d, make().d]), o = Math.round(step * this.step * SR);
    for (let c = 0; c < 2; c++) {
      const g = vol * Math.cos((c ? 1 - pan : 1 + pan) * Math.PI / 4) * 1.41, b = bus[c], w = this.send[c], d = s[c];
      for (let i = 0; i < d.length; i++) { const j = (o + i) % this.n; b[j] += d[i] * g; if (wet) w[j] += d[i] * g * wet; }
    }
  }
  kick(st, vol = 1) { this.kicks.push(st); this.stamp(this.dry, "kick", () => new Sound().tone({ len: 0.32, f: [165, 46], bend: 11, vol: 1, drive: 1.4, curve: 1.5 }).noise({ len: 0.006, f: 3200, vol: 0.5, curve: 1 }), st, vol); }
  clap(st, vol = 0.5) { this.stamp(this.dry, "clap", () => { const s = new Sound(); [0, 0.011, 0.023].forEach((t, i) => s.noise({ t, len: i === 2 ? 0.2 : 0.02, f: 1700, q: 0.9, vol: i === 2 ? 1 : 0.6, curve: 3 })); return s.noise({ len: 0.12, f: 5200, q: 0.6, vol: 0.35, curve: 3 }).tone({ len: 0.09, f: [230, 170], vol: 0.4 }); }, st, vol, 0, 0.3); }
  hat(st, vol, open = false, pan = 0.2) { this.stamp(this.dry, "hat" + open, () => new Sound().noise({ len: open ? 0.2 : 0.045, f: 9000, q: 0.7, kind: "high", vol: 0.6, curve: 2.6 }), st, vol, pan); }
  bass(st, note, len, vol, dark = 1) { this.stamp(this.music, `b${note},${len},${dark}`, () => new Sound().tone({ len: len * this.step, f: hz(note), vol: 0.8, curve: 0.5, attack: 0.004 }).saw({ len: len * this.step, f: hz(note), vol: 0.75, voices: 2, wide: 0.006, cut: [[0, 1700 * dark], [0.14, 480 * dark]], q: 1.5, curve: 0.7 }), st, vol); }
  chord(st, notes, len, vol, cut, curve = 1) { for (const n of notes) this.stamp(this.music, `c${n},${len},${cut},${curve}`, () => new Sound().saw({ len: len * this.step, f: hz(n), vol: 1, voices: 5, wide: 0.012, cut, attack: 0.008, curve }), st, vol / Math.sqrt(notes.length), 0, 0.35); }
  pluck(st, note, vol, pan = 0) {
    const make = () => new Sound().saw({ len: 0.42, f: hz(note), vol: 0.8, voices: 3, wide: 0.008, cut: [[0, 6200], [0.08, 2200], [0.4, 700]], q: 1.4, curve: 2.6 }).struck({ modes: [[hz(note) * 2, 0.22, 0.07], [hz(note) * 3.98, 0.08, 0.03]] });
    this.stamp(this.music, "p" + note, make, st, vol, pan, 0.35);
    this.stamp(this.music, "p" + note, make, st + 3, vol * 0.33, -0.6, 0.35); this.stamp(this.music, "p" + note, make, st + 6, vol * 0.15, 0.6, 0.35);     // echoes
  }
  riser(st, len, vol) { this.stamp(this.music, "r" + len, () => new Sound().noise({ len: len * this.step, f: [500, 8000], q: 1.2, vol: 1, attack: len * this.step * 0.95, curve: 0.1 }), st, vol, 0, 0.2); }
  crash(st, vol) { this.stamp(this.dry, "crash", () => new Sound().noise({ len: 1.6, f: [9000, 5000], q: 0.5, kind: "high", vol: 0.6, curve: 3 }), st, vol, 0, 0.3); }
  /** The hall runs over the loop twice, so that its tail is already there at the start. */
  hall(c) {
    const n = this.n, x = this.send[c], sum = new Float32Array(n);
    for (const ms of c ? [31.3, 37.9, 43.7, 53.3] : [29.7, 36.1, 41.1, 51.7]) {
      const l = Math.round(ms * SR / 1000), b = new Float32Array(l); let lp = 0, k = 0;
      for (let i = 0; i < n * 2; i++) { const y = b[k]; lp += (y - lp) * 0.42; b[k] = x[i % n] + lp * 0.8; if (++k === l) k = 0; if (i >= n) sum[i - n] += y * 0.25; }
    }
    for (const ms of [6.1, 2.3]) {
      const l = Math.round(ms * SR / 1000), b = new Float32Array(l); let k = 0;
      for (let i = 0; i < n * 2; i++) { const y = b[k], v = sum[i % n] + y * 0.55; b[k] = v; if (i >= n) sum[i - n] = y - 0.55 * v; if (++k === l) k = 0; }
    }
    return sum;
  }
  /** Everything but the drums ducks under the kick, then a gentle limiter. */
  master(duck, loud) {
    const g = new Float32Array(this.n).fill(1), len = Math.round(0.24 * SR), out = [];
    for (const st of this.kicks) { const o = Math.round(st * this.step * SR); for (let i = 0; i < len; i++) { const j = (o + i) % this.n; g[j] = Math.min(g[j], 1 - duck * Math.pow(1 - i / len, 1.6)); } }
    let e = 0;
    for (let c = 0; c < 2; c++) {
      const h = this.hall(c), hp = filter(), d = new Float32Array(this.n);
      const mixed = i => this.dry[c][i] + (this.music[c][i] + h[i] * 0.9) * g[i];
      for (let i = this.n - 4000; i < this.n; i++) hp(mixed(i), 32, 0.7, "high");
      for (let i = 0; i < this.n; i++) { d[i] = hp(mixed(i), 32, 0.7, "high"); e += d[i] * d[i]; }
      out.push(d);
    }
    const k = loud / Math.sqrt(e / this.n / 2);
    for (const d of out) for (let i = 0; i < this.n; i++) { const v = d[i] * k, a = Math.abs(v); d[i] = a < 0.5 ? v : Math.sign(v) * (0.5 + 0.45 * Math.tanh((a - 0.5) / 0.45)); }
    return out;
  }
}

/** Menu: relaxed, sunny and wide, 104 beats per minute, sixteen bars. */
function menu() {
  reseed(11);
  const t = new Track(104, 16), pad = [[0, 1500], [0.6, 2400], [2.3, 1100]];
  const chords = [[59, 62, 66, 69], [55, 59, 62, 66], [57, 62, 66, 69], [57, 61, 64, 69]], roots = [35, 31, 38, 33];
  const tune = [[0, 78], [3, 76], [6, 74], [10, 71], [12, 74], [16, 74], [19, 71], [22, 69], [26, 71], [32, 69], [35, 74], [38, 78], [42, 76], [44, 74], [48, 73], [51, 76], [54, 81], [58, 78]];
  const reply = [[0, 83], [4, 81], [6, 78], [11, 76], [16, 78], [19, 74], [22, 71], [32, 74], [35, 76], [38, 78], [41, 81], [44, 78], [48, 76], [52, 73], [56, 69], [59, 73]];
  for (let bar = 0; bar < 16; bar++) {
    const o = bar * 16, c = chords[bar % 4], r = roots[bar % 4], full = bar >= 4;
    t.chord(o, c, 16, 0.42, pad, 0.5);
    for (const s of [3, 6, 11, 14]) t.chord(o + s, c.map(n => n + 12), 2, bar >= 8 ? 0.34 : 0.2, [[0, 4200], [0.12, 1300]], 1.8);
    for (const [s, n, l] of [[0, 0, 3], [3, 0, 2], [6, 12, 2], [8, 0, 2], [11, 7, 2], [14, 12, 2]]) t.bass(o + s, r + n + (r < 34 ? 12 : 0), l, 0.62);
    for (const s of full ? [0, 7, 10] : [0, 10]) t.kick(o + s, 0.8);
    for (const s of [4, 12]) t.clap(o + s, 0.42);
    for (let s = 0; s < 16; s++) if (full || s % 2 === 0) t.hat(o + s + (s % 2 ? 0.14 : 0), [0.3, 0.12, 0.22, 0.14][s % 4], false, s % 2 ? 0.45 : -0.2);
    if (full) t.hat(o + 14, 0.2, true);
    if (bar % 4 === 3) for (const s of [13, 14.5, 15]) t.clap(o + s, 0.2);
  }
  for (let k = 0; k < 4; k++) for (const [s, n] of k % 2 ? reply : tune) t.pluck(k * 64 + s, n, k ? 0.42 : 0.3, s % 8 < 4 ? 0.25 : -0.25);
  t.crash(64, 0.3); t.crash(128, 0.3); t.riser(48, 16, 0.12); t.riser(240, 16, 0.14);
  return t.master(0.55, 0.13);
}

/** Battle: fast and tight, 140 beats per minute, four on the floor, sixteen bars. */
function battle() {
  reseed(23);
  const t = new Track(140, 16), roots = [38, 38, 34, 36], chords = [[62, 65, 69, 72], [62, 65, 69, 74], [58, 62, 65, 70], [60, 64, 67, 72]];
  const hook = [[0, 74], [3, 77], [6, 81], [8, 79], [11, 77], [14, 74], [16, 74], [19, 77], [22, 82], [24, 81], [27, 77], [30, 79], [32, 77], [35, 74], [38, 70], [40, 74], [43, 77], [46, 82], [48, 79], [51, 76], [54, 72], [56, 76], [59, 79], [62, 84]];
  for (let bar = 0; bar < 16; bar++) {
    const o = bar * 16, r = roots[bar % 4], c = chords[bar % 4], drop = bar >= 8, last = bar % 8 === 7;
    for (const s of last ? [0, 4, 8] : [0, 4, 8, 12]) t.kick(o + s, 0.95);
    for (const s of [4, 12]) t.clap(o + s, 0.5);
    if (last) for (let s = 8; s < 16; s += s < 12 ? 2 : 1) t.clap(o + s, 0.16 + (s - 8) * 0.035);
    for (let s = 0; s < 16; s++) { t.hat(o + s, s % 4 === 2 ? 0.1 : [0.2, 0.12, 0, 0.16][s % 4], false, s % 2 ? 0.4 : -0.3); if (s % 4 === 2) t.hat(o + s, 0.24, true, 0.1); }
    for (const [s, n] of [[1, 0], [2, 0], [3, 12], [5, 0], [6, 0], [7, 12], [9, 0], [10, 7], [11, 12], [13, 0], [14, 10], [15, 12]]) t.bass(o + s, r + n, 1.1, 0.62, drop ? 2 : 1.3);
    for (const s of drop ? [0, 3, 6, 10, 13] : [0, 6]) t.chord(o + s, c, s === 0 ? 3 : 2, drop ? 0.62 : 0.42, [[0, 6500], [0.12, 2000]], 1.4);
    t.chord(o, c.map(n => n - 12), 16, 0.22, [[0, 700], [1.7, 1300]], 0.4);
    if (!drop) for (let s = 0; s < 16; s += 2) t.pluck(o + s, c[(s / 2 * 3) % 4] + (s % 4 ? 12 : 0), 0.22, s % 4 ? 0.5 : -0.5);
  }
  for (const k of [2, 3]) for (const [s, n] of hook) t.pluck(k * 64 + s, n, 0.5, 0);
  t.crash(0, 0.35); t.crash(128, 0.4); t.riser(96, 32, 0.2); t.riser(224, 32, 0.16);
  return t.master(0.6, 0.14);
}

fs.mkdirSync(OUT, { recursive: true });
for (const [name, make] of [["music_menu", menu], ["music_battle", battle]]) {
  const d = make(), f = path.join(OUT, name + ".wav");
  fs.writeFileSync(f, wav(d));
  console.log(`${name}: ${(d[0].length / SR).toFixed(1)} s, peak ${d[0].reduce((a, x) => Math.max(a, Math.abs(x)), 0).toFixed(2)}`);
}

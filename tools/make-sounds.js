// Makes every sound effect. The blows are real recordings (Kenney, Impact Sounds, CC0, in tools/recordings); all the rest, the boy's voice included, comes from formulas.
// 1) node tools/make-sounds.js          writes build/sounds/*.wav and build/sounds/index.html, a page to listen to them
// 2) godot --headless --path game -s res://tools/import_audio.gd      puts them in the game
// Several files with the same name and a number (punch_1, punch_2, ...) are variants; the game picks one at random.
const fs = require("fs"), path = require("path");
const { SR, TAU, rnd, rr, clamp, smooth, at, filter, Sound, load, master, wav, reseed } = require("./synth.js");
const OUT = path.join(__dirname, "..", "build", "sounds");


// ---------------------------------------------------------------- the boy
// Resonances of a child's mouth in Hz for each vowel (measured averages, Peterson and Barney 1952).
const MOUTH = { a: [1030, 1500, 3170], A: [1010, 2250, 3320], u: [430, 1170, 3260], o: [620, 1060, 3180], e: [690, 2500, 3570], i: [370, 3100, 3730], uh: [850, 1590, 3360], r: [560, 1650, 2250], n: [290, 1450, 2700], w: [380, 850, 2700] };
/** Speaks: v = vowels over time, f0 = pitch, amp = voice, air = breath, hiss = [kind, time, length, loudness]. */
function voice({ v, f0, amp, air = [[0, 0]], tense = 0.6, vib = 0, rate = 6, rough = 0.05, hiss = [], len }) {
  const s = new Sound(), over = 4, n = Math.round(len * SR), HR = SR * over;
  const state = Array.from({ length: 6 }, () => [0, 0]), co = Array.from({ length: 6 }, () => [1, 0, 0]);
  const breath = filter(); let ph = 0, jit = 1, shim = 1, odd = 0, tilt = 0, l1 = 0, l2 = 0;
  const open = 0.66 - 0.24 * tense, tiltK = 1 - Math.exp(-TAU * (1800 + 5200 * tense) / HR), aa = 1 - Math.exp(-TAU * 11000 / HR);
  for (let i = 0; i < n; i++) {
    const t = i / SR, hz = at(f0, t, smooth) * (1 + vib * Math.sin(TAU * rate * t));
    let src = 0, gate = 0;
    for (let k = 0; k < over; k++) {
      ph += hz * jit / HR;
      if (ph >= 1) { ph -= 1; jit = 1 + rr(-1, 1) * (0.006 + rough * 0.12); odd = 1 - odd; shim = 1 + rr(-1, 1) * (0.03 + rough) - odd * rough * 1.5; }
      const x = ph / open, g = x < 1 ? x * (2 - 3 * x) * shim : 0;
      gate = x < 1 ? 1 : 0.35;
      tilt += (g - tilt) * tiltK; l1 += (tilt - l1) * aa; l2 += (l1 - l2) * aa; src = l2;
    }
    if (i % 24 === 0) {
      const f = [0, 1, 2].map(j => at(v.map(([a, b]) => [a, MOUTH[b][j]]), t, smooth));
      f[0] = Math.max(f[0], hz * 1.05);                    // a shouting mouth opens with the pitch
      const nose = at(v.map(([a, b]) => [a, b === "n" ? 1 : 0]), t);
      [[f[0], 95 + 60 * nose], [f[1], 130 + 160 * nose], [f[2], 210 + 200 * nose], [4550, 320], [5700, 420], [7400, 900]].forEach(([fr, bw], j) => {
        const r = Math.exp(-Math.PI * bw / SR), c = -r * r, b = 2 * r * Math.cos(TAU * fr / SR);
        co[j] = [1 - b - c, b, c];
      });
    }
    let x = src * at(amp, t) + breath(rnd() * 2 - 1, 900, 0.5, "high") * at(air, t) * 0.16 * gate;
    for (let j = 0; j < 6; j++) { const [a, b, c] = co[j], y = a * x + b * state[j][0] + c * state[j][1]; state[j][1] = state[j][0]; state[j][0] = y; x = y; }
    s.put(i, Math.tanh(x * 1.1) * Math.min(1, (n - i) / SR / 0.045));       // the breath fades too
  }
  for (const [kind, t, l, g] of hiss) s.noise({ t, len: l, vol: g, curve: kind === "t" || kind === "k" ? 2 : 1, attack: kind === "ch" || kind === "f" ? 0.012 : 0.001, q: 2.4, kind: "band", f: { ch: 4300, t: 5200, k: 2600, f: 6800, s: 7600 }[kind] });
  return s.room(0.05, 0.6);
}
/** One shout: h/y/w opening, a main vowel and an ending. p = pitch, l = length. */
function shout(open, main, close, p, l, o = {}) {
  const on = open === "h" ? 0.05 : open === "t" ? 0.03 : 0.0, glide = open === "y" ? "i" : open === "w" ? "w" : open === "hy" ? "i" : open === "hw" ? "w" : main;
  const hs = open[0] === "h", st = hs ? 0.05 : on;
  return voice({
    len: l, v: [[0, glide], [st + 0.03, glide], [st + 0.1, main], [l * 0.65, main], [l, close]],
    f0: [[0, p * 0.82], [st + l * 0.18, p * 1.12], [l * 0.5, p], [l, p * (o.end || 0.62)]],
    amp: [[0, 0], [st, hs ? 0.05 : 0.2], [st + 0.025, 1], [l * 0.55, 0.85], [l * 0.86, 0.25], [l, 0]],
    air: [[0, hs ? 1.6 : 0.2], [st + 0.02, hs ? 1.1 : 0.3], [st + 0.08, 0.22], [l * 0.7, 0.35], [l, o.puff || 0.5]],
    tense: 0.75, rough: 0.07, hiss: open === "t" ? [["t", 0, 0.03, 0.5]] : [], ...o.more,
  });
}

// ---------------------------------------------------------------- all sounds: name -> list of variants
const many = (n, f) => Array.from({ length: n }, (_, i) => () => f(i));
/** A recorded blow, number i of its group. */
const hitrec = (name, i, speed = 1) => load(path.join(__dirname, "recordings", "kenney-impact-sounds", `impact${name}_00${i}.wav`), speed);
/** A recorded blow ready for layering: cut to the impact, softened above `top` Hz, short. Takes 0-4 are the five recordings, 5-9 the same a little slower or faster. */
const blow = (name, i, lead, top, hold, tail, speed = 1) => hitrec(name, i % 5, speed * (i % 10 < 5 ? 1 : [0.93, 1.07, 0.95, 1.06, 0.92][i % 5]) * rr(0.985, 1.015)).onset(lead).low(top).low(top * 1.6).fade(lead / 1000 + hold, tail).level();
/** The weight under a blow: a soft low note that falls. */
const thump = (from, to, len, i) => new Sound().tone({ len, f: [from * (0.94 + (i % 4) * 0.04), to], bend: 5, vol: 1, attack: 0.004, curve: 2.4 });
/** Wood or iron with a hand on it: it knocks, it does not ring. */
const knock = (notes, i, ring = 0.03) => new Sound().struck({ modes: notes.map((f, k) => [f * [1, 1.06, 0.94, 1.03, 0.97, 1.09, 0.91, 1.01][i % 8], 1 / (1 + k * 1.3), ring / (1 + k)]), spread: 0.01 }).level();
const T = n => Math.pow(2, n / 12), D4 = 293.66, Bb3 = 233.08;
/** Wide saws on several notes at once. */
const chord = (notes, len, cut, curve) => notes.reduce((s, f) => s.saw({ len, f, vol: 1.1 / Math.sqrt(notes.length), voices: 5, wide: 0.011, cut, curve }), new Sound());
/** The heart of a cartoon blow: a full, round note that falls within a few hundredths of a second. */
const pok = (from, to, len, i, vol = 1) => { const k = [1, 1.05, 0.96, 1.08, 0.93, 1.02, 0.98, 1.11][i % 8]; return new Sound().tone({ len, f: [from * k, to * k], bend: 9, vol, attack: 0.0015, curve: 2.2, drive: 0.8 }); };
/** The crisp edge that makes it land. */
const snap = (f, len) => new Sound().noise({ len, f: [f, f * 0.55], q: 0.8, vol: 1, attack: 0.0008, curve: 3 }).low(5200).level();
/** Three ways to sound; A is in the game, all of them are on the page build/sounds/pili.html. */
const STYLES = {
  A: { punch: i => pok(520, 128, 0.1, i).add(snap(2300, 0.022), 0, 0.42).add(blow("Punch_medium", i, 6, 3000, 0.03, 0.025), 0, 0.42),
    kick: i => pok(380, 84, 0.15, i).add(snap(1600, 0.034), 0, 0.46).add(blow("Punch_heavy", i, 6, 2600, 0.05, 0.035), 0, 0.5),
    hit: i => pok(330, 96, 0.12, i).add(snap(1300, 0.03), 0, 0.36).add(blow("Soft_heavy", i, 5, 2400, 0.05, 0.03), 0, 0.5).add(pok(260, 110, 0.07, i + 2), 0.085, 0.36) },
  B: { punch: i => snap(1500, 0.045).add(snap(950, 0.05), 0.007, 0.8).add(blow("Punch_medium", i, 5, 4200, 0.05, 0.035), 0, 0.8).add(thump(170, 80, 0.09, i), 0, 0.6).room(0.05, 0.5),
    kick: i => snap(1100, 0.06).add(snap(700, 0.06), 0.009, 0.9).add(blow("Punch_heavy", i, 5, 3600, 0.07, 0.05), 0, 0.9).add(thump(140, 62, 0.14, i), 0, 0.8).room(0.06, 0.6),
    hit: i => snap(900, 0.06).add(blow("Soft_heavy", i, 5, 3200, 0.07, 0.05), 0, 0.9).add(thump(130, 60, 0.14, i), 0, 0.7).room(0.06, 0.6) },
  C: { punch: i => new Sound().tone({ len: 0.075, f: [300 + i * 9, 620 + i * 14], bend: 4, vol: 0.9, attack: 0.002, curve: 1.8 }).add(snap(1800, 0.012), 0, 0.3).add(thump(190, 110, 0.06, i), 0, 0.6),
    kick: i => new Sound().tone({ len: 0.12, f: [210 + i * 7, 470 + i * 11], bend: 4, vol: 0.9, attack: 0.002, curve: 1.8 }).add(snap(1300, 0.02), 0, 0.35).add(thump(150, 80, 0.1, i), 0, 0.8),
    hit: i => new Sound().tone({ len: 0.1, f: [250 + i * 8, 150], bend: 4, vol: 0.9, attack: 0.002, curve: 1.8 }).tone({ t: 0.09, len: 0.08, f: [230 + i * 8, 380], bend: 4, vol: 0.5, curve: 1.8 }).add(snap(1200, 0.016), 0, 0.3) },
};
const S = {
  // ---- shouts with a punch: short
  atk_punch: [
    () => shout("h", "a", "uh", 400, 0.24), () => shout("h", "uh", "uh", 345, 0.2), () => shout("hy", "A", "a", 430, 0.28), () => shout("y", "a", "uh", 415, 0.26),
    () => shout("h", "e", "e", 390, 0.2), () => shout("h", "o", "o", 360, 0.23), () => shout("t", "a", "uh", 440, 0.22), () => shout("h", "a", "a", 480, 0.19, { end: 0.8 }),
    () => shout("w", "a", "uh", 385, 0.27)],
  // ---- shouts with a kick: longer and higher
  atk_kick: [
    // hi-yaaah!
    () => voice({ len: 0.56, v: [[0, "i"], [0.13, "i"], [0.24, "a"], [0.4, "a"], [0.56, "uh"]], f0: [[0, 340], [0.1, 390], [0.16, 370], [0.27, 540], [0.42, 500], [0.56, 300]], amp: [[0, 0], [0.05, 0.1], [0.08, 0.8], [0.14, 0.45], [0.2, 1], [0.42, 0.9], [0.56, 0]], air: [[0, 1.5], [0.07, 0.8], [0.14, 0.3], [0.56, 0.4]], tense: 0.8, rough: 0.08 }),
    () => shout("h", "a", "uh", 470, 0.44), () => shout("y", "a", "a", 490, 0.46, { more: { vib: 0.02, rate: 9 } }), () => shout("hw", "a", "uh", 450, 0.44),
    // ha-tsah!
    () => voice({ len: 0.46, v: [[0, "a"], [0.13, "a"], [0.2, "A"], [0.32, "a"], [0.46, "uh"]], f0: [[0, 350], [0.1, 380], [0.21, 500], [0.33, 470], [0.46, 300]], amp: [[0, 0], [0.045, 0.1], [0.07, 0.85], [0.115, 0.7], [0.13, 0], [0.19, 0], [0.215, 1], [0.34, 0.8], [0.46, 0]], air: [[0, 1.4], [0.06, 0.6], [0.12, 0.1], [0.2, 0.4], [0.46, 0.4]], tense: 0.8, hiss: [["ch", 0.13, 0.075, 0.42]] }),
    // o-raah!
    () => voice({ len: 0.5, v: [[0, "o"], [0.11, "o"], [0.14, "r"], [0.2, "a"], [0.36, "a"], [0.5, "uh"]], f0: [[0, 360], [0.12, 400], [0.22, 510], [0.36, 480], [0.5, 290]], amp: [[0, 0], [0.02, 0.8], [0.11, 0.75], [0.135, 0.2], [0.165, 0.9], [0.36, 0.95], [0.5, 0]], air: [[0, 0.2], [0.5, 0.4]], tense: 0.8, rough: 0.09 }),
    () => shout("hy", "e", "a", 505, 0.42), () => shout("h", "o", "a", 440, 0.4, { end: 0.75 })],
  // ---- being hit: ow, uh, a-ray, oof, eek, ah, ngh
  ouch: [
    () => voice({ len: 0.36, v: [[0, "a"], [0.14, "a"], [0.32, "u"], [0.36, "u"]], f0: [[0, 430], [0.06, 540], [0.2, 430], [0.36, 270]], amp: [[0, 0], [0.012, 1], [0.2, 0.8], [0.36, 0]], air: [[0, 0.3], [0.36, 0.4]], tense: 0.7, rough: 0.08 }),
    () => shout("h", "uh", "uh", 330, 0.2, { end: 0.55, more: { rough: 0.12 } }),
    // aray!
    () => voice({ len: 0.46, v: [[0, "a"], [0.09, "a"], [0.115, "r"], [0.17, "a"], [0.28, "a"], [0.42, "i"], [0.46, "i"]], f0: [[0, 420], [0.1, 440], [0.2, 590], [0.32, 500], [0.46, 330]], amp: [[0, 0], [0.012, 0.8], [0.085, 0.75], [0.11, 0.15], [0.14, 0.95], [0.3, 0.9], [0.46, 0]], air: [[0, 0.2], [0.46, 0.3]], tense: 0.75 }),
    () => voice({ len: 0.3, v: [[0, "u"], [0.12, "u"], [0.3, "w"]], f0: [[0, 330], [0.05, 390], [0.3, 220]], amp: [[0, 0], [0.012, 1], [0.12, 0.7], [0.17, 0]], air: [[0, 0.5], [0.12, 0.6], [0.3, 0]], tense: 0.55, hiss: [["f", 0.14, 0.13, 0.22]] }),
    () => shout("", "i", "i", 610, 0.24, { end: 0.8, more: { tense: 0.6 } }), () => shout("h", "a", "uh", 520, 0.3, { end: 0.5, more: { rough: 0.12 } }),
    () => voice({ len: 0.28, v: [[0, "n"], [0.1, "uh"], [0.28, "n"]], f0: [[0, 300], [0.08, 360], [0.28, 230]], amp: [[0, 0], [0.02, 0.9], [0.14, 0.9], [0.28, 0]], air: [[0, 0.2], [0.28, 0.5]], tense: 0.6, rough: 0.13 })],
  // ---- flying through the air or knocked out
  yell: [[600, 0.85], [660, 0.7], [540, 1.0]].map(([p, l], i) => () => voice({ len: l, v: [[0, ["w", "a", "o"][i]], [0.06, ["w", "a", "o"][i]], [0.18, "a"], [l * 0.7, "a"], [l, "uh"]], f0: [[0, p * 0.7], [0.14, p], [l * 0.4, p * 0.92], [l, p * 0.42]], amp: [[0, 0], [0.03, 0.7], [0.12, 1], [l * 0.7, 0.8], [l, 0]], air: [[0, 0.3], [l, 0.4]], vib: 0.035, rate: 8 + i, tense: 0.8, rough: 0.08 })),
  // ---- lifting and throwing: nnng-HA!
  effort: many(3, i => voice({ len: 0.42, v: [[0, "n"], [0.13, "n"], [0.2, ["a", "e", "uh"][i]], [0.42, "uh"]], f0: [[0, 290 + i * 20], [0.13, 330 + i * 20], [0.22, 460 - i * 25], [0.42, 280]], amp: [[0, 0], [0.03, 0.6], [0.13, 0.65], [0.18, 1], [0.28, 0.8], [0.42, 0]], air: [[0, 0.2], [0.15, 0.6], [0.42, 0.5]], tense: 0.7, rough: 0.11 })),
  jump: many(4, i => shout("h", ["uh", "e", "o", "a"][i], ["uh", "e", "u", "a"][i], [420, 460, 400, 440][i], 0.15, { end: 1.15 }).add(new Sound().noise({ len: 0.16, f: [500, 1800], vol: 0.12, curve: 1.2, attack: 0.03 }))),
  laugh: many(4, i => {
    const s = new Sound(), v = ["a", "e", "i", "A"][i];
    for (let k = 0; k < [5, 4, 5, 3][i]; k++) s.add(shout("h", v, v, [470, 440, 540, 400][i] * (1 - k * 0.045) * rr(0.97, 1.03), 0.13, { end: 0.85, puff: 0.9 }), k * [0.135, 0.15, 0.12, 0.17][i], 1 - k * 0.1);
    return s;
  }),
  cry: many(4, i => {
    const s = new Sound(), v = [["u", "u"], ["a", "uh"], ["uh", "u"], ["e", "e"]][i];
    for (let k = 0; k < 3; k++) s.add(voice({ len: 0.34, v: [[0, v[0]], [0.34, v[1]]], f0: [[0, 430], [0.08, 520 - k * 30 + i * 15], [0.34, 330]], amp: [[0, 0], [0.05, 0.9], [0.2, 0.6], [0.34, 0]], air: [[0, 0.8], [0.34, 0.6]], vib: 0.06, rate: 7 + i, tense: 0.45, rough: 0.07 }), k * 0.36, 1 - k * 0.12);
    return s;
  }),

  // ---- blows
  swing: many(8, i => new Sound().noise({ len: 0.17 + (i % 4) * 0.012, f: [260 + i * 25, 900 + i * 60], q: 1.3, vol: 0.9, attack: 0.06, curve: 1.9 }).low(1900)),
  // Blows in the style of mobile brawlers: a crisp tap, a round note that drops fast ("pok"), a recorded blow underneath
  // for the weight. The recordings are Kenney "Impact Sounds" (CC0), see tools/recordings.
  punch: many(8, i => STYLES.A.punch(i)),
  kick: many(8, i => STYLES.A.kick(i)),
  hit: many(8, i => STYLES.A.hit(i)),
  smash: many(8, i => pok(300, 74, 0.17, i, 1).add(snap(1500, 0.03), 0, 0.5).add(knock([520, 905, 1420], i, 0.035), 0, 0.42).add(blow("Punch_heavy", i, 6, 2600, 0.06, 0.04), 0, 0.6)),
  bonk: many(8, i => pok(360, 130, 0.09, i, 0.7).add(knock([523, 1318, 2093], i, 0.11), 0, 0.62).add(snap(2400, 0.012), 0, 0.3)),
  stone: many(8, i => blow("Generic_light", i, 4, 2600, 0.03, 0.03, 0.8).add(blow("Punch_medium", i + 1, 6, 2200, 0.03, 0.03), 0, 0.6)),
  crack: many(8, i => blow("Plank_medium", i, 8, 3000, 0.06, 0.05).add(blow("Punch_medium", i + 1, 6, 2200, 0.03, 0.03), 0, 0.4)),
  land: many(8, i => blow("Soft_medium", i, 5, 1800, 0.03, 0.025, 0.9).add(blow("Punch_medium", i + 1, 6, 1600, 0.02, 0.02), 0, 0.35).shelf(260, 1.7)),
  clunk: many(8, i => blow("Plate_medium", i, 4, 2000, 0.05, 0.05, 0.8).add(blow("Punch_heavy", i + 1, 6, 2200, 0.05, 0.04), 0, 0.7).add(knock([262, 419, 700], i, 0.06), 0, 0.3)),
  rubber: many(6, i => blow("Soft_heavy", i, 5, 2200, 0.05, 0.04, 1.2).add(blow("Punch_medium", i + 1, 6, 2000, 0.03, 0.03), 0, 0.5).tone({ t: 0.01, len: 0.18, f: [170 + i * 8, 290 + i * 12], bend: 3, vol: 0.22, curve: 2.2 })),
  rumble: many(4, i => blow("Wood_heavy", i, 5, 1800, 0.05, 0.05, 0.7).noise({ t: 0.02, len: 0.55, f: [380, 220], q: 1.2, vol: 0.35, rough: 30, curve: 1.6, attack: 0.02 })),
  boing: many(3, i => new Sound().tone({ len: 0.5, f: [170 + i * 25, 560 + i * 60], bend: 3, vol: 1, curve: 1.6, vib: 0.22, rate: 15 + i * 3, fm: 0.8, ratio: 2 }).noise({ len: 0.03, f: 1600, vol: 0.5 }).room(0.08)),
  slam: many(3, i => new Sound().noise({ len: 0.3, f: [900, 110], q: 0.6, vol: 1.3, curve: 2.4 }).tone({ len: 0.6, f: [140 - i * 8, 32], bend: 6, vol: 1.8, drive: 2.8, curve: 1.6 }).struck({ modes: [[233, 0.35, 0.2], [517, 0.28, 0.15], [811, 0.2, 0.1]], spread: 0.03 }).bits({ t: 0.06, len: 0.35, count: 10, f: [500, 2400], vol: 0.25 }).room(0.28, 1.5)),

  // ---- items
  boom: many(3, i => new Sound().noise({ len: 0.03, f: 2800, q: 0.5, vol: 1.2, curve: 1 }).noise({ len: 1.1, f: [1900 - i * 250, 70], q: 0.6, kind: "low", vol: 1.6, curve: 2.6 }).tone({ len: 0.85, f: [130 - i * 10, 28], bend: 5, vol: 1.9, drive: 3, curve: 1.5 }).noise({ t: 0.12, len: 1.1, f: [420, 120], q: 0.7, vol: 0.7, curve: 1.8, rough: 38 }).bits({ t: 0.18, len: 0.8, count: 22, f: [500, 3200], vol: 0.28 }).room(0.3, 1.7)),
  rocket: many(2, i => new Sound().noise({ len: 0.05, f: 1400, vol: 1 }).tone({ len: 0.16, f: [260, 70], vol: 1, drive: 2 }).noise({ t: 0.03, len: 0.7, f: [600, 2900 + i * 500], q: 0.9, vol: 1.2, attack: 0.05, curve: 1.5, rough: 90 }).noise({ t: 0.03, len: 0.6, f: [2500, 6000], vol: 0.25, curve: 1.4 }).room(0.15)),
  throw: many(3, i => new Sound().noise({ len: 0.26, f: [420 + i * 80, 2600 + i * 350], q: 1.5, vol: 1, attack: 0.05, curve: 1.3 }).tone({ len: 0.2, f: [300 + i * 30, 700], bend: 2, vol: 0.16, curve: 1.4 })),
  grab: many(3, i => new Sound().noise({ len: 0.05, f: [1500 + i * 200, 700], vol: 0.8, curve: 1.6 }).noise({ t: 0.05, len: 0.05, f: 1000, vol: 0.5 }).tone({ len: 0.1, f: [210, 330 + i * 40], bend: 2, vol: 0.6, wave: "tri" })),
  pickup: many(3, i => { const s = new Sound(), k = [1, 1.122, 0.944][i]; [659, 988, 1319].forEach((f, j) => s.struck({ t: j * 0.055, modes: [[f * k, 0.6, 0.07], [f * k * 2.01, 0.22, 0.05], [f * k * 3.9, 0.1, 0.02]] })); return s.room(0.14); }),
  drop: many(2, i => new Sound().tone({ len: 0.1, f: [420 - i * 60, 170], vol: 0.7, wave: "tri" }).noise({ t: 0.06, len: 0.06, f: 800, vol: 0.7 })),
  heal: many(2, i => { const s = new Sound(); [523, 659, 784, 1047, 1319].forEach((f, j) => s.struck({ t: j * 0.07, modes: [[f * (i ? 1.122 : 1), 0.5, 0.14], [f * (i ? 1.122 : 1) * 2, 0.25, 0.1], [f * 3.01, 0.08, 0.05]] })); return s.noise({ len: 0.6, f: [3000, 7000], vol: 0.06, attack: 0.2, curve: 1 }).room(0.3, 1.4); }),
  freeze: many(3, i => { const s = new Sound(); for (let k = 0; k < 11; k++) s.struck({ t: Math.pow(rnd(), 1.5) * 0.35, modes: [[rr(2200, 5600), rr(0.2, 0.5), rr(0.02, 0.09)]] }); return s.noise({ len: 0.4, f: [7000, 2200], vol: 0.5, curve: 1.8, rough: 160 }).tone({ len: 0.2, f: [900, 1900 + i * 200], bend: 2, vol: 0.15 }).room(0.3, 1.3); }),
  icefall: many(2, () => new Sound().noise({ len: 0.05, f: 3500, vol: 1.1 }).tone({ len: 0.25, f: [200, 50], vol: 1.1, drive: 1.5 }).noise({ len: 0.4, f: [5200, 1200], vol: 0.6, rough: 110, curve: 1.8 }).add((() => { const s = new Sound(); for (let k = 0; k < 14; k++) s.struck({ t: rnd() * 0.4, modes: [[rr(1800, 5200), rr(0.15, 0.4), rr(0.015, 0.06)]] }); return s; })()).room(0.25, 1.3)),
  stun: many(3, i => { const s = new Sound(); for (let k = 0; k < 7; k++) s.noise({ t: k * 0.06 + rnd() * 0.03, len: rr(0.03, 0.09), f: rr(2500, 6500), q: 1.2, vol: rr(0.5, 1), rough: 420 }); return s.tone({ len: 0.5, f: [118 + i * 8, 100], vol: 0.7, wave: "square", fm: 3, ratio: 7.1, curve: 1.2 }).tone({ t: 0.05, len: 0.45, f: [1900, 1300], vol: 0.12, vib: 0.05, rate: 11 }).room(0.15); }),
  plop: many(4, i => new Sound().noise({ len: 0.05, f: [900, 400], vol: 1, curve: 1.6 }).tone({ len: 0.12, f: [170 + i * 25, 480 + i * 70], bend: -2, vol: 0.9, curve: 1.6 }).noise({ t: 0.03, len: 0.24, f: [700, 260], q: 2.2, vol: 1.2, rough: 55, curve: 1.6 }).tone({ t: 0.13, len: 0.09, f: [260 + i * 30, 620], bend: -2, vol: 0.45 })),
  slime: many(3, i => { const s = new Sound(); for (let k = 0; k < 5; k++) s.tone({ t: k * 0.055 + rnd() * 0.02, len: 0.09, f: [rr(140, 260), rr(380, 700)], bend: -2, vol: rr(0.4, 0.9), curve: 1.5 }); return s.noise({ len: 0.35, f: [500, 900 + i * 120], q: 2.5, vol: 0.9, rough: 45, curve: 1.4 }); }),
  splash: many(3, i => { const s = new Sound().noise({ len: 0.55, f: [3600 - i * 300, 900], q: 0.6, vol: 1, curve: 2.4 }).tone({ len: 0.12, f: [240, 90], vol: 0.8 }); for (let k = 0; k < 9; k++) s.tone({ t: 0.06 + rnd() * 0.35, len: rr(0.03, 0.07), f: [rr(500, 900), rr(1100, 2200)], bend: -2, vol: rr(0.1, 0.35), curve: 1.4 }); return s.room(0.18); }),
  stink: many(3, i => new Sound().tone({ len: 0.45 + i * 0.12, f: [120 + i * 14, 74], vol: 1, wave: "square", vib: 0.16, rate: 21 + i * 4, fm: 2, ratio: 0.5, curve: 0.9 }).noise({ len: 0.4, f: [600, 300], q: 1.5, vol: 0.8, rough: 62, curve: 1.3 })),
  whoosh: many(2, i => new Sound().noise({ len: 1.0, f: [350, 1500 + i * 300], q: 1.8, vol: 1.2, attack: 0.25, curve: 1.2, rate: 7 }).noise({ len: 0.9, f: [1500, 4200], q: 1, vol: 0.35, attack: 0.3, curve: 1.3, rate: 7 }).room(0.2, 1.4)),
  sizzle: many(2, () => new Sound().noise({ len: 0.6, f: [6500, 3000], q: 0.6, vol: 0.8, rough: 240, curve: 1.6 }).noise({ len: 0.25, f: [900, 300], vol: 0.8 }).bits({ len: 0.5, count: 16, f: [2500, 6500], vol: 0.6, size: 0.008 })),
  slip: many(2, i => new Sound().tone({ len: 0.34, f: [1500 + i * 250, 330], bend: 2, vol: 0.8, curve: 0.8, vib: 0.05, rate: 9, fm: 0.4, ratio: 2 }).noise({ t: 0.34, len: 0.1, f: [900, 300], vol: 1 }).tone({ t: 0.34, len: 0.15, f: [170, 60], vol: 1 })),
  shield: many(2, i => new Sound().struck({ modes: [[523, 0.5, 0.25], [788, 0.4, 0.22], [1046, 0.3, 0.2], [2093, 0.15, 0.12]].map(m => [m[0] * (i ? 1.06 : 1), m[1], m[2]]) }).tone({ len: 0.4, f: [260, 780], bend: 2, vol: 0.4, attack: 0.05 }).noise({ len: 0.4, f: [1500, 6000], vol: 0.12, attack: 0.1, curve: 1 }).room(0.3, 1.4)),
  respawn: many(2, i => new Sound().tone({ len: 0.45, f: [220, 1000 + i * 150], bend: 1.5, vol: 0.5, attack: 0.05, curve: 0.9, vib: 0.03, rate: 14 }).noise({ len: 0.5, f: [900, 5500], vol: 0.3, attack: 0.2, curve: 1 }).struck({ t: 0.36, modes: [[1047, 0.6, 0.12], [1568, 0.4, 0.1], [2093, 0.3, 0.08]] }).room(0.25, 1.3)),
  ko: many(3, i => new Sound().noise({ len: 0.02, f: 3000, vol: 1, curve: 1 }).tone({ len: 0.5, f: [210 - i * 15, 36], bend: 7, vol: 1.7, drive: 2.6 }).noise({ len: 0.25, f: [1600, 200], vol: 1.1 }).struck({ t: 0.02, modes: [[880, 0.55, 0.32], [1320, 0.35, 0.26], [2217, 0.2, 0.18], [3530, 0.1, 0.1]].map(m => [m[0] * [1, 0.89, 1.12][i], m[1], m[2]]) }).room(0.25, 1.4)),

  // ---- the match: one clear beat per second, then the drop
  count: [() => new Sound().tone({ len: 0.2, f: [190, 52], bend: 7, vol: 1, drive: 1.2, curve: 1.6 }).noise({ len: 0.012, f: 5200, q: 0.6, vol: 0.5, curve: 1 })
    .saw({ len: 0.42, f: D4, vol: 0.8, voices: 5, wide: 0.01, cut: [[0, 5200], [0.09, 1500], [0.4, 500]], q: 1.4, curve: 2.2 }).saw({ len: 0.36, f: D4 * 2, vol: 0.45, voices: 3, cut: [[0, 7000], [0.12, 1800]], curve: 2.6 })
    .struck({ modes: [[D4 * 4, 0.22, 0.07], [D4 * 6, 0.1, 0.05]] }).room(0.22, 1.5)],
  go: [() => new Sound().tone({ len: 0.6, f: [230, 40], bend: 8, vol: 1.5, drive: 2, curve: 1.5 }).noise({ len: 0.5, f: [7000, 1200], q: 0.5, vol: 0.55, curve: 3 })
    .add(chord([D4, D4 * 1.5, D4 * 2, D4 * 2.52, D4 * 3], 1.1, [[0, 9000], [0.25, 4200], [1.1, 700]], 1.7)).struck({ modes: [[D4 * 8, 0.16, 0.2], [D4 * 12, 0.08, 0.14]] }).room(0.3, 1.8)],
  tick: many(2, i => new Sound().noise({ len: 0.03, f: 7600, q: 0.7, vol: 0.55, curve: 2.4 }).tone({ len: 0.05, f: [1500 - i * 220, 980 - i * 160], bend: 6, vol: 0.7, curve: 2 }).tone({ len: 0.07, f: [240, 110], vol: 0.5 }).room(0.1)),
  win: [() => { const s = new Sound(), at_ = [0, 0.3, 0.6], roots = [Bb3, Bb3 * T(2), Bb3 * T(4)];
    roots.forEach((r, i) => { const l = i === 2 ? 1.7 : 0.34, t = at_[i];
      s.tone({ t, len: 0.3, f: [200, 46], bend: 8, vol: 1.1, drive: 1.6 }).noise({ t, len: i === 2 ? 0.9 : 0.12, f: [8000, 3000], q: 0.5, vol: 0.32, curve: 3 });
      s.saw({ t, len: l, f: r / 2, vol: 0.8, voices: 2, wide: 0.004, cut: [[0, 900], [0.3, 350]], curve: 1.2 });
      s.add(chord([r, r * T(4), r * T(7), r * 2, r * T(16)], l, [[0, 7500], [0.2, 3600], [l, 1100]], i === 2 ? 1.4 : 0.8), t, 1); });
    [12, 16, 19, 24, 28, 31, 36].forEach((n, k) => s.struck({ t: 0.66 + k * 0.075, modes: [[roots[2] * T(n), 0.3, 0.13], [roots[2] * T(n) * 2, 0.1, 0.07]] }));
    return s.room(0.32, 1.8); }],
  lose: [() => { const s = new Sound(); [[0, 0], [0.34, -2], [0.68, -4]].forEach(([t, n], i) => { const r = D4 * T(n), l = i === 2 ? 1.5 : 0.42;
      s.tone({ t, len: 0.3, f: [120, 44], bend: 6, vol: 0.9, drive: 1 });
      for (const k of [0, 3, 7, 12]) s.saw({ t, len: l, f: i === 2 ? [r * T(k), r * T(k - 5)] : r * T(k), vol: 0.34, voices: 4, cut: [[0, 2600], [0.25, 1100], [l, 260]], q: 1.1, curve: 1.2 }); });
    return s.room(0.3, 1.8); }],

  // ---- menus
  click: many(3, i => new Sound().tone({ len: 0.045, f: [980 + i * 60, 520 + i * 30], bend: 6, vol: 0.8, curve: 2 }).tone({ len: 0.06, f: [260, 130], vol: 0.6 }).noise({ len: 0.006, f: 6000, q: 0.6, vol: 0.4, curve: 1 }).room(0.05, 0.5)),
  back: many(2, i => new Sound().tone({ len: 0.05, f: [620 - i * 30, 480], bend: 5, vol: 0.7 }).tone({ t: 0.05, len: 0.08, f: [430 - i * 20, 300], bend: 5, vol: 0.7 }).noise({ len: 0.006, f: 4200, vol: 0.3, curve: 1 }).room(0.07, 0.6)),
  select: many(3, i => new Sound().tone({ len: 0.05, f: [660, 760], bend: 4, vol: 0.55 }).tone({ t: 0.04, len: 0.11, f: [990 + i * 20, 1100 + i * 20], bend: 4, vol: 0.6, curve: 2.4 }).noise({ len: 0.005, f: 7000, vol: 0.3, curve: 1 }).room(0.1, 0.8)),
  confirm: many(2, i => { const s = new Sound(); [0, 7, 12].forEach((n, k) => s.saw({ t: k * 0.05, len: 0.3, f: D4 * 2 * T(n + i * 2 - 2), vol: 0.5, voices: 3, cut: [[0, 8000], [0.1, 2400]], q: 1.2, curve: 2.6 })); return s.tone({ len: 0.16, f: [180, 60], bend: 7, vol: 0.8, drive: 1 }).noise({ len: 0.2, f: [2500, 8000], vol: 0.12, attack: 0.05 }).room(0.2, 1.3); }),
  logo: [() => new Sound().noise({ len: 0.34, f: [500, 6500], q: 1.1, vol: 0.5, attack: 0.3, curve: 0.3 }).tone({ t: 0.34, len: 0.7, f: [210, 38], bend: 8, vol: 1.5, drive: 1.8, curve: 1.6 }).noise({ t: 0.34, len: 0.6, f: [6000, 900], q: 0.5, vol: 0.4, curve: 3 })
    .add(chord([D4, D4 * T(7), D4 * T(14), D4 * T(16), D4 * T(21)], 1.4, [[0, 6500], [0.3, 2600], [1.4, 600]], 1.6), 0.34, 0.9).room(0.32, 1.8)],
  // a llama that is not pleased: mmm-mehehehe
  llama: many(3, i => voice({ len: 0.95, v: [[0, "n"], [0.1, "n"], [0.17, "e"], [0.6, "a"], [0.95, "uh"]], f0: [[0, 300 + i * 25], [0.15, 390 + i * 30], [0.5, 350 + i * 25], [0.95, 230]], amp: [[0, 0], [0.04, 0.5], [0.12, 0.6], [0.17, 1], [0.7, 0.75], [0.95, 0]], air: [[0, 0.1], [0.95, 0.5]], vib: 0.11, rate: 8.5 + i, tense: 0.85, rough: 0.12 }).room(0.12)),

  // ---- items
  ding: many(2, i => { const s = new Sound(), k = T(i * 2); [0, 4, 7, 12, 16].forEach((n, j) => s.struck({ t: j * 0.045, modes: [[D4 * 2 * k * T(n), 0.4, 0.22], [D4 * 4 * k * T(n) * 1.003, 0.16, 0.12]] })); return s.add(chord([D4 * k, D4 * k * T(7), D4 * k * T(16)], 0.8, [[0, 600], [0.3, 3200], [0.8, 700]], 1.2), 0, 0.5).room(0.34, 1.8); }),
  star: many(2, i => { const s = new Sound(), k = T(i * 2); [0, 4, 7, 12, 16, 19, 24].forEach((n, j) => s.saw({ t: j * 0.05, len: 0.34, f: D4 * k * T(n), vol: 0.42, voices: 4, cut: [[0, 8500], [0.2, 2500]], q: 1.3, curve: 2 })); return s.add(chord([D4 * 2 * k, D4 * 2 * k * T(4), D4 * 2 * k * T(7)], 0.8, [[0, 9000], [0.8, 1500]], 1.6), 0.35, 0.9).tone({ t: 0.35, len: 0.3, f: [180, 50], bend: 7, vol: 0.8, drive: 1 }).noise({ t: 0.1, len: 0.7, f: [4000, 9000], vol: 0.12, attack: 0.3, curve: 1 }).room(0.3, 1.6); }),
  zip: many(2, i => new Sound().noise({ len: 0.5, f: [500, 6500 + i * 900], q: 1.3, vol: 0.9, attack: 0.09, curve: 1.3 }).saw({ len: 0.42, f: [110 + i * 15, 660 + i * 60], vol: 0.6, voices: 4, wide: 0.02, cut: [[0, 700], [0.3, 6000]], q: 1.6, curve: 1.1 }).tone({ len: 0.14, f: [160, 60], vol: 0.7 }).room(0.2, 1.3)),
  drink: many(3, i => { const s = new Sound(); for (let k = 0; k < 3; k++) s.tone({ t: k * 0.13, len: 0.09, f: [190 + k * 25 + i * 12, 430 + k * 50], bend: -2, vol: 0.9, curve: 1.3 }).noise({ t: k * 0.13, len: 0.05, f: [700, 1500], q: 2.5, vol: 0.4 }); [0, 7, 12].forEach((n, j) => s.struck({ t: 0.42 + j * 0.05, modes: [[D4 * 2 * T(n), 0.4, 0.13], [D4 * 4 * T(n), 0.14, 0.08]] })); return s.room(0.2, 1.3); }),
  surprise: many(2, i => new Sound().tone({ len: 0.28, f: [190, 760 + i * 80], bend: -1.5, vol: 0.6, curve: 0.8, vib: 0.18, rate: 17, fm: 1, ratio: 2 }).add(chord([D4 * 2, D4 * 2 * T(1), D4 * 2 * T(6), D4 * 2 * T(13)], 0.6, [[0, 7000], [0.15, 3000], [0.6, 900]], 2), 0.26, 1).tone({ t: 0.26, len: 0.3, f: [200, 50], bend: 7, vol: 1, drive: 1.5 }).room(0.2, 1.3)),
  balloon: many(3, i => new Sound().tone({ len: 0.34, f: [310 - i * 20, 105 - i * 6], bend: 4, vol: 1, curve: 1.7, fm: 1.3, ratio: 1.5 }).tone({ t: 0.02, len: 0.26, f: [520 + i * 40, 230], vol: 0.3, vib: 0.08, rate: 26 }).noise({ len: 0.05, f: [1500, 500], vol: 0.6 }).room(0.14)),
  steam: many(2, i => new Sound().noise({ len: 1.1, f: [6800 - i * 500, 3600], q: 0.5, vol: 0.8, attack: 0.03, curve: 1.5 }).noise({ len: 0.9, f: [1500, 700], q: 1.1, vol: 0.4, curve: 1.8, rough: 60 }).tone({ len: 0.12, f: [170, 60], vol: 0.6 }).room(0.16, 1.2)),
};
const LOUD = { atk_punch: 0.05, atk_kick: 0.052, ouch: 0.068, yell: 0.12, effort: 0.055, jump: 0.08, swing: 0.026, punch: 0.072, kick: 0.082, hit: 0.075, smash: 0.09, bonk: 0.06, rubber: 0.07, clunk: 0.065, rumble: 0.09, balloon: 0.13, count: 0.17, go: 0.24, tick: 0.07, win: 0.2, lose: 0.16, click: 0.075, back: 0.075, select: 0.075, confirm: 0.12, logo: 0.17, llama: 0.12, ding: 0.15, star: 0.17, zip: 0.14, drink: 0.13, surprise: 0.17, steam: 0.13, boing: 0.09, stone: 0.065, crack: 0.07, land: 0.06, ko: 0.13, throw: 0.1, drop: 0.13, grab: 0.13, laugh: 0.14, cry: 0.18, boom: 0.3, slam: 0.24, pickup: 0.15, heal: 0.16, shield: 0.15, respawn: 0.16, freeze: 0.16 };
const TITLES = { count: "3, 2, 1", go: "GO!", tick: "Huling 10 segundo", win: "Panalo", lose: "Talo", click: "Pindot sa menu", back: "Bumalik", select: "Pumili", confirm: "Malaking button", logo: "Pagbukas ng laro", llama: "Llama", punch: "Suntok (recording)", kick: "Sipa (recording)", hit: "Tama ng ibinato (recording)", atk_punch: "Sigaw sa suntok", atk_kick: "Sigaw sa sipa", ouch: "Tinamaan", yell: "Tumilapon / na-K.O.", effort: "Bumuhat / naghagis", jump: "Talon", laugh: "Tawa", cry: "Iyak" };

fs.mkdirSync(OUT, { recursive: true });
let count = 0, rows = "", bytes = 0;
for (const [name, list] of Object.entries(S)) {
  let row = "";
  list.forEach((make, i) => {
    reseed(7919 * (i + 1) + [...name].reduce((a, c) => a * 31 + c.charCodeAt(0) >>> 0, 7));
    const b = wav(master(make().d, LOUD[name] || 0.24)), file = `${name}_${i + 1}.wav`;
    if (b.length < 1500 || b.length > 260000) throw new Error(file + " has an odd length: " + b.length);
    fs.writeFileSync(path.join(OUT, file), b); bytes += b.length; count++;
    row += `<button onclick="p('${file}')">${i + 1}</button>`;
  });
  rows += `<tr><th>${TITLES[name] || name}<small>${TITLES[name] ? name : ""}</small></th><td>${row}</td></tr>`;
}
fs.writeFileSync(path.join(OUT, "index.html"), `<!doctype html><html lang="fil"><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Crazy Llama: mga tunog</title><style>body{font:18px system-ui;background:#1c1830;color:#fff;max-width:820px;margin:24px auto;padding:0 16px}th{text-align:left;padding:8px 18px 8px 0;font-weight:600}small{display:block;opacity:.6;font-weight:400}button{font:inherit;min-width:46px;padding:8px;margin:3px;border:0;border-radius:10px;background:#ffb81f;color:#1c1830;cursor:pointer}button:focus-visible{outline:3px solid #fff}</style><h1>Mga tunog ng Crazy Llama</h1><p>Pindutin ang numero para marinig.</p><p>Musika sa menu<br><audio controls loop src="../music/music_menu.wav"></audio></p><p>Musika sa laban<br><audio controls loop src="../music/music_battle.wav"></audio></p><table>${rows}</table><script>let a;function p(f){if(a)a.pause();a=new Audio(f);a.play()}</script></html>`);
console.log(`${count} sounds, ${(bytes / 1e6).toFixed(1)} MB in ${OUT}`);

// ---- the three styles of blow side by side, to choose by ear. In a folder of its own, so that they are not imported.
const PICK = path.join(OUT, "pili"); fs.mkdirSync(PICK, { recursive: true });
let cards = "";
for (const [k, [name, text]] of Object.entries({ A: ["A. Arcade", "Bilog at malutong na “pok”. Ito ang nasa laro ngayon."], B: ["B. Pelikula", "Totoong sampal at bagsak, parang sa action movie."], C: ["C. Cartoon", "Magaan at nakakatawang “bop”."] })) {
  let row = "";
  for (const [w, label] of [["punch", "Suntok"], ["kick", "Sipa"], ["hit", "Tama ng ibinato"]]) {
    for (let i = 0; i < 4; i++) { reseed(977 * (i + 1) + k.charCodeAt(0)); fs.writeFileSync(path.join(PICK, `${k}_${w}_${i}.wav`), wav(master(STYLES[k][w](i).d, LOUD[w]))); }
    row += `<button onclick="p('${k}_${w}')">${label}</button>`;
  }
  cards += `<section><h2>${name}</h2><p>${text}</p>${row}<button class="go" onclick="fight('${k}')">Pakinggan ang isang laban</button></section>`;
}
fs.writeFileSync(path.join(OUT, "pili.html"), `<!doctype html><html lang="fil"><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Pumili ng tunog ng tama</title><style>body{font:18px system-ui;background:#1c1046;color:#fff;max-width:760px;margin:24px auto;padding:0 16px}section{background:#140f28;border-radius:18px;padding:6px 20px 20px;margin:16px 0}h2{margin-bottom:0}p{color:#c2bfe0;margin-top:4px}button{font:inherit;font-weight:600;padding:12px 18px;margin:4px 6px 4px 0;border:0;border-radius:12px;background:#3a3166;color:#fff;cursor:pointer}.go{background:#ffc229;color:#17122b}button:focus-visible{outline:3px solid #fff}</style><h1>Aling tunog ng tama ang gusto mo?</h1><p>Pindutin ang mga button, saka sabihin kung A, B o C.</p>${cards}<script>let n=0;function p(f,v){const a=new Audio("pili/"+f+"_"+(n++%4)+".wav");a.volume=v||1;a.play()}function fight(k){[0,330,700,1000,1500,1800,2300].forEach((t,i)=>setTimeout(()=>p(k+"_"+["punch","punch","kick","punch","kick","punch","hit"][i]),t))}</script></html>`);

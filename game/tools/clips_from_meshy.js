// Turns motions bought from Meshy into clips for our own body of 17 bones.
// node game/tools/clips_from_meshy.js <rest.json of the avatar converter> <rigged character .glb> <out.json> <motions .glb ...>
// The motions fit one skeleton (Mixamo names), our bones have no turn of their own at rest and the arms hang down. So every
// limb gets the turn that leads from its resting direction here to where the motion points it. Faces stay with rig.gd.
const fs = require("fs"), FPS = 24;
const [restFile, rigFile, out, ...files] = process.argv.slice(2);
const rest = JSON.parse(fs.readFileSync(restFile));
// Ours, in the order of Rig.CLIP_BONES: [their bone, parent here (index), [our joint, next joint], [their joint, next joint]]
const BONES = [["Hips", -1], ["Spine2", 0], ["Head", 1], ["LeftArm", 1, [7, 8], "LeftForeArm"], ["LeftForeArm", 3, [8], "LeftHand"], ["RightArm", 1, [9, 10], "RightForeArm"], ["RightForeArm", 5, [10], "RightHand"],
	["LeftUpLeg", 0], ["LeftLeg", 7], ["RightUpLeg", 0], ["RightLeg", 9]];
const LOWER = 15 * Math.PI / 180;       // as in avatars_from_blend.py: how far the forearms hang from vertical

const mul = (a, b) => [a[3] * b[0] + a[0] * b[3] + a[1] * b[2] - a[2] * b[1], a[3] * b[1] - a[0] * b[2] + a[1] * b[3] + a[2] * b[0], a[3] * b[2] + a[0] * b[1] - a[1] * b[0] + a[2] * b[3], a[3] * b[3] - a[0] * b[0] - a[1] * b[1] - a[2] * b[2]];
const inv = q => [-q[0], -q[1], -q[2], q[3]];
const unit = v => { const l = Math.hypot(...v); return v.map(x => x / l); };
const turn = (q, v) => mul(mul(q, [...v, 0]), inv(q)).slice(0, 3);
const arc = (a, b) => { a = unit(a); b = unit(b); return unit([a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0], 1 + a[0] * b[0] + a[1] * b[1] + a[2] * b[2]]); };
const mix = (a, b, k) => { const s = a.reduce((t, x, i) => t + x * b[i], 0) < 0 ? -1 : 1; return unit(a.map((x, i) => x * (1 - k) + s * b[i] * k)); };

function open(file) {
	const b = fs.readFileSync(file), n = b.readUInt32LE(12), j = JSON.parse(b.slice(20, 20 + n)), bin = b.slice(28 + n);
	const read = i => {
		const a = j.accessors[i], v = j.bufferViews[a.bufferView], w = { SCALAR: 1, VEC3: 3, VEC4: 4, MAT4: 16 }[a.type], step = v.byteStride || w * 4;
		if (a.componentType !== 5126) throw Error("only float keys are supported");
		return Array.from({ length: a.count }, (_, k) => Array.from({ length: w }, (_, c) => bin.readFloatLE((v.byteOffset || 0) + (a.byteOffset || 0) + k * step + c * 4)));
	};
	const up = {};
	j.nodes.forEach((q, i) => (q.children || []).forEach(c => up[c] = i));
	const id = name => j.nodes.findIndex(q => q.name && q.name.replace(/^mixamorig:?/, "") === name);
	return { j, read, up, id };
}
// Where a bone is and how it is turned, from the turns of everything above it.
function world(g, i, pose) {
	if (i === undefined) return { q: [0, 0, 0, 1], p: [0, 0, 0], s: 1 };
	const a = world(g, g.up[i], pose), n = g.j.nodes[i], x = pose[i] || {};
	const t = x.translation || n.translation || [0, 0, 0], s = (x.scale || n.scale || [1, 1, 1])[0];
	return { q: unit(mul(a.q, x.rotation || n.rotation || [0, 0, 0, 1])), p: turn(a.q, t.map(v => v * a.s)).map((v, k) => v + a.p[k]), s: a.s * s };
}

const rig = open(rigFile), bind = {};
for (const n of ["Hips", "Spine2", "Head", "LeftArm", "LeftForeArm", "LeftHand", "RightArm", "RightForeArm", "RightHand", "LeftUpLeg", "LeftLeg", "RightUpLeg", "RightLeg"]) bind[n] = world(rig, rig.id(n), {});
const scale = rest[0][1] / bind.Hips.p[1];
const fix = BONES.map(([name, , ours, next]) => {
	if (!ours) return [0, 0, 0, 1];
	const to = ours.length === 2 ? rest[ours[1]].map((v, k) => v - rest[ours[0]][k]) : [Math.sin(LOWER) * (name[0] === "L" ? 1 : -1), -Math.cos(LOWER), 0];
	return inv(arc(bind[next].p.map((v, k) => v - bind[name].p[k]), to));
});

const clips = fs.existsSync(out) ? JSON.parse(fs.readFileSync(out)) : {};
for (const file of files) {
	const g = open(file);
	for (const a of g.j.animations) {
		const tracks = a.channels.map(c => ({ node: c.target.node, path: c.target.path, t: g.read(a.samplers[c.sampler].input).map(x => x[0]), v: g.read(a.samplers[c.sampler].output) }));
		const end = Math.max(...tracks.map(x => x.t[x.t.length - 1])), n = Math.round(end * FPS) + 1;
		const rot = [], hips = [];
		let last = [];
		for (let f = 0; f < n; f++) {
			const at = Math.min(end, f / FPS), pose = {};
			for (const x of tracks) {
				let k = x.t.findIndex(q => q > at);
				k = k < 0 ? x.t.length - 1 : Math.max(1, k);
				const s = x.t.length < 2 ? 0 : Math.min(1, Math.max(0, (at - x.t[k - 1]) / (x.t[k] - x.t[k - 1])));
				const u = x.v[Math.max(0, k - 1)], w = x.v[k];
				(pose[x.node] ||= {})[x.path] = x.path === "rotation" ? mix(u, w, s) : u.map((y, c) => y + (w[c] - y) * s);
			}
			const all = BONES.map(([name], i) => mul(mul(world(g, g.id(name), pose).q, inv(bind[name].q)), fix[i]));
			BONES.forEach(([, parent], i) => {
				let q = unit(parent < 0 ? all[i] : mul(inv(all[parent]), all[i]));
				if (last[i] && q.reduce((s, x, c) => s + x * last[i][c], 0) < 0) q = q.map(x => -x);
				last[i] = q;
				rot.push(...q.map(x => Math.round(x * 32767)));
			});
			const p = world(g, g.id("Hips"), pose).p;
			hips.push(...p.map((v, k) => Math.round((v - bind.Hips.p[k]) * scale * 1000)));       // in millimetres
		}
		clips[a.name] = { fps: FPS, frames: n, hips, rot: Buffer.from(new Int16Array(rot).buffer).toString("base64") };
		const range = k => { const v = hips.filter((_, i) => i % 3 === k); return Math.min(...v) + ".." + Math.max(...v); };
		console.log(a.name, n, "frames, hips x", range(0), "y", range(1), "z", range(2), "from", hips.slice(0, 3).join(), "to", hips.slice(-3).join());
	}
}
fs.writeFileSync(out, JSON.stringify(clips));
console.log(out, fs.statSync(out).size, "bytes, scale", scale.toFixed(3));

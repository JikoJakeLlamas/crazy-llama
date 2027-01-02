// Run after every export to build/web: writes packed copies of the two large files, which game/web/shell.html asks for first.
const fs = require("fs"), path = require("path"), zlib = require("zlib");
const dir = path.join(__dirname, "..", "build", "web"), mb = n => (n / 1e6).toFixed(1) + " MB";
const sum = require("crypto").createHash("sha256");
let all = 0;
for (const name of ["index.wasm", "index.pck"]) {
  const whole = fs.readFileSync(path.join(dir, name)), packed = zlib.gzipSync(whole, { level: 9 });
  fs.writeFileSync(path.join(dir, name + ".packed"), packed);
  sum.update(packed);
  all += packed.length;
  console.log(`${name}: ${mb(whole.length)} -> ${mb(packed.length)}`);
}
// The number of the build: the page keeps the files until it changes.
const page = path.join(dir, "index.html"), text = fs.readFileSync(page, "utf8");
if (!/const BUILD = "\w*";/.test(text)) throw Error("index.html has no BUILD");
fs.writeFileSync(page, text.replace(/const BUILD = "\w*";/, `const BUILD = "${sum.digest("hex").slice(0, 12)}";`));
console.log("download: " + mb(all));

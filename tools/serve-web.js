// Serves build/web on this computer only: node tools/serve-web.js [port]
const http = require("http"), fs = require("fs"), path = require("path");
const root = path.join(__dirname, "..", "build", "web"), port = Number(process.argv[2] || 8060);
const types = { ".html": "text/html", ".js": "text/javascript", ".wasm": "application/wasm", ".png": "image/png" };
http.createServer((q, r) => {
  let name;
  try { name = decodeURIComponent(q.url.split("?")[0]); } catch { r.writeHead(400).end(); return; }
  const file = path.join(root, name === "/" ? "index.html" : name);
  if (!file.startsWith(root + path.sep)) { r.writeHead(403).end(); return; }
  fs.stat(file, (e, s) => {
    if (e || !s.isFile()) { r.writeHead(404).end("not found"); return; }
    // The browser keeps the files and only asks whether they are still the same.
    const tag = `"${s.size}-${s.mtimeMs}"`, head = { "Cache-Control": "no-cache", ETag: tag };
    if (q.headers["if-none-match"] === tag) { r.writeHead(304, head).end(); return; }
    r.writeHead(200, { ...head, "Content-Type": types[path.extname(file)] || "application/octet-stream", "Content-Length": s.size });
    fs.createReadStream(file).on("error", () => r.destroy()).pipe(r);
  });
}).listen(port, "127.0.0.1", () => console.log("Crazy Llama: http://localhost:" + port));

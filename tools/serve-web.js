// Serves build/web on this computer only: node tools/serve-web.js [port]
const http = require("http"), fs = require("fs"), path = require("path");
const root = path.join(__dirname, "..", "build", "web"), port = Number(process.argv[2] || 8060);
const types = { ".html": "text/html", ".js": "text/javascript", ".wasm": "application/wasm", ".png": "image/png" };
http.createServer((q, r) => {
  let name;
  try { name = decodeURIComponent(q.url.split("?")[0]); } catch { r.writeHead(400).end(); return; }
  const file = path.join(root, name === "/" ? "index.html" : name);
  if (!file.startsWith(root + path.sep)) { r.writeHead(403).end(); return; }
  fs.readFile(file, (e, d) => {
    if (e) { r.writeHead(404).end("not found"); return; }
    r.writeHead(200, { "Content-Type": types[path.extname(file)] || "application/octet-stream", "Cache-Control": "no-store" }).end(d);
  });
}).listen(port, "127.0.0.1", () => console.log("Crazy Llama: http://localhost:" + port));

// Serves build/web on this computer only: node tools/serve-web.js [port] [web port of the game server]
// Like Caddy on the real server, it passes /play on to the game server (started with --web-port 7780).
const http = require("http"), net = require("net"), fs = require("fs"), path = require("path");
const root = path.join(__dirname, "..", "build", "web"), port = Number(process.argv[2] || 8060), gamePort = Number(process.argv[3] || 7780);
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
}).on("upgrade", (q, browser, head) => {
  if (q.url !== "/play") { browser.destroy(); return; }
  const game = net.connect(gamePort, "127.0.0.1", () => {
    const headers = q.rawHeaders.reduce((all, h, i) => all + h + (i % 2 ? "\r\n" : ": "), "");
    game.write(`GET /play HTTP/1.1\r\n${headers}\r\n`);
    game.write(head);
    browser.pipe(game).pipe(browser);
  });
  game.on("error", () => browser.destroy());
  browser.on("error", () => game.destroy());
}).listen(port, "127.0.0.1", () => console.log("Riot Rumble: http://localhost:" + port));

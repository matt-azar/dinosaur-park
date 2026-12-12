// Serves a folder and prints the page's console until a line matches, or a timeout.
const { chromium, firefox } = require('playwright');
const http = require('http'), fs = require('fs'), path = require('path');
const [dir, pattern, secs, browser] = [process.argv[2], new RegExp(process.argv[3]), +process.argv[4] || 60, process.argv[5] || 'chromium'];
const types = { '.html': 'text/html', '.js': 'application/javascript', '.wasm': 'application/wasm', '.pck': 'application/octet-stream', '.png': 'image/png' };
const server = http.createServer((q, r) => {
  const f = path.join(dir, decodeURIComponent(q.url.split('?')[0] === '/' ? '/index.html' : q.url.split('?')[0]));
  fs.readFile(f, (e, d) => { if (e) { r.writeHead(404); r.end(); } else { r.writeHead(200, { 'Content-Type': types[path.extname(f)] || 'application/octet-stream' }); r.end(d); } });
}).listen(0, async () => {
  const port = server.address().port;
  const b = await (browser === 'firefox' ? firefox : chromium).launch(browser === 'firefox' ? {} : { args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'] });
  const page = await b.newPage();
  let done = false;
  const t0 = Date.now();
  page.on('console', m => { console.log(m.text()); if (pattern.test(m.text())) done = true; });
  page.on('pageerror', e => console.log('PAGEERROR ' + e.message));
  await page.goto(`http://localhost:${port}/` + (process.argv[6] || ''));
  while (!done && Date.now() - t0 < secs * 1000) await new Promise(r => setTimeout(r, 250));
  console.log(done ? `MATCHED after ${((Date.now() - t0) / 1000).toFixed(1)} s` : 'TIMEOUT');
  await b.close(); server.close();
});

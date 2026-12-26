import { writeFile } from "node:fs/promises";
import { setTimeout as sleep } from "node:timers/promises";

const port = process.argv[2] || "9227";
const outDir = process.argv[3] || "screenshots";
const base = `http://127.0.0.1:${port}`;

let targets = null;
for (let i = 0; i < 30; i++) {
  try { targets = await (await fetch(`${base}/json`)).json(); } catch (_) { /* retry */ }
  if (targets && targets.some((t) => t.type === "page")) break;
  await sleep(250);
}
const page = targets && targets.find((t) => t.type === "page");
if (!page) throw new Error("No page target");

const ws = new WebSocket(page.webSocketDebuggerUrl);
await new Promise((resolve, reject) => {
  ws.addEventListener("open", resolve, { once: true });
  ws.addEventListener("error", reject, { once: true });
});
let seq = 0;
const pending = new Map();
ws.addEventListener("message", (event) => {
  const msg = JSON.parse(typeof event.data === "string" ? event.data : Buffer.from(event.data).toString("utf8"));
  if (!msg.id) return;
  const entry = pending.get(msg.id);
  if (!entry) return;
  pending.delete(msg.id);
  if (msg.error) entry.reject(new Error(JSON.stringify(msg.error)));
  else entry.resolve(msg.result);
});
function send(method, params = {}) {
  return new Promise((resolve, reject) => {
    const id = ++seq;
    pending.set(id, { resolve, reject });
    ws.send(JSON.stringify({ id, method, params }));
  });
}
async function evaluate(expression) {
  const r = await send("Runtime.evaluate", { expression, returnByValue: true, awaitPromise: true });
  if (r.exceptionDetails) throw new Error(r.exceptionDetails.exception?.description || r.exceptionDetails.text);
  return r.result?.value;
}
async function capture(name) {
  const r = await send("Page.captureScreenshot", { format: "png", captureBeyondViewport: false });
  const file = `${outDir}/${name}.png`;
  await writeFile(file, Buffer.from(r.data, "base64"));
  console.log(`saved ${file}`);
}

await send("Page.enable");
await send("Runtime.enable");
await send("Emulation.setDeviceMetricsOverride", {
  width: 1440,
  height: 900,
  deviceScaleFactor: 1,
  mobile: false,
});
await sleep(700);

// Timeline hover preview
await evaluate(`(() => {
  const t = document.querySelector('#track');
  const r = t.getBoundingClientRect();
  const x = r.left + r.width * 0.58;
  t.dispatchEvent(new MouseEvent('mouseenter', { clientX: x, bubbles: true }));
  t.dispatchEvent(new MouseEvent('mousemove', { clientX: x, bubbles: true }));
  return true;
})()`);
await sleep(450);
await capture("track-preview");
await evaluate(`document.querySelector('#track').dispatchEvent(new MouseEvent('mouseleave'))`);
await sleep(150);

// More tools popover -> Intro / outro panel -> back to tools
await evaluate(`document.querySelector('#moreToolsBtn').click()`);
await sleep(300);
await evaluate(`document.querySelector('#segmentsBtn').click()`);
await sleep(400);
await capture("segments-panel");
await evaluate(`document.querySelector('#segmentsBackBtn').click()`);
await sleep(400);
await capture("tools-popover");
await evaluate(`document.querySelector('#toolsCloseBtn').click()`);
await sleep(150);

// A-B loop bar: visible next-step controls
await evaluate(`document.querySelector('#moreToolsBtn').click()`);
await sleep(300);
await evaluate(`document.querySelector('#loopBtn').click()`);
await sleep(450);
await capture("ab-loop");
await evaluate(`document.querySelector('#abClearBtn').click()`);
await sleep(200);
await evaluate(`document.querySelector('#abCloseBtn').click()`);
await sleep(200);

// Shortcuts sheet
await evaluate(`document.dispatchEvent(new KeyboardEvent('keydown', { key: '?', bubbles: true, cancelable: true }))`);
await sleep(400);
await capture("shortcuts");
await evaluate(`document.querySelector('#shortcutsCloseBtn').click()`);
await sleep(150);

// Right-click context menu
await evaluate(`(() => {
  const s = document.querySelector('#stage');
  const r = s.getBoundingClientRect();
  s.dispatchEvent(new MouseEvent('contextmenu', { bubbles: true, cancelable: true, clientX: r.left + r.width * 0.42, clientY: r.top + r.height * 0.42 }));
  return true;
})()`);
await sleep(350);
await capture("context-menu");
await evaluate(`document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true, cancelable: true }))`);
await sleep(150);

// Quick open palette
await evaluate(`document.querySelector('.nav-item[data-view="player"]').click()`);
await sleep(300);
await evaluate(`document.querySelector('#quickOpenBtn').click()`);
await sleep(450);
await evaluate(`(() => { const i = document.querySelector('#quickUrlInput'); i.value = 'https://zh.xhamster.com/videos/example-video'; return true; })()`);
await sleep(250);
await capture("quick-open");
await evaluate(`document.querySelector('#quickCloseBtn').click()`);
await sleep(200);

// Clipboard popup
await evaluate(`document.querySelector('.nav-item[data-view="downloads"]').click()`);
await sleep(450);
await evaluate(`document.querySelector('#simulateCopyBtn').click()`);
await sleep(800);
await capture("clipboard-popup");
await evaluate(`document.querySelector('#clipIgnoreBtn').click()`);

// Series / episode drawer
await evaluate(`document.querySelector('.nav-item[data-view="player"]').click()`);
await sleep(350);
await evaluate(`document.querySelector('#seriesBtn').click()`);
await sleep(450);
await capture("series-drawer");
await evaluate(`document.querySelector('#seriesListsBtn').click()`);
await sleep(450);
await sleep(2600);
await capture("video-lists");

// Detected video list confirmation
await evaluate(`document.querySelector('.nav-item[data-view="downloads"]').click()`);
await sleep(350);
await evaluate(`document.querySelector('#simulateListBtn').click()`);
await sleep(500);
await capture("list-detected");
await evaluate(`document.querySelector('#listCancelBtn').click()`);

// Library (single create entry removed)
await evaluate(`document.querySelector('.nav-item[data-view="library"]').click()`);
await sleep(600);
await capture("library");

// Settings scrolled to clipboard/shortcut card
await evaluate(`document.querySelector('.nav-item[data-view="settings"]').click()`);
await sleep(450);
await evaluate(`document.querySelector('#main').scrollTop = 9999`);
await sleep(3000);
await sleep(350);
await capture("settings-clipboard");

ws.close();

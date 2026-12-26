import { setTimeout as sleep } from "node:timers/promises";

const port = process.argv[2] || "9223";
const base = `http://127.0.0.1:${port}`;

let targets = null;
for (let i = 0; i < 30; i++) {
  try {
    const res = await fetch(`${base}/json`);
    targets = await res.json();
    if (targets.some((t) => t.type === "page")) break;
  } catch (_) {
    // wait for Chrome
  }
  await sleep(250);
}
const page = targets && targets.find((t) => t.type === "page" && t.url.includes("prototype"));
if (!page) throw new Error("No Lumareel page target found");

const ws = new WebSocket(page.webSocketDebuggerUrl);
await new Promise((resolve, reject) => {
  ws.addEventListener("open", resolve, { once: true });
  ws.addEventListener("error", reject, { once: true });
});

let seq = 0;
const pending = new Map();
const errors = [];
ws.addEventListener("message", (event) => {
  const raw = typeof event.data === "string" ? event.data : Buffer.from(event.data).toString("utf8");
  const msg = JSON.parse(raw);
  if (msg.id) {
    const entry = pending.get(msg.id);
    if (!entry) return;
    pending.delete(msg.id);
    if (msg.error) entry.reject(new Error(JSON.stringify(msg.error)));
    else entry.resolve(msg.result);
    return;
  }
  if (msg.method === "Runtime.exceptionThrown") {
    const details = msg.params.exceptionDetails || {};
    errors.push(`EXCEPTION: ${details.text || ""} ${details.exception?.description || ""}`);
  }
  if (msg.method === "Log.entryAdded" && msg.params.entry.level === "error") {
    errors.push(`LOG: ${msg.params.entry.text}`);
  }
  if (msg.method === "Runtime.consoleAPICalled" && msg.params.type === "error") {
    errors.push(`CONSOLE: ${msg.params.args.map((a) => a.value || a.description || "").join(" ")}`);
  }
});

function send(method, params = {}) {
  return new Promise((resolve, reject) => {
    const id = ++seq;
    pending.set(id, { resolve, reject });
    ws.send(JSON.stringify({ id, method, params }));
  });
}

async function evaluate(expression) {
  const result = await send("Runtime.evaluate", { expression, returnByValue: true, awaitPromise: true });
  if (result.exceptionDetails) {
    throw new Error(result.exceptionDetails.exception?.description || result.exceptionDetails.text || "eval failed");
  }
  return result.result?.value;
}

async function click(selector, wait = 130) {
  const ok = await evaluate(`(() => {
    const el = document.querySelector(${JSON.stringify(selector)});
    if (!el) return false;
    el.click();
    return true;
  })()`);
  if (!ok) throw new Error(`Element not found: ${selector}`);
  await sleep(wait);
}

await send("Runtime.enable");
await send("Log.enable");
await sleep(900);

const report = {};

report.initial = await evaluate(`(() => ({
  view: document.querySelector('.view.active')?.dataset.view,
  cues: document.querySelectorAll('#cueList .cue').length,
  activeCue: document.querySelectorAll('#cueList .cue.active').length,
  title: document.querySelector('#headerTitle').textContent,
  time: document.querySelector('#timeCurrent').textContent,
  subtitle: document.querySelector('#subZh').textContent,
}))()`);

// play / pause
await click("#playBtn", 0);
await sleep(1400);
report.playing = await evaluate(`({
  time: document.querySelector('#timeCurrent').textContent,
  icon: document.querySelector('#playIcon use').getAttribute('href'),
  stagePlaying: document.querySelector('#stage').classList.contains('is-playing'),
})`);
await click("#playBtn", 0);

// subtitle modes & CC toggle
await click('#subtitleModeSeg button[data-mode="zh"]', 60);
report.modeZh = await evaluate(`({
  cc: document.querySelector('#ccLabel').textContent,
  enDisplay: document.querySelector('#subEn').style.display,
  zhDisplay: document.querySelector('#subZh').style.display,
})`);
await click("#ccBtn", 60);
report.ccOff = await evaluate(`({
  cc: document.querySelector('#ccLabel').textContent,
  hidden: document.querySelector('#stageSubtitles').classList.contains('is-hidden'),
})`);
await click("#ccBtn", 60);

// cue click
await click('#cueList .cue[data-cue="2"]', 100);
report.cueJump = await evaluate(`({
  time: document.querySelector('#timeCurrent').textContent,
  activeCue: document.querySelector('#cueList .cue.active')?.dataset.cue,
})`);

// timeline hover preview
await evaluate(`(() => {
  const t = document.querySelector('#track');
  const r = t.getBoundingClientRect();
  const x = r.left + r.width * 0.58;
  t.dispatchEvent(new MouseEvent('mouseenter', { clientX: x, bubbles: true }));
  t.dispatchEvent(new MouseEvent('mousemove', { clientX: x, bubbles: true }));
  return true;
})()`);
await sleep(160);
report.trackPreview = await evaluate(`({
  hidden: document.querySelector('#trackPreview').hidden,
  time: document.querySelector('#previewTime').textContent,
  viewBox: document.querySelector('#previewArt').getAttribute('viewBox'),
})`);
await evaluate(`document.querySelector('#track').dispatchEvent(new MouseEvent('mouseleave'))`);

// intro / outro opened from tools; save + X should return to tools
await click("#moreToolsBtn", 120);
await click("#segmentsBtn", 120);
report.segmentsDefault = await evaluate(`({
  hidden: document.querySelector('#segmentsPopover').hidden,
  toolsHidden: document.querySelector('#toolsPopover').hidden,
  intro: [document.querySelector('#segIntroStart').value, document.querySelector('#segIntroEnd').value].join('–'),
  outro: [document.querySelector('#segOutroStart').value, document.querySelector('#segOutroEnd').value].join('–'),
})`);
await evaluate(`(() => {
  document.querySelector('#segIntroEnd').value = '00:20';
  document.querySelector('#saveSegmentsBtn').click();
  return true;
})()`);
await sleep(160);
report.segmentsSaved = await evaluate(`({
  hidden: document.querySelector('#segmentsPopover').hidden,
  toolsHidden: document.querySelector('#toolsPopover').hidden,
  toast: Array.from(document.querySelectorAll('#toastStack .toast')).at(-1)?.textContent.trim(),
  introWidth: document.querySelector('#trackIntroRange').style.width,
})`);
await click("#segmentsBtn", 90);
await click("#segmentsCloseBtn", 130);
report.segmentsCloseReturnsTools = await evaluate(`({
  segmentsHidden: document.querySelector('#segmentsPopover').hidden,
  toolsHidden: document.querySelector('#toolsPopover').hidden,
})`);
await click("#segmentsBtn", 90);
await click("#skipIntroNowBtn", 130);
report.skipIntroNow = await evaluate(`({
  time: document.querySelector('#timeCurrent').textContent,
  hidden: document.querySelector('#segmentsPopover').hidden,
  toolsHidden: document.querySelector('#toolsPopover').hidden,
})`);
await click("#skipBack", 170);
report.autoSkipIntro = await evaluate(`document.querySelector('#timeCurrent').textContent`);

// tools popover: visible A-B bar, bookmark, subtitle delay, shortcuts sheet, context menu
await click("#moreToolsBtn", 130);
report.toolsOpen = await evaluate(`({
  hidden: document.querySelector('#toolsPopover').hidden,
  tools: document.querySelectorAll('#toolsPopover .tool-item').length,
  planRows: document.querySelectorAll('#toolsPopover .tool-row').length,
  expanded: document.querySelector('#moreToolsBtn').getAttribute('aria-expanded'),
})`);
await click("#loopBtn", 140);
report.abBarInitial = await evaluate(`({
  hidden: document.querySelector('#abBar').hidden,
  toolsHidden: document.querySelector('#toolsPopover').hidden,
  stageActive: document.querySelector('#stage').classList.contains('ab-active'),
  aValue: document.querySelector('#abAValue').textContent,
  bValue: document.querySelector('#abBValue').textContent,
  cta: document.querySelector('#abSetBCta').textContent,
  hint: document.querySelector('#abHint').textContent,
  markHidden: document.querySelector('#loopMarkA').hidden,
})`);
await click("#skipForward", 130);
report.abBarReady = await evaluate(`({
  time: document.querySelector('#timeCurrent').textContent,
  cta: document.querySelector('#abSetBCta').textContent,
  bValue: document.querySelector('#abBValue').textContent,
})`);
await click("#abSetBCta", 150);
report.abBarActive = await evaluate(`({
  aValue: document.querySelector('#abAValue').textContent,
  bValue: document.querySelector('#abBValue').textContent,
  active: document.querySelector('#abBar').classList.contains('is-active'),
  hint: document.querySelector('#abHint').textContent,
  markHidden: document.querySelector('#loopMarkB').hidden,
  cta: document.querySelector('#abSetBCta').textContent,
})`);
await click('#cueList .cue[data-cue="0"]', 90);
await click("#playBtn", 0);
await sleep(450);
await click("#playBtn", 0);
report.abLoop = await evaluate(`({ time: document.querySelector('#timeCurrent').textContent, cta: document.querySelector('#abSetBCta').textContent })`);
await click("#abClearBtn", 120);
report.abCleared = await evaluate(`({
  aValue: document.querySelector('#abAValue').textContent,
  bValue: document.querySelector('#abBValue').textContent,
  cta: document.querySelector('#abSetBCta').textContent,
  markHidden: document.querySelector('#loopMarkA').hidden,
})`);
await click("#abCloseBtn", 110);
report.abClosed = await evaluate(`({
  hidden: document.querySelector('#abBar').hidden,
  stageActive: document.querySelector('#stage').classList.contains('ab-active'),
})`);
await click("#moreToolsBtn", 130);
await click("#bookmarkBtn", 100);
report.bookmark = await evaluate(`document.querySelector('#bookmarkSub').textContent`);
await click("#delayPlus", 70);
await click("#delayPlus", 70);
report.delay = await evaluate(`document.querySelector('#subDelayValue').textContent`);
await click(".tool-row", 100);
report.planRowToast = await evaluate(`Array.from(document.querySelectorAll('#toastStack .toast')).at(-1)?.textContent.trim()`);
await click("#shortcutsOpenBtn", 140);
report.shortcuts = await evaluate(`({
  hidden: document.querySelector('#shortcutsOverlay').hidden,
  rows: document.querySelectorAll('#shortcutsGrid .shortcut-row, #shortcutsOverlay .shortcut-row').length,
})`);
await click("#shortcutsCloseBtn", 90);
await evaluate(`document.dispatchEvent(new KeyboardEvent('keydown', { key: '?', bubbles: true, cancelable: true }))`);
await sleep(150);
report.shortcutsByKey = await evaluate(`document.querySelector('#shortcutsOverlay').hidden`);
await click("#shortcutsCloseBtn", 90);
await evaluate(`(() => {
  const s = document.querySelector('#stage');
  const r = s.getBoundingClientRect();
  s.dispatchEvent(new MouseEvent('contextmenu', { bubbles: true, cancelable: true, clientX: r.left + r.width * 0.4, clientY: r.top + r.height * 0.4 }));
  return true;
})()`);
await sleep(160);
report.contextMenu = await evaluate(`({
  hidden: document.querySelector('#contextMenu').hidden,
  items: document.querySelectorAll('#contextMenu .ctx-item').length,
})`);
await evaluate(`document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true, cancelable: true }))`);
await sleep(100);
report.contextMenuClosed = await evaluate(`document.querySelector('#contextMenu').hidden`);

// screenshot & recording (demo)
await click("#screenshotBtn", 90);
report.screenshotToast = await evaluate(`Array.from(document.querySelectorAll('#toastStack .toast')).at(-1)?.textContent.trim()`);
await click("#recordBtn", 1100);
report.recording = await evaluate(`({
  indicator: !document.querySelector('#recIndicator').hidden,
  active: document.querySelector('#recordBtn').classList.contains('is-recording'),
  time: document.querySelector('#recTime').textContent,
})`);
await click("#recordBtn", 200);
report.recorded = await evaluate(`({
  indicator: document.querySelector('#recIndicator').hidden,
  toast: Array.from(document.querySelectorAll('#toastStack .toast')).at(-1)?.textContent.trim(),
})`);

// downloads
await click('.nav-item[data-view="downloads"]');
report.downloadsView = await evaluate(`({
  title: document.querySelector('#headerTitle').textContent,
  count: document.querySelectorAll('#downloadList .dl-item').length,
})`);
await click("#sampleUrlBtn", 60);
report.sampleUrl = await evaluate(`document.querySelector('#urlInput').value`);
await click("#downloadUrlBtn", 200);
report.afterAdd = await evaluate(`({
  count: document.querySelectorAll('#downloadList .dl-item').length,
  firstTitle: document.querySelector('#downloadList .dl-title')?.textContent,
  header: document.querySelector('#headerTitle').textContent,
})`);

// simulated clipboard detection popup
await click("#simulateCopyBtn", 450);
report.clipboardPopup = await evaluate(`({
  hidden: document.querySelector('#clipToast').hidden,
  url: document.querySelector('#clipUrl').textContent,
})`);
await click("#clipIgnoreBtn", 100);
report.clipboardIgnored = await evaluate(`document.querySelector('#clipToast').hidden`);

// global quick-open shortcut
await evaluate(`document.dispatchEvent(new KeyboardEvent('keydown', {
  key: ' ', code: 'Space', ctrlKey: true, shiftKey: true, bubbles: true, cancelable: true
}))`);
await sleep(180);
report.quickOpen = await evaluate(`({
  hidden: document.querySelector('#quickOverlay').hidden,
  active: document.activeElement?.id,
  hint: document.querySelector('#quickHint').textContent,
})`);
await evaluate(`(() => {
  document.querySelector('#quickUrlInput').value = 'https://example.com/watch/quick-test';
  document.querySelector('#quickPlayBtn').click();
  return true;
})()`);
await sleep(220);
report.quickPlay = await evaluate(`({
  overlayHidden: document.querySelector('#quickOverlay').hidden,
  view: document.querySelector('.view.active')?.dataset.view,
  time: document.querySelector('#timeCurrent').textContent,
})`);

// series drawer
await click("#seriesBtn", 220);
report.seriesDrawer = await evaluate(`({
  hidden: document.querySelector('#seriesDrawerWrap').hidden,
  rows: document.querySelectorAll('#episodeList .episode-row').length,
  active: document.querySelector('#episodeList .episode-row.is-current .episode-name')?.textContent,
  label: document.querySelector('#seriesBtnLabel').textContent,
})`);
await click('#episodeList .episode-row[data-ep="4"]', 150);
report.seriesSwitch = await evaluate(`({
  label: document.querySelector('#seriesBtnLabel').textContent,
  active: document.querySelector('#episodeList .episode-row.is-current .episode-name')?.textContent,
})`);
await click("#seriesListsBtn", 180);
report.seriesToList = await evaluate(`({
  drawerHidden: document.querySelector('#seriesDrawerWrap').hidden,
  view: document.querySelector('.view.active')?.dataset.view,
  title: document.querySelector('#headerTitle').textContent,
})`);

// detected video list confirmation
await click('.nav-item[data-view="downloads"]');
await click("#simulateListBtn", 260);
report.detectedList = await evaluate(`({
  hidden: document.querySelector('#listOverlay').hidden,
  rows: document.querySelectorAll('#listPreview .list-preview-row').length,
  confirmLabel: document.querySelector('#listConfirmLabel').textContent,
})`);
await click("#listConfirmBtn", 220);
report.detectedListConfirmed = await evaluate(`({
  hidden: document.querySelector('#listOverlay').hidden,
  view: document.querySelector('.view.active')?.dataset.view,
})`);

// studio
await click('.nav-item[data-view="studio"]');
await click('[data-provider-group="asr"] .provider-tab[data-provider="cloud"]', 60);
report.asrCloud = await evaluate(`({
  detail: document.querySelector('#asrDetail').textContent,
  active: document.querySelector('[data-provider-group="asr"] .provider-tab.active')?.textContent,
})`);
await click("#startSubtitlesBtn", 200);
report.afterStudioJob = await evaluate(`({
  jobs: document.querySelectorAll('#studioJobs .job').length,
  first: document.querySelector('#studioJobs .job-title')?.textContent,
  header: document.querySelector('#headerTitle').textContent,
})`);

// settings
await click('.nav-item[data-view="settings"]');
report.settingsBefore = await evaluate(`document.querySelector('#view-settings .switch').getAttribute('aria-checked')`);
await click('#view-settings .switch', 80);
report.settingsAfter = await evaluate(`document.querySelector('#view-settings .switch').getAttribute('aria-checked')`);
await click('[data-step="1"]', 80);
report.threads = await evaluate(`document.querySelector('#threadCount').textContent`);

// library nav
await click('.nav-item[data-view="library"]');
report.library = await evaluate(`({
  view: document.querySelector('.view.active')?.dataset.view,
  title: document.querySelector('#headerTitle').textContent,
  cards: document.querySelectorAll('#view-library .media-card').length,
})`);

// video lists nav
await click('.nav-item[data-view="lists"]');
report.listsView = await evaluate(`({
  view: document.querySelector('.view.active')?.dataset.view,
  title: document.querySelector('#headerTitle').textContent,
  cards: document.querySelectorAll('#view-lists .list-card').length,
  hasNewCard: !!document.querySelector('#view-lists .list-card-new'),
  createButtons: Array.from(document.querySelectorAll('#view-lists button')).filter((b) => /新建视频列表|导入列表/.test(b.textContent)).length,
  headerActions: [document.querySelector('#secondaryLabel').textContent, document.querySelector('#primaryLabel').textContent],
  listsBadge: document.querySelector('#listsBadge').textContent,
})`);

// minimal / borderless mode
await click('.nav-item[data-view="player"]');
await click('#enterMinimalBtn', 200);
report.minimalEnter = await evaluate(`({
  minimal: document.querySelector('#appWindow').classList.contains('minimal'),
  titlebar: getComputedStyle(document.querySelector('.titlebar')).display,
  sidebar: getComputedStyle(document.querySelector('.sidebar')).display,
  hud: getComputedStyle(document.querySelector('#minimalHud')).display,
  controlsHidden: document.querySelector('#appWindow').classList.contains('controls-hidden'),
})`);
await click('#exitMinimalBtn', 150);
report.minimalExit = await evaluate(`({
  minimal: document.querySelector('#appWindow').classList.contains('minimal'),
  titlebar: getComputedStyle(document.querySelector('.titlebar')).display,
  sidebar: getComputedStyle(document.querySelector('.sidebar')).display,
})`);

report.errors = errors;
console.log(JSON.stringify(report, null, 2));
ws.close();

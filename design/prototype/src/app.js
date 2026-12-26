/* Lumareel — prototype interactions. All data is mock data. */
(function () {
  "use strict";

  const $ = (sel, root = document) => root.querySelector(sel);
  const $$ = (sel, root = document) => Array.from(root.querySelectorAll(sel));
  const esc = (value) => String(value ?? "").replace(/[&<>"']/g, (ch) => ({
    "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;"
  }[ch]));

  /* -----------------------------------------------------------------------
     Player state
     ----------------------------------------------------------------------- */

  const state = {
    view: "player",
    currentTime: 84,
    duration: 253,
    playing: false,
    playbackSpeed: 1,
    mode: "bilingual",
    lastMode: "bilingual",
    ccEnabled: true,
    activeCue: null,
    timer: null,
    minimal: false,
    introStart: 0,
    introEnd: 18,
    outroStart: 235,
    outroEnd: 253,
    skipIntro: true,
    skipOutro: true,
    loopA: null,
    loopB: null,
    bookmarks: [],
    subtitleOffset: 0,
  };

  const cues = [
    { start: 82, end: 86, en: "Some journeys begin before you leave.", zh: "有些旅程，在出发之前就已开始。" },
    { start: 87.5, end: 91.5, en: "The wind comes from the north, carrying pine and snow.", zh: "风从北方来，带着松木和雪的气息。" },
    { start: 92.3, end: 96.5, en: "We leave the city behind and give the road to the headlights.", zh: "我们把城市留在身后，把路交给车灯。" },
    { start: 97.5, end: 101.6, en: "The road remembers everyone who leaves.", zh: "这条路记得每一个离开的人。" },
    { start: 102.4, end: 106.8, en: "We didn't come here to disappear.", zh: "我们来这里，不是为了消失。" },
    { start: 107.4, end: 111.9, en: "Just long enough to hear ourselves again.", zh: "只是为了再一次听见自己。" },
    { start: 112.5, end: 117.4, en: "Then the north will show us the way.", zh: "然后，北方会为我们指路。" },
  ];

  const pad2 = (n) => String(n).padStart(2, "0");
  const fmt = (seconds) => {
    const safe = Math.max(0, Math.floor(seconds));
    return `${pad2(Math.floor(safe / 60))}:${pad2(safe % 60)}`;
  };

  function cueIndexAt(time) {
    return cues.findIndex((cue) => time >= cue.start && time < cue.end);
  }

  function renderCues() {
    const list = $("#cueList");
    list.innerHTML = cues.map((cue, index) => `
      <button class="cue" type="button" data-cue="${index}" title="跳到这句话">
        <span class="cue-time">${fmt(cue.start)}</span>
        <span class="cue-body">
          <span class="cue-zh">${esc(cue.zh)}</span>
          <span class="cue-en">${esc(cue.en)}</span>
        </span>
        <span class="cue-dot"></span>
      </button>
    `).join("");
  }

  function updateSubtitleUI(index) {
    const subtitles = $("#stageSubtitles");
    const cue = index >= 0 ? cues[index] : null;
    const visible = !!cue && state.ccEnabled;
    subtitles.classList.toggle("is-hidden", !visible);
    subtitles.setAttribute("aria-hidden", String(!visible));

    if (cue) {
      $("#subZh").textContent = cue.zh;
      $("#subEn").textContent = cue.en;
    }

    $("#subZh").style.display = state.mode === "en" ? "none" : "";
    $("#subEn").style.display = state.mode === "zh" ? "none" : "";

    $$("#subtitleModeSeg button").forEach((btn) => {
      btn.classList.toggle("active", state.ccEnabled && btn.dataset.mode === state.mode);
      btn.setAttribute("aria-pressed", String(state.ccEnabled && btn.dataset.mode === state.mode));
    });

    const label = !state.ccEnabled
      ? "字幕关"
      : state.mode === "bilingual" ? "双语" : state.mode === "zh" ? "译文" : "原文";
    $("#ccLabel").textContent = label;
    $("#ccBtn").classList.toggle("cc-on", state.ccEnabled);

    if (index !== state.activeCue) {
      state.activeCue = index;
      $$("#cueList .cue").forEach((row) => row.classList.toggle("active", Number(row.dataset.cue) === index));
      if (index >= 0) {
        const active = $(`#cueList .cue[data-cue="${index}"]`);
        if (active) active.scrollIntoView({ block: "nearest", behavior: "smooth" });
      }
    }
  }

  function updatePlayer() {
    const percent = Math.max(0, Math.min(100, (state.currentTime / state.duration) * 100));
    const index = cueIndexAt(state.currentTime);

    $("#timeCurrent").textContent = fmt(state.currentTime);
    $("#timeTotal").textContent = fmt(state.duration);
    $("#trackProgress").style.width = `${percent}%`;
    $("#trackThumb").style.left = `${percent}%`;
    $("#track").setAttribute("aria-valuenow", String(Math.round(state.currentTime)));
    $("#track").setAttribute("aria-valuetext", `${fmt(state.currentTime)} / ${fmt(state.duration)}`);

    updateSubtitleUI(index);
    renderAbBar();
  }

  function setPlaying(next) {
    if (state.playing === next) return;
    if (next && state.currentTime >= state.duration) state.currentTime = 0;
    state.playing = next;
    $("#playIcon use").setAttribute("href", next ? "#i-pause" : "#i-play");
    $("#playBtn").setAttribute("aria-label", next ? "暂停" : "播放");
    $("#stage").classList.toggle("is-playing", next);

    if (state.timer) {
      clearInterval(state.timer);
      state.timer = null;
    }
    if (next) {
      state.timer = setInterval(() => {
        state.currentTime = Math.min(state.duration, state.currentTime + 0.25 * state.playbackSpeed);
        applySegmentSkips();
        if (state.loopA !== null && state.loopB !== null && state.currentTime >= state.loopB) {
          state.currentTime = state.loopA;
        }
        if (state.currentTime >= state.duration) {
          setPlaying(false);
        }
        updatePlayer();
      }, 250);
    }
  }

  function togglePlayback() {
    setPlaying(!state.playing);
  }

  function seekBy(delta) {
    seekTo(state.currentTime + delta);
  }

  function setSubtitleMode(mode) {
    if (!["bilingual", "zh", "en"].includes(mode)) return;
    state.mode = mode;
    state.lastMode = mode;
    state.ccEnabled = true;
    updatePlayer();
  }

  function toggleCaptions() {
    if (state.ccEnabled) {
      state.lastMode = state.mode;
      state.ccEnabled = false;
    } else {
      state.ccEnabled = true;
      state.mode = state.lastMode || "bilingual";
    }
    updatePlayer();
  }

  function cycleSpeed() {
    const speeds = [0.75, 1, 1.25, 1.5, 2];
    const index = speeds.indexOf(state.playbackSpeed);
    state.playbackSpeed = speeds[(index + 1) % speeds.length];
    $("#speedBtn").textContent = `${state.playbackSpeed.toFixed(state.playbackSpeed % 1 === 0 ? 1 : 2).replace(/0$/, "")}×`;
    showToast(`播放速度：${state.playbackSpeed}×`, "i-clock");
  }

  /* -----------------------------------------------------------------------
     Intro / outro, timeline preview, screenshot & recording
     ----------------------------------------------------------------------- */

  function parseTimeValue(raw) {
    const text = String(raw || "").trim().replace(/：/g, ":").replace(/，/g, ":");
    if (!text) return NaN;
    if (text.includes(":")) {
      const parts = text.split(":").map((part) => Number(part));
      if (parts.some((n) => !Number.isFinite(n) || n < 0)) return NaN;
      if (parts.length === 2) return parts[0] * 60 + parts[1];
      if (parts.length === 3) return parts[0] * 3600 + parts[1] * 60 + parts[2];
      return NaN;
    }
    return Number(text);
  }

  function setSwitchState(el, on) {
    if (!el) return;
    el.classList.toggle("is-on", on);
    el.setAttribute("aria-checked", String(on));
  }

  function applySegmentSkips(showNotice = true) {
    const skipIntroEl = $("#segSkipIntro");
    const skipOutroEl = $("#segSkipOutro");
    if (skipIntroEl) state.skipIntro = skipIntroEl.classList.contains("is-on");
    if (skipOutroEl) state.skipOutro = skipOutroEl.classList.contains("is-on");

    // An explicit A-B loop takes precedence over auto intro/outro skipping.
    // Without this guard, a loop whose B point crosses the outro can stop playback
    // in the middle of the loop because the outro skip pauses the player.
    if (state.loopA !== null && state.loopB !== null) return;

    if (state.skipIntro && state.introEnd > state.introStart && state.currentTime >= state.introStart && state.currentTime < state.introEnd) {
      state.currentTime = state.introEnd;
      if (showNotice) showToast(`已跳过片头 · ${fmt(state.introStart)} → ${fmt(state.introEnd)}`, "i-skip-forward");
    }
    if (state.skipOutro && state.outroEnd > state.outroStart && state.currentTime >= state.outroStart && state.currentTime < state.outroEnd) {
      state.currentTime = Math.min(state.outroEnd, state.duration);
      if (state.currentTime >= state.duration) setPlaying(false);
      if (showNotice) showToast(`已跳过片尾 · ${fmt(state.outroStart)} → ${fmt(state.outroEnd)}`, "i-skip-forward");
    }
  }

  function seekTo(time) {
    state.currentTime = Math.max(0, Math.min(state.duration, time));
    applySegmentSkips();
    updatePlayer();
  }

  function updateSegmentMarkers() {
    const ranges = [
      { el: $("#trackIntroRange"), start: state.introStart, end: state.introEnd },
      { el: $("#trackOutroRange"), start: state.outroStart, end: state.outroEnd },
    ];
    for (const range of ranges) {
      if (!range.el) continue;
      const valid = Number.isFinite(range.start) && Number.isFinite(range.end) && range.end > range.start && range.start >= 0 && range.end <= state.duration;
      range.el.hidden = !valid;
      if (valid) {
        range.el.style.left = `${(range.start / state.duration) * 100}%`;
        range.el.style.width = `${((range.end - range.start) / state.duration) * 100}%`;
        range.el.title = `${range.el.dataset.label} ${fmt(range.start)}–${fmt(range.end)}`;
      }
    }
    const button = $("#segmentsBtn");
    if (button) {
      button.classList.toggle("is-on", (state.skipIntro && state.introEnd > state.introStart) || (state.skipOutro && state.outroEnd > state.outroStart));
    }
  }

  function renderSegmentsPanel() {
    if ($("#segIntroStart")) $("#segIntroStart").value = fmt(state.introStart);
    if ($("#segIntroEnd")) $("#segIntroEnd").value = fmt(state.introEnd);
    if ($("#segOutroStart")) $("#segOutroStart").value = fmt(state.outroStart);
    if ($("#segOutroEnd")) $("#segOutroEnd").value = fmt(state.outroEnd);
    setSwitchState($("#segSkipIntro"), state.skipIntro);
    setSwitchState($("#segSkipOutro"), state.skipOutro);
    updateSegmentMarkers();
  }

  let segmentsReturnToTools = false;

  function openSegments() {
    hideTrackPreview();
    closeTools();
    renderSegmentsPanel();
    closeQuickOpen();
    hideClipToast();
    $("#segmentsPopover").hidden = false;
  }

  function closeSegments(restoreTools = true) {
    $("#segmentsPopover").hidden = true;
    const shouldRestore = restoreTools && segmentsReturnToTools;
    segmentsReturnToTools = false;
    if (shouldRestore) openTools();
  }

  function saveSegments() {
    const introStart = parseTimeValue($("#segIntroStart")?.value);
    const introEnd = parseTimeValue($("#segIntroEnd")?.value);
    const outroStart = parseTimeValue($("#segOutroStart")?.value);
    const outroEnd = parseTimeValue($("#segOutroEnd")?.value);

    if (![introStart, introEnd, outroStart, outroEnd].every(Number.isFinite)) {
      showToast("时间格式请使用 mm:ss，例如 00:18", "i-clock");
      return;
    }
    if (introStart < 0 || introEnd > state.duration || introEnd <= introStart || outroEnd > state.duration || outroEnd <= outroStart) {
      showToast("请检查时间范围：开始必须早于结束，且不超过视频时长", "i-clock");
      return;
    }
    if (introEnd > outroStart) {
      showToast("片头结束不能晚于片尾开始", "i-clock");
      return;
    }

    state.introStart = introStart;
    state.introEnd = introEnd;
    state.outroStart = outroStart;
    state.outroEnd = outroEnd;
    state.skipIntro = $("#segSkipIntro")?.classList.contains("is-on") ?? true;
    state.skipOutro = $("#segSkipOutro")?.classList.contains("is-on") ?? true;
    updateSegmentMarkers();
    renderSegmentsPanel();
    renderToolsState();
    applySegmentSkips(false);
    updatePlayer();
    closeSegments();
    const scope = $("#segApplySeries")?.checked ? " · 已应用到整部剧集" : "";
    showToast(`片头片尾已保存${scope}（演示）`, "i-check");
  }

  function skipIntroNow() {
    if (state.introEnd > state.introStart && state.introEnd <= state.duration) {
      state.currentTime = state.introEnd;
      updatePlayer();
      closeSegments();
      showToast(`已跳过片头 → ${fmt(state.introEnd)}`, "i-skip-forward");
    } else {
      showToast("片头时间还没设置好", "i-clock");
    }
  }

  function skipOutroNow() {
    if (state.outroEnd > state.outroStart && state.outroStart < state.duration) {
      state.currentTime = Math.min(state.outroEnd, state.duration);
      if (state.currentTime >= state.duration) setPlaying(false);
      updatePlayer();
      closeSegments();
      showToast(`已跳过片尾 → ${fmt(state.currentTime)}`, "i-skip-forward");
    } else {
      showToast("片尾时间还没设置好", "i-clock");
    }
  }

  /* Timeline hover preview */
  function updatePreviewFrame(time) {
    const art = $("#previewArt");
    if (!art) return;
    const ratio = Math.max(0, Math.min(1, time / state.duration));
    const zoom = 1.08 + 0.1 * Math.sin(ratio * Math.PI);
    const width = 1600 / zoom;
    const height = 720 / zoom;
    const x = (1600 - width) * (0.28 + 0.44 * ratio);
    const y = (720 - height) * 0.7;
    art.setAttribute("viewBox", `${x.toFixed(1)} ${y.toFixed(1)} ${width.toFixed(1)} ${height.toFixed(1)}`);
  }

  function showTrackPreview(clientX) {
    const track = $("#track");
    const preview = $("#trackPreview");
    if (!track || !preview) return;
    const rect = track.getBoundingClientRect();
    if (!rect.width) return;
    const ratio = Math.max(0, Math.min(1, (clientX - rect.left) / rect.width));
    const time = ratio * state.duration;
    preview.hidden = false;
    const half = (preview.offsetWidth || 184) / 2;
    const left = rect.width <= half * 2 ? rect.width / 2 : Math.max(half, Math.min(rect.width - half, ratio * rect.width));
    preview.style.left = `${left}px`;
    $("#previewTime").textContent = fmt(time);
    updatePreviewFrame(time);
  }

  function hideTrackPreview() {
    const preview = $("#trackPreview");
    if (preview) preview.hidden = true;
  }

  /* Screenshot & screen recording (demo only) */
  let recording = false;
  let recordTimer = null;
  let recordSeconds = 0;

  function takeScreenshot() {
    const stage = $("#stage");
    if (!stage) return;
    closeTools();
    hideContextMenu();
    stage.classList.remove("is-flashing");
    void stage.offsetWidth;
    stage.classList.add("is-flashing");
    setTimeout(() => stage.classList.remove("is-flashing"), 320);
    const stamp = fmt(state.currentTime).replace(":", "-");
    showToast(`截图已保存：screenshots/Northbound_${stamp}.png（演示）`, "i-camera");
  }

  function startRecording() {
    recording = true;
    recordSeconds = 0;
    closeTools();
    hideContextMenu();
    $("#recordBtn").classList.add("is-recording");
    $("#recordBtn").title = "停止录制 · R";
    $("#recordBtn").setAttribute("aria-label", "停止录屏");
    $("#recIndicator").hidden = false;
    $("#recTime").textContent = "00:00";
    if (recordTimer) clearInterval(recordTimer);
    recordTimer = setInterval(() => {
      recordSeconds += 1;
      if ($("#recTime")) $("#recTime").textContent = fmt(recordSeconds);
      renderToolsState();
    }, 1000);
    showToast("开始录屏（演示）· 按 R 或再次点击停止", "i-record");
    renderToolsState();
  }

  function stopRecording() {
    if (!recording) return;
    recording = false;
    if (recordTimer) {
      clearInterval(recordTimer);
      recordTimer = null;
    }
    $("#recordBtn").classList.remove("is-recording");
    $("#recordBtn").title = "录制片段 · R";
    $("#recordBtn").setAttribute("aria-label", "录屏");
    $("#recIndicator").hidden = true;
    const stamp = `${pad2(Math.floor(recordSeconds / 60))}-${pad2(recordSeconds % 60)}`;
    showToast(`录屏已保存：recordings/Northbound_${stamp}.mp4（演示）`, "i-check");
    renderToolsState();
  }

  function toggleRecording() {
    if (recording) stopRecording();
    else startRecording();
  }

  /* -----------------------------------------------------------------------
     More tools popover, shortcuts sheet, context menu, loop & bookmarks
     ----------------------------------------------------------------------- */

  function openTools() {
    hideTrackPreview();
    closeSegments(false);
    closeQuickOpen();
    hideClipToast();
    hideContextMenu();
    renderToolsState();
    $("#toolsPopover").hidden = false;
    $("#moreToolsBtn")?.setAttribute("aria-expanded", "true");
  }

  function closeTools() {
    const popover = $("#toolsPopover");
    if (popover) popover.hidden = true;
    $("#moreToolsBtn")?.setAttribute("aria-expanded", "false");
  }

  function renderToolsState() {
    const segmentsSub = $("#segmentsSub");
    if (segmentsSub) {
      const labels = [];
      if (state.skipIntro) labels.push("片头");
      if (state.skipOutro) labels.push("片尾");
      segmentsSub.textContent = labels.length ? `自动跳过${labels.join("、")}` : "未开启自动跳过";
    }

    const loopSub = $("#loopBtnSub");
    if (loopSub) {
      loopSub.textContent = state.loopA === null
        ? "未设置"
        : state.loopB === null
          ? `A ${fmt(state.loopA)} · 等 B`
          : `${fmt(state.loopA)} → ${fmt(state.loopB)}`;
    }
    $("#loopBtn")?.classList.toggle("is-on", state.loopA !== null);

    const bookmarkSub = $("#bookmarkSub");
    if (bookmarkSub) bookmarkSub.textContent = state.bookmarks.length ? `${state.bookmarks.length} 个书签` : "当前时间点";

    const delayValue = $("#subDelayValue");
    if (delayValue) delayValue.textContent = `${state.subtitleOffset > 0 ? "+" : ""}${state.subtitleOffset.toFixed(1)} 秒`;

    const recordSub = $("#recordSub");
    if (recordSub) recordSub.textContent = recording ? `录制中 ${fmt(recordSeconds)}` : "开始录制";
    $("#recordBtn")?.classList.toggle("is-recording", recording);

    updateLoopMarkers();
  }

  function updateLoopMarkers() {
    const markA = $("#loopMarkA");
    const markB = $("#loopMarkB");
    if (markA) {
      markA.hidden = state.loopA === null;
      if (state.loopA !== null) {
        markA.style.left = `${(state.loopA / state.duration) * 100}%`;
        markA.title = `A 点 ${fmt(state.loopA)}`;
      }
    }
    if (markB) {
      markB.hidden = state.loopB === null;
      if (state.loopB !== null) {
        markB.style.left = `${(state.loopB / state.duration) * 100}%`;
        markB.title = `B 点 ${fmt(state.loopB)}`;
      }
    }
  }

  function openAbBar() {
    if (state.loopA === null) state.loopA = state.currentTime;
    closeTools();
    hideContextMenu();
    hideTrackPreview();
    $("#stage").classList.add("ab-active");
    $("#abBar").hidden = false;
    renderAbBar();
    renderToolsState();
    updateLoopMarkers();
  }

  function closeAbBar() {
    $("#abBar").hidden = true;
    $("#stage").classList.remove("ab-active");
  }

  function renderAbBar() {
    const bar = $("#abBar");
    if (!bar) return;
    const aValue = $("#abAValue");
    const bValue = $("#abBValue");
    const hint = $("#abHint");
    const cta = $("#abSetBCta");
    if (aValue) aValue.textContent = state.loopA === null ? "--:--" : fmt(state.loopA);
    if (bValue) bValue.textContent = state.loopB === null ? "未设置" : fmt(state.loopB);
    bar.classList.toggle("is-active", state.loopA !== null && state.loopB !== null);

    if (state.loopA === null) {
      if (hint) hint.textContent = "先播放到起点，再点「设 A 点」把它记为循环起点";
      if (cta) cta.textContent = "设 A 点";
      return;
    }
    if (state.loopB === null) {
      if (hint) hint.textContent = `已设 A 点 ${fmt(state.loopA)} · 播放或拖动到结束位置，再点右边「设 B 点」`;
      if (cta) cta.textContent = `设 B 点（当前 ${fmt(state.currentTime)}）`;
      return;
    }
    if (hint) hint.textContent = `循环中 ${fmt(state.loopA)} → ${fmt(state.loopB)} · 播到 B 点会自动回到 A，可随时重设`;
    if (cta) cta.textContent = `重设 B 点（当前 ${fmt(state.currentTime)}）`;
  }

  function setLoopPoint(point) {
    if (point === "A") {
      state.loopA = state.currentTime;
      if (state.loopB !== null && state.loopB <= state.loopA + 0.4) state.loopB = null;
      showToast(`A 点已设为 ${fmt(state.loopA)}${state.loopB === null ? " · 接着点「设 B 点」" : ""}`, "i-loop");
    } else if (state.loopA === null) {
      state.loopA = state.currentTime;
      showToast(`已先设 A 点 ${fmt(state.loopA)} · 再点一次设 B 点`, "i-loop");
    } else if (state.currentTime <= state.loopA + 0.4) {
      showToast(`B 点需要晚于 A 点（A = ${fmt(state.loopA)}），请先播放或向后拖动`, "i-loop");
      renderAbBar();
      return;
    } else {
      state.loopB = state.currentTime;
      showToast(`A-B 循环已开启：${fmt(state.loopA)} → ${fmt(state.loopB)}`, "i-loop");
    }
    renderAbBar();
    renderToolsState();
    updateLoopMarkers();
  }

  function clearLoop() {
    state.loopA = null;
    state.loopB = null;
    renderAbBar();
    renderToolsState();
    updateLoopMarkers();
    showToast("已清除 A-B 循环", "i-loop");
  }

  function handleLoop() {
    openAbBar();
    if (state.loopB === null) {
      showToast(`A 点已设为 ${fmt(state.loopA)} · 在进度条上方点「设 B 点」`, "i-loop");
    }
  }

  function addBookmark() {
    const bookmark = { time: state.currentTime, label: fmt(state.currentTime) };
    state.bookmarks.push(bookmark);
    renderToolsState();
    showToast(`已添加书签 ${bookmark.label} · 共 ${state.bookmarks.length} 个（演示）`, "i-bookmark");
  }

  function adjustSubtitleDelay(delta) {
    state.subtitleOffset = Math.round((state.subtitleOffset + delta) * 10) / 10;
    renderToolsState();
    const sign = state.subtitleOffset > 0 ? "+" : "";
    showToast(`字幕延迟 ${sign}${state.subtitleOffset.toFixed(1)} 秒（演示）`, "i-clock");
  }

  function openShortcuts() {
    closeTools();
    closeSegments(false);
    hideContextMenu();
    hideTrackPreview();
    hideClipToast();
    $("#shortcutsOverlay").hidden = false;
  }

  function closeShortcuts() {
    const overlay = $("#shortcutsOverlay");
    if (overlay) overlay.hidden = true;
  }

  function hideContextMenu() {
    const menu = $("#contextMenu");
    if (menu) menu.hidden = true;
  }

  function showContextMenu(x, y) {
    const menu = $("#contextMenu");
    if (!menu) return;
    const playLabel = state.playing ? "暂停" : "播放";
    const recordLabel = recording ? "停止录屏" : "录屏";
    const items = [
      { id: "playBtn", icon: state.playing ? "i-pause" : "i-play", label: playLabel, kbd: "Space" },
      { id: "screenshotBtn", icon: "i-camera", label: "截图", kbd: "S" },
      { id: "recordBtn", icon: "i-record", label: recordLabel, kbd: "R" },
      { sep: true },
      { id: "segmentsBtn", icon: "i-scissors", label: "片头片尾设置" },
      { id: "loopBtn", icon: "i-loop", label: "A-B 循环" },
      { id: "bookmarkBtn", icon: "i-bookmark", label: "添加书签" },
      { sep: true },
      { id: "seriesBtn", icon: "i-library", label: "剧集列表", kbd: "L" },
      { action: "minimal", icon: "i-fullscreen", label: "极简模式", kbd: "B" },
      { action: "shortcuts", icon: "i-sliders", label: "快捷键一览", kbd: "?" },
    ];
    menu.innerHTML = items.map((item) => item.sep
      ? `<div class="ctx-sep" role="separator"></div>`
      : `<button class="ctx-item" type="button" role="menuitem" ${item.id ? `data-ctx-id="${item.id}"` : `data-ctx-action="${item.action}"`}><svg class="ic"><use href="#${item.icon}"/></svg><span>${esc(item.label)}</span>${item.kbd ? `<span class="ctx-kbd">${esc(item.kbd)}</span>` : ""}</button>`
    ).join("");
    menu.hidden = false;
    const rect = menu.getBoundingClientRect();
    const left = Math.max(8, Math.min(x, window.innerWidth - rect.width - 8));
    const top = Math.max(8, Math.min(y, window.innerHeight - rect.height - 8));
    menu.style.left = `${left}px`;
    menu.style.top = `${top}px`;
  }

  function openPlanTool(plan) {
    showToast(`${plan} · 已列入后续版本（演示）`, "i-sparkles");
  }

  /* -----------------------------------------------------------------------
     Minimal / borderless playback
     ----------------------------------------------------------------------- */

  let minimalIdleTimer = null;

  function revealMinimalControls() {
    const app = $("#appWindow");
    app.classList.remove("controls-hidden");
    if (minimalIdleTimer) clearTimeout(minimalIdleTimer);
    if (state.minimal) {
      minimalIdleTimer = setTimeout(() => {
        if (state.minimal) app.classList.add("controls-hidden");
      }, 3200);
    }
  }

  function setMinimal(on) {
    const app = $("#appWindow");
    if (on === state.minimal) {
      if (on) revealMinimalControls();
      return;
    }

    if (on) {
      if (state.view !== "player") showView("player", { silent: true });
      closeSegments(false);
      closeTools();
      closeShortcuts();
      hideContextMenu();
      closeListModal();
      closeSeriesDrawer();
      hideTrackPreview();
      state.minimal = true;
      app.classList.add("minimal");
      $("#enterMinimalBtn")?.setAttribute("aria-pressed", "true");
      revealMinimalControls();
    } else {
      state.minimal = false;
      app.classList.remove("minimal", "controls-hidden");
      if (minimalIdleTimer) {
        clearTimeout(minimalIdleTimer);
        minimalIdleTimer = null;
      }
      $("#enterMinimalBtn")?.setAttribute("aria-pressed", "false");
    }
  }

  /* -----------------------------------------------------------------------
     Navigation / header
     ----------------------------------------------------------------------- */

  function focusUrlInput() {
    showView("downloads");
    setTimeout(() => {
      const input = $("#urlInput");
      input.focus();
      input.select();
    }, 80);
  }

  function openSubtitlePicker() {
    const input = $("#hiddenSubtitleInput");
    if (input) input.click();
  }

  const viewMeta = {
    player: {
      eyebrow: "Now Playing",
      title: "正在播放",
      desc: "Northbound · 第 3/12 集 · 双语字幕已就绪",
      secondary: { label: "导入字幕", icon: "i-upload", action: openSubtitlePicker },
      primary: { label: "添加视频", icon: "i-plus", action: focusUrlInput },
    },
    library: {
      eyebrow: "Library",
      title: "媒体库",
      desc: "4 部作品 · 2 个字幕已就绪 · 视频列表会自动保存",
      secondary: { label: "扫描文件夹", icon: "i-folder", action: () => showToast("已扫描当前文件夹：4 部作品已加入媒体库（演示）", "i-folder") },
      primary: { label: "添加视频", icon: "i-plus", action: focusUrlInput },
    },
    lists: {
      eyebrow: "Video Lists",
      title: "视频列表",
      desc: "跨作品混排 · 可包含剧集与单视频 · 一个视频可属于多个列表",
      secondary: { label: "导入列表", icon: "i-upload", action: () => showToast("导入 M3U / JSON 视频列表（演示）", "i-upload") },
      primary: { label: "新建视频列表", icon: "i-plus", action: () => showToast("新建视频列表（演示）", "i-list") },
    },
    downloads: {
      eyebrow: "Downloads",
      title: "下载",
      desc: "粘贴在线视频链接，在线看或下载到本地。",
      secondary: { label: "清空已完成", icon: "i-trash", action: clearCompletedDownloads },
      primary: { label: "粘贴并解析", icon: "i-link", action: focusUrlInput },
    },
    studio: {
      eyebrow: "Subtitle Studio",
      title: "字幕工坊",
      desc: "异步识别 · 整段翻译 · 一次校对，慢一点，但更好。",
      secondary: { label: "导入已有字幕", icon: "i-upload", action: openSubtitlePicker },
      primary: { label: "新建任务", icon: "i-plus", action: startSubtitleJob },
    },
    settings: {
      eyebrow: "Preferences",
      title: "设置",
      desc: "本地引擎、云端 API 与隐私边界，都由你决定。",
      secondary: { label: "恢复默认", icon: "i-refresh", action: () => showToast("已恢复推荐设置（演示）", "i-refresh") },
      primary: { label: "保存设置", icon: "i-check", action: () => showToast("设置已保存 · 本地优先模式已启用", "i-check") },
    },
  };

  function showView(name, options = {}) {
    if (!viewMeta[name]) name = "player";
    if (state.minimal && name !== "player") setMinimal(false);
    state.view = name;
    $$(".view").forEach((section) => section.classList.toggle("active", section.dataset.view === name));
    $$(".nav-item[data-view]").forEach((button) => button.classList.toggle("active", button.dataset.view === name));

    const meta = viewMeta[name];
    $("#headerEyebrow").textContent = meta.eyebrow;
    $("#headerTitle").textContent = meta.title;
    $("#headerDesc").textContent = meta.desc;
    $("#secondaryLabel").textContent = meta.secondary.label;
    $("#secondaryIcon").setAttribute("href", `#${meta.secondary.icon}`);
    $("#primaryLabel").textContent = meta.primary.label;
    $("#primaryIcon").setAttribute("href", `#${meta.primary.icon}`);

    const main = $("#main");
    if (main) main.scrollTop = 0;
    if (!options.silent) {
      try { history.replaceState(null, "", `#${name}`); } catch (_) { /* file:// may be strict */ }
    }
  }

  /* -----------------------------------------------------------------------
     Toast
     ----------------------------------------------------------------------- */

  function showToast(message, icon = "i-check") {
    const stack = $("#toastStack");
    if (!stack) return;
    const toast = document.createElement("div");
    toast.className = "toast";
    toast.innerHTML = `<svg class="ic"><use href="#${icon}"/></svg><span>${esc(message)}</span>`;
    stack.appendChild(toast);
    setTimeout(() => {
      toast.classList.add("is-leaving");
      setTimeout(() => toast.remove(), 260);
    }, 2800);
  }

  /* -----------------------------------------------------------------------
     Quick open palette + clipboard detection
     ----------------------------------------------------------------------- */

  let clipToastTimer = null;
  let currentClipboardUrl = "";

  function prettyUrl(raw) {
    try {
      const url = new URL(raw);
      const rest = url.pathname === "/" ? "" : url.pathname;
      return `${url.hostname.replace(/^www\./, "")}${rest}`;
    } catch (_) {
      return raw;
    }
  }

  function openQuickOpen(prefill = "", hint = "") {
    const overlay = $("#quickOverlay");
    const input = $("#quickUrlInput");
    if (!overlay || !input) return;

    if (!overlay.hidden) {
      if (prefill) input.value = prefill;
      input.focus();
      input.select();
      return;
    }

    input.value = prefill || "";
    $("#quickHint").textContent = hint || "全局快捷键 · 复制链接后按 Ctrl+Shift+Space 即可唤起";
    overlay.hidden = false;
    setTimeout(() => {
      input.focus();
      input.select();
    }, 30);

    if (!prefill && navigator.clipboard && navigator.clipboard.readText) {
      navigator.clipboard.readText().then((text) => {
        const value = (text || "").trim();
        if (overlay.hidden || input.value) return;
        if (/^https?:\/\//i.test(value)) {
          input.value = value;
          $("#quickHint").textContent = "已从剪贴板填入链接 · Enter 播放";
          input.select();
        }
      }).catch(() => { /* file:// or permission denied — leave empty for manual paste */ });
    }
  }

  function closeQuickOpen() {
    const overlay = $("#quickOverlay");
    if (overlay) overlay.hidden = true;
  }

  async function pasteClipboardToQuick() {
    const input = $("#quickUrlInput");
    let text = "";
    try {
      text = await navigator.clipboard.readText();
    } catch (_) { /* permission denied in file:// */ }
    const value = (text || "").trim();
    if (/^https?:\/\//i.test(value)) {
      input.value = value;
      $("#quickHint").textContent = "已从剪贴板填入链接 · Enter 播放";
    } else {
      input.value = "https://example.com/watch/northbound";
      $("#quickHint").textContent = "演示：剪贴板不可读，已填入示例链接 · Enter 播放";
    }
    input.focus();
    input.select();
  }

  function quickGo(mode) {
    const input = $("#quickUrlInput");
    const raw = (input.value || "").trim();
    if (!raw) {
      showToast("请先粘贴一个视频链接", "i-link");
      input.focus();
      return;
    }
    closeQuickOpen();
    if (mode === "download") {
      showView("downloads");
      $("#urlInput").value = raw;
      addDownloadFromUrl();
      return;
    }
    showView("player");
    state.currentTime = 84;
    updatePlayer();
    setPlaying(true);
    showToast("链接解析完成 · 开始播放（演示）", "i-link");
  }

  function showClipToast(url) {
    currentClipboardUrl = url;
    const toast = $("#clipToast");
    if (!toast) return;
    $("#clipUrl").textContent = prettyUrl(url);
    toast.hidden = false;
    if (clipToastTimer) clearTimeout(clipToastTimer);
    clipToastTimer = setTimeout(hideClipToast, 9000);
  }

  function hideClipToast() {
    const toast = $("#clipToast");
    if (toast) toast.hidden = true;
    if (clipToastTimer) {
      clearTimeout(clipToastTimer);
      clipToastTimer = null;
    }
  }

  /* -----------------------------------------------------------------------
     Series / episode lists + detected list confirmation
     ----------------------------------------------------------------------- */

  const seriesEpisodes = [
    { num: "01", name: "出发前夜", duration: "04:13" },
    { num: "02", name: "北纬 60°", duration: "04:13" },
    { num: "03", name: "雪线之上", duration: "04:13" },
    { num: "04", name: "湖面没有回声", duration: "04:13" },
    { num: "05", name: "路牌与白昼", duration: "04:13" },
    { num: "06", name: "旧加油站", duration: "04:13" },
    { num: "07", name: "风经过松林", duration: "04:13" },
    { num: "08", name: "无线电静默", duration: "04:13" },
    { num: "09", name: "极光之前", duration: "04:13" },
    { num: "10", name: "没有终点的地图", duration: "04:13" },
    { num: "11", name: "回到灯火", duration: "04:13" },
    { num: "12", name: "北境公路", duration: "04:13" },
  ];
  let currentEpisode = 2;

  function renderEpisodes() {
    const list = $("#episodeList");
    if (!list) return;
    list.innerHTML = seriesEpisodes.map((ep, index) => {
      const isCurrent = index === currentEpisode;
      const isWatched = index < currentEpisode;
      const state = isCurrent ? "正在播放" : isWatched ? "已看" : index === currentEpisode + 1 ? "下一集" : "待播";
      return `
        <button class="episode-row ${isCurrent ? "is-current" : ""} ${isWatched ? "is-watched" : ""}" type="button" data-ep="${index}" title="切换到第 ${index + 1} 集">
          <span class="episode-num">${ep.num}</span>
          <span class="episode-info">
            <span class="episode-name">${esc(ep.name)}</span>
            <span class="episode-meta">${esc(ep.duration)}</span>
          </span>
          <span class="episode-state">${state}</span>
        </button>`;
    }).join("");
    const total = seriesEpisodes.length;
    if ($("#seriesSub")) $("#seriesSub").textContent = `第 ${currentEpisode + 1} 集 / 共 ${total} 集 · 已看 ${currentEpisode + 1} 集`;
    if ($("#seriesBtnLabel")) $("#seriesBtnLabel").textContent = `剧集 · ${currentEpisode + 1}/${total}`;
  }

  function openSeriesDrawer() {
    renderEpisodes();
    closeTools();
    closeSegments(false);
    hideContextMenu();
    hideTrackPreview();
    closeQuickOpen();
    hideClipToast();
    $("#seriesDrawerWrap").hidden = false;
  }

  function closeSeriesDrawer() {
    $("#seriesDrawerWrap").hidden = true;
  }

  function renderListPreview() {
    const preview = $("#listPreview");
    if (!preview) return;
    preview.innerHTML = seriesEpisodes.map((ep, index) => `
      <label class="list-preview-row ${index === currentEpisode ? "is-current" : ""}">
        <input type="checkbox" data-ep-check="${index}" checked>
        <span class="list-ep-num">E${ep.num}</span>
        <span class="list-ep-name">${esc(ep.name)}${index === currentEpisode ? " · 当前" : ""}</span>
        <span class="list-ep-duration">${esc(ep.duration)}</span>
      </label>`).join("");
    updateListSelectionUi();
  }

  function updateListSelectionUi() {
    const boxes = $$("#listPreview input[type='checkbox']");
    const checked = boxes.filter((box) => box.checked).length;
    const toggle = $("#listToggleAllBtn");
    if (toggle) toggle.textContent = boxes.length > 0 && checked === boxes.length ? "取消全选" : "全选";
    const label = $("#listConfirmLabel");
    if (label) label.textContent = `加入并播放（${checked}）`;
  }

  function openListModal() {
    renderListPreview();
    const auto = $("#listAutoPlay");
    const attach = $("#listAttach");
    if (auto) auto.checked = true;
    if (attach) attach.checked = true;
    closeSeriesDrawer();
    closeQuickOpen();
    hideClipToast();
    $("#listOverlay").hidden = false;
  }

  function closeListModal() {
    $("#listOverlay").hidden = true;
  }

  function confirmList(mode) {
    const boxes = $$("#listPreview input[type='checkbox']");
    const checked = boxes.filter((box) => box.checked).length;
    if (mode !== "currentOnly" && checked === 0) {
      showToast("请至少勾选一集", "i-library");
      return;
    }
    const auto = $("#listAutoPlay")?.checked === true;
    const attach = $("#listAttach")?.checked === true;
    closeListModal();
    closeQuickOpen();
    showView("player");
    state.currentTime = 84;
    updatePlayer();
    setPlaying(true);
    if (mode === "currentOnly") {
      showToast("仅播放当前集 · 未加入列表（演示）", "i-play");
      return;
    }
    const listCount = checked;
    showToast(`已加入 ${listCount} 集 · ${auto ? "自动连播" : "手动播放"}${attach ? " · 已设为当前剧集列表" : " · 已加入视频列表"}（演示）`, "i-library");
  }

  /* -----------------------------------------------------------------------
     Downloads
     ----------------------------------------------------------------------- */

  let downloadSeq = 10;
  let downloads = [
    { id: 1, title: "Northbound", meta: "4K · MP4 · 1.2 GB", progress: 68, status: "downloading", art: "north" },
    { id: 2, title: "Paper Moons", meta: "1080p · MP4 · 486 MB", progress: 100, status: "done", art: "paper", detail: "已完成 · 字幕已生成" },
  ];
  const artCycle = ["north", "paper", "glass", "field"];

  function downloadSub(item) {
    if (item.status === "done") return item.detail || "已完成 · 可生成字幕";
    if (item.status === "paused") return "已暂停 · 点击继续";
    if (item.status === "queued") return "排队中 · 等待空闲连接";
    if (item.progress < 12) return "正在解析链接…";
    const speed = (12.5 + (item.progress % 8) * 0.8).toFixed(1);
    const remaining = Math.max(1, Math.round((100 - item.progress) * 0.55));
    return `${speed} MB/s · 剩余 ${remaining} 秒`;
  }

  function downloadStatusHtml(item) {
    if (item.status === "done") return `<span class="status-chip done"><svg class="ic"><use href="#i-check"/></svg>已完成</span>`;
    if (item.status === "paused") return `<span class="status-chip queued">已暂停</span>`;
    if (item.status === "queued") return `<span class="status-chip queued">排队中</span>`;
    return `<span class="status-chip active">下载中</span>`;
  }

  function renderDownloads() {
    const list = $("#downloadList");
    if (!list) return;
    if (downloads.length === 0) {
      list.innerHTML = `<div class="dl-sub" style="padding:24px 0;color:var(--muted)">队列为空。粘贴一个链接开始。</div>`;
    } else {
      list.innerHTML = downloads.map((item) => {
        const pct = Math.round(item.progress);
        const actions = item.status === "done"
          ? `<button class="icon-btn" type="button" data-action="play-download" data-id="${item.id}" title="播放" aria-label="播放"><svg class="ic"><use href="#i-play"/></svg></button>
             <button class="icon-btn" type="button" data-action="remove-download" data-id="${item.id}" title="移除" aria-label="移除"><svg class="ic"><use href="#i-trash"/></svg></button>`
          : item.status === "downloading"
            ? `<button class="icon-btn" type="button" data-action="toggle-download" data-id="${item.id}" title="暂停" aria-label="暂停"><svg class="ic"><use href="#i-pause"/></svg></button>
               <button class="icon-btn" type="button" data-action="cancel-download" data-id="${item.id}" title="取消" aria-label="取消"><svg class="ic"><use href="#i-close"/></svg></button>`
            : item.status === "paused"
              ? `<button class="icon-btn" type="button" data-action="toggle-download" data-id="${item.id}" title="继续" aria-label="继续"><svg class="ic"><use href="#i-play"/></svg></button>
                 <button class="icon-btn" type="button" data-action="cancel-download" data-id="${item.id}" title="取消" aria-label="取消"><svg class="ic"><use href="#i-close"/></svg></button>`
              : `<button class="icon-btn" type="button" data-action="cancel-download" data-id="${item.id}" title="取消" aria-label="取消"><svg class="ic"><use href="#i-close"/></svg></button>`;

        return `
          <div class="dl-item" data-download-id="${item.id}">
            <span class="dl-art ${item.art}"></span>
            <div class="dl-body">
              <div class="dl-title-row">
                <span class="dl-title">${esc(item.title)}</span>
                ${downloadStatusHtml(item)}
                <span class="dl-meta">${esc(item.meta)}</span>
              </div>
              <div class="dl-progress-row">
                <div class="dl-line"><span style="width:${pct}%"></span></div>
                <span class="dl-percent">${pct}%</span>
              </div>
              <div class="dl-sub">${esc(downloadSub(item))}</div>
            </div>
            <div class="dl-actions">${actions}</div>
          </div>`;
      }).join("");
    }
    updateDownloadCounts();
  }

  function updateDownloadCounts() {
    const active = downloads.filter((item) => item.status === "downloading" || item.status === "queued" || item.status === "paused").length;
    const badge = $("#dlBadge");
    if (badge) {
      badge.textContent = String(active);
      badge.hidden = active === 0;
    }
    const label = $("#downloadCountLabel");
    if (label) label.innerHTML = `<span class="dot"></span>${downloads.length} 个任务`;
  }

  function titleFromUrl(raw) {
    try {
      const url = new URL(raw);
      const last = decodeURIComponent(url.pathname.split("/").filter(Boolean).pop() || url.hostname);
      const words = last.replace(/[-_]+/g, " ").replace(/\.[a-z0-9]+$/i, "").trim();
      if (!words) return url.hostname;
      return words.replace(/\b\w/g, (ch) => ch.toUpperCase()).slice(0, 34);
    } catch (_) {
      return "在线视频";
    }
  }

  function addDownloadFromUrl() {
    const input = $("#urlInput");
    const raw = (input.value || "").trim();
    if (!raw) {
      showToast("请先粘贴一个视频链接", "i-link");
      input.focus();
      return;
    }
    let title = titleFromUrl(raw);
    if (downloads.some((item) => item.title === title)) title = `${title} · 2`;
    const art = artCycle[downloadSeq % artCycle.length];
    downloads.unshift({
      id: ++downloadSeq,
      title,
      meta: "最佳画质 · MP4",
      progress: 2,
      status: "downloading",
      art,
    });
    renderDownloads();
    showView("downloads");
    showToast("已加入下载队列 · 演示中会持续增加进度", "i-download");
  }

  function clearCompletedDownloads() {
    const before = downloads.length;
    downloads = downloads.filter((item) => item.status !== "done");
    renderDownloads();
    if (before === downloads.length) showToast("没有已完成的下载任务", "i-trash");
    else showToast("已清空已完成的任务", "i-trash");
  }

  function advanceDownloads() {
    let changed = false;
    for (const item of downloads) {
      if (item.status === "downloading") {
        item.progress = Math.min(100, item.progress + 2 + Math.random() * 4.8);
        changed = true;
        if (item.progress >= 100) {
          item.progress = 100;
          item.status = "done";
          item.detail = "已完成 · 字幕任务已加入队列";
          showToast(`${item.title} 下载完成`, "i-check");
          addJob(item.title, { target: $("#targetLang")?.value || "简体中文", auto: true });
        }
      }
    }
    if (changed) renderDownloads();
  }

  /* -----------------------------------------------------------------------
     Subtitle studio
     ----------------------------------------------------------------------- */

  const activeProvider = { asr: "local", mt: "local" };
  const providerDetails = {
    asr: {
      local: { detail: "Whisper turbo · 1.6 GB · 本地 CPU · 8 线程", short: "本地 Whisper" },
      cloud: { detail: "云端 ASR · 仅上传音频 · 按量计费", short: "云端 ASR" },
    },
    mt: {
      local: { detail: "TranslateGemma 4B · 2.5 GB · 空闲 5 分钟卸载", short: "本地 TranslateGemma" },
      cloud: { detail: "云端 LLM · 整段上下文翻译 · 按 token 计费", short: "云端 LLM" },
    },
  };

  function updateProviderDetail() {
    const asr = providerDetails.asr[activeProvider.asr];
    const mt = providerDetails.mt[activeProvider.mt];
    if ($("#asrDetail")) $("#asrDetail").textContent = asr.detail;
    if ($("#mtDetail")) $("#mtDetail").textContent = mt.detail;
  }

  function providerLabel() {
    return `${providerDetails.asr[activeProvider.asr].short} → ${providerDetails.mt[activeProvider.mt].short}`;
  }

  let jobSeq = 100;
  let jobs = [
    { id: "j1", title: "Northbound", target: "简体中文", provider: "本地 Whisper → 本地 TranslateGemma", progress: 72, status: "running", detail: "" },
    { id: "j2", title: "Paper Moons", target: "简体中文", provider: "本地 Whisper → 云端 LLM", progress: 100, status: "done", detail: "已导出 .zh.srt / .dual.srt" },
    { id: "j3", title: "The Glass Coast", target: "繁體中文", provider: "云端 ASR → 云端 LLM", progress: 0, status: "queued", detail: "排队中 · 等待空闲 worker" },
  ];

  function runningStage(job) {
    if (job.progress < 20) return 0;
    if (job.progress < 62) return 1;
    if (job.progress < 95) return 2;
    return 3;
  }

  function stepsHtml(job) {
    const labels = ["提取音频", "识别", "翻译", "导出"];
    let current = -1;
    if (job.status === "done") current = 4;
    else if (job.status === "running") current = runningStage(job);
    return labels.map((label, index) => {
      const cls = index < current ? "done" : index === current ? "current" : "";
      return `<span class="step ${cls}">${label}</span>${index < labels.length - 1 ? `<span class="step-sep"></span>` : ""}`;
    }).join("");
  }

  function jobStatusHtml(job) {
    if (job.status === "done") return `<span class="status-chip done"><svg class="ic"><use href="#i-check"/></svg>已完成</span>`;
    if (job.status === "queued") return `<span class="status-chip queued">排队中</span>`;
    const names = ["提取中", "识别中", "翻译中", "导出中"];
    return `<span class="status-chip active">${names[runningStage(job)]}</span>`;
  }

  function jobDetail(job) {
    if (job.status === "done") return job.detail || "已导出字幕";
    if (job.status === "queued") return job.detail || "排队中 · 等待空闲 worker";
    const pct = Math.round(job.progress);
    const stage = runningStage(job);
    if (stage === 0) return `提取音频 · 准备识别输入`;
    if (stage === 1) return `识别语音 · ${pct}%`;
    if (stage === 2) return `翻译字幕 · ${pct}%`;
    return `导出 SRT · ${pct}%`;
  }

  function renderJobs() {
    const list = $("#studioJobs");
    if (!list) return;
    if (jobs.length === 0) {
      list.innerHTML = `<div class="dl-sub" style="padding:18px 0">暂无字幕任务。</div>`;
    } else {
      list.innerHTML = jobs.map((job) => {
        const pct = Math.round(job.progress);
        const icon = job.status === "done" ? "i-check" : job.status === "queued" ? "i-clock" : "i-sparkles";
        return `
          <div class="job">
            <div class="job-main">
              <div class="job-icon ${job.status}"><svg class="ic"><use href="#${icon}"/></svg></div>
              <div class="job-info">
                <div class="job-top">
                  <span class="job-title">${esc(job.title)}</span>
                  <span class="job-target">→ ${esc(job.target)}</span>
                  ${jobStatusHtml(job)}
                </div>
                <div class="job-provider">${esc(job.provider)}</div>
                <div class="job-steps">${stepsHtml(job)}</div>
              </div>
            </div>
            <div class="job-side">
              <div class="job-progress-line"><span style="width:${pct}%"></span></div>
              <div class="job-side-meta"><span>${esc(jobDetail(job))}</span><strong>${pct}%</strong></div>
            </div>
          </div>`;
      }).join("");
    }
    const running = jobs.filter((job) => job.status === "running").length;
    const queued = jobs.filter((job) => job.status === "queued").length;
    const label = $("#runningJobsLabel");
    if (label) {
      const text = running > 0 ? `${running} 个进行中` : queued > 0 ? `${queued} 个排队中` : "全部完成";
      label.innerHTML = `<span class="dot"></span>${text}`;
    }
  }

  function addJob(title, options = {}) {
    const target = options.target || $("#targetLang")?.value || "简体中文";
    const provider = options.provider || providerLabel();
    const hasRunning = jobs.some((job) => job.status === "running");
    const status = options.status || (hasRunning ? "queued" : "running");
    const job = {
      id: `j${++jobSeq}`,
      title,
      target,
      provider,
      progress: status === "running" ? 3 : 0,
      status,
      detail: status === "queued" ? "排队中 · 等待空闲 worker" : "",
    };
    jobs.unshift(job);
    renderJobs();
    return job;
  }

  function startSubtitleJob() {
    const target = $("#targetLang")?.value || "简体中文";
    const job = addJob("Northbound", { target });
    showView("studio");
    showToast(job.status === "running" ? "已开始生成字幕 · 可在后台继续" : "已加入字幕队列 · 当前任务完成后自动开始", "i-sparkles");
  }

  function advanceJobs() {
    let changed = false;
    for (const job of jobs) {
      if (job.status === "running") {
        job.progress = Math.min(100, job.progress + 1.4 + Math.random() * 3.6);
        changed = true;
        if (job.progress >= 100) {
          job.progress = 100;
          job.status = "done";
          job.detail = "已导出 .zh.srt / .dual.srt";
          showToast(`字幕任务完成：${job.title}`, "i-check");
        }
      }
    }
    if (!jobs.some((job) => job.status === "running")) {
      const next = jobs.find((job) => job.status === "queued");
      if (next) {
        next.status = "running";
        next.progress = 3;
        changed = true;
      }
    }
    if (changed) renderJobs();
  }

  /* -----------------------------------------------------------------------
     Global interactions
     ----------------------------------------------------------------------- */

  document.addEventListener("click", (event) => {
    const target = event.target;

    const sw = target.closest(".switch");
    if (sw) {
      const on = !sw.classList.contains("is-on");
      sw.classList.toggle("is-on", on);
      sw.setAttribute("aria-checked", String(on));
      const label = sw.dataset.switchLabel;
      if (label) showToast(`${label}已${on ? "开启" : "关闭"}`, on ? "i-check" : "i-sliders");
      return;
    }

    const providerTab = target.closest(".provider-tab");
    if (providerTab) {
      const groupEl = providerTab.closest("[data-provider-group]");
      if (groupEl) {
        const group = groupEl.dataset.providerGroup;
        activeProvider[group] = providerTab.dataset.provider;
        $$(".provider-tab", groupEl).forEach((tab) => {
          const active = tab === providerTab;
          tab.classList.toggle("active", active);
          tab.setAttribute("aria-selected", String(active));
        });
        updateProviderDetail();
      }
      return;
    }

    const step = target.closest("[data-step]");
    if (step) {
      const el = $("#threadCount");
      const current = Number(el.textContent) || 8;
      const next = Math.min(16, Math.max(2, current + Number(step.dataset.step)));
      el.textContent = String(next);
      showToast(`识别线程：${next} · 建议不超过 CPU 物理核心数`, "i-chip");
      return;
    }

    const goto = target.closest("[data-goto]");
    if (goto) {
      showView(goto.dataset.goto);
      return;
    }

    const nav = target.closest(".nav-item[data-view]");
    if (nav) {
      showView(nav.dataset.view);
      return;
    }

    const toastEl = target.closest("[data-toast]");
    if (toastEl) {
      showToast(toastEl.dataset.toast, "i-sparkles");
    }
  });

  /* Header buttons */
  $("#secondaryBtn").addEventListener("click", () => viewMeta[state.view].secondary.action());
  $("#primaryBtn").addEventListener("click", () => viewMeta[state.view].primary.action());

  /* Player controls */
  $("#playBtn").addEventListener("click", togglePlayback);
  $("#skipBack").addEventListener("click", () => seekBy(-10));
  $("#skipForward").addEventListener("click", () => seekBy(10));
  $("#ccBtn").addEventListener("click", toggleCaptions);
  $("#speedBtn").addEventListener("click", cycleSpeed);
  $("#enterMinimalBtn").addEventListener("click", () => setMinimal(true));
  $("#exitMinimalBtn").addEventListener("click", () => setMinimal(false));
  $("#appWindow").addEventListener("mousemove", () => {
    if (state.minimal) revealMinimalControls();
  });

  /* Quick open palette */
  $("#quickOpenBtn").addEventListener("click", () => openQuickOpen());
  $("#quickCloseBtn").addEventListener("click", closeQuickOpen);
  $("#quickOverlay").addEventListener("click", (event) => {
    if (event.target === event.currentTarget) closeQuickOpen();
  });
  $("#quickPasteBtn").addEventListener("click", pasteClipboardToQuick);
  $("#quickPlayBtn").addEventListener("click", () => quickGo("play"));
  $("#quickDownloadBtn").addEventListener("click", () => quickGo("download"));
  $("#quickUrlInput").addEventListener("keydown", (event) => {
    if (event.key === "Enter") {
      event.preventDefault();
      quickGo(event.shiftKey ? "download" : "play");
    } else if (event.key === "Escape") {
      event.preventDefault();
      closeQuickOpen();
    }
  });

  /* Clipboard popup (simulated copy action in the browser prototype) */
  $("#simulateCopyBtn").addEventListener("click", () => {
    const sample = "https://example.com/watch/northbound";
    const input = $("#urlInput");
    if (input) input.value = sample;
    showToast("已模拟复制视频链接", "i-link");
    setTimeout(() => showClipToast(sample), 250);
  });
  $("#clipCloseBtn").addEventListener("click", hideClipToast);
  $("#clipIgnoreBtn").addEventListener("click", hideClipToast);
  $("#clipPlayBtn").addEventListener("click", () => {
    const url = currentClipboardUrl;
    hideClipToast();
    closeQuickOpen();
    if (!url) return;
    showView("player");
    state.currentTime = 84;
    updatePlayer();
    setPlaying(true);
    showToast("正在打开视频链接（演示）", "i-play");
  });

  /* Series drawer */
  $("#seriesBtn").addEventListener("click", openSeriesDrawer);
  $("#seriesCloseBtn").addEventListener("click", closeSeriesDrawer);
  $("#seriesScrim").addEventListener("click", closeSeriesDrawer);
  $("#seriesListsBtn").addEventListener("click", () => {
    closeSeriesDrawer();
    showView("lists");
  });
  $("#episodeList").addEventListener("click", (event) => {
    const row = event.target.closest(".episode-row");
    if (!row) return;
    const index = Number(row.dataset.ep);
    if (!Number.isInteger(index) || !seriesEpisodes[index]) return;
    currentEpisode = index;
    renderEpisodes();
    showToast(`已切换到第 ${index + 1} 集：${seriesEpisodes[index].name}（演示）`, "i-play");
  });

  /* Detected list confirmation */
  $("#simulateListBtn").addEventListener("click", () => {
    const input = $("#urlInput");
    if (input) input.value = "https://example.com/series/northbound";
    openListModal();
  });
  $("#listCloseBtn").addEventListener("click", closeListModal);
  $("#listCancelBtn").addEventListener("click", closeListModal);
  $("#listCurrentOnlyBtn").addEventListener("click", () => confirmList("currentOnly"));
  $("#listConfirmBtn").addEventListener("click", () => confirmList("add"));
  $("#listOverlay").addEventListener("click", (event) => {
    if (event.target === event.currentTarget) closeListModal();
  });
  $("#listToggleAllBtn").addEventListener("click", () => {
    const boxes = $$("#listPreview input[type='checkbox']");
    const allChecked = boxes.length > 0 && boxes.every((box) => box.checked);
    boxes.forEach((box) => { box.checked = !allChecked; });
    updateListSelectionUi();
  });
  $("#listPreview").addEventListener("change", (event) => {
    if (event.target.matches("input[type='checkbox']")) updateListSelectionUi();
  });

  const track = $("#track");
  track.addEventListener("click", (event) => {
    const rect = event.currentTarget.getBoundingClientRect();
    const ratio = Math.max(0, Math.min(1, (event.clientX - rect.left) / rect.width));
    seekTo(ratio * state.duration);
  });
  track.addEventListener("mousemove", (event) => showTrackPreview(event.clientX));
  track.addEventListener("mouseenter", (event) => showTrackPreview(event.clientX));
  track.addEventListener("mouseleave", hideTrackPreview);

  $("#cueList").addEventListener("click", (event) => {
    const row = event.target.closest(".cue");
    if (!row) return;
    const cue = cues[Number(row.dataset.cue)];
    if (!cue) return;
    seekTo(cue.start + 0.2);
  });

  /* Intro / outro panel */
  $("#segmentsBtn").addEventListener("click", () => {
    const willOpen = $("#segmentsPopover").hidden;
    segmentsReturnToTools = !$("#toolsPopover").hidden;
    closeTools();
    if (willOpen) openSegments();
    else closeSegments(false);
  });
  $("#segmentsCloseBtn").addEventListener("click", () => closeSegments());
  $("#segmentsBackBtn").addEventListener("click", () => {
    closeSegments(false);
    openTools();
  });
  $$(".use-current").forEach((button) => {
    button.addEventListener("click", () => {
      const map = { introStart: "#segIntroStart", introEnd: "#segIntroEnd", outroStart: "#segOutroStart", outroEnd: "#segOutroEnd" };
      const target = $(map[button.dataset.use]);
      if (!target) return;
      target.value = fmt(state.currentTime);
      target.focus();
      target.select();
      showToast(`已填入当前时间 ${fmt(state.currentTime)}`, "i-clock");
    });
  });
  $("#saveSegmentsBtn").addEventListener("click", saveSegments);
  $("#skipIntroNowBtn").addEventListener("click", skipIntroNow);
  $("#skipOutroNowBtn").addEventListener("click", skipOutroNow);
  document.addEventListener("click", (event) => {
    if (!$("#segmentsPopover").hidden && !event.target.closest("#segmentsPopover") && !event.target.closest("#segmentsBtn")) closeSegments(false);
  });

  /* More tools popover */
  $("#moreToolsBtn").addEventListener("click", () => {
    if ($("#toolsPopover").hidden) openTools();
    else closeTools();
  });
  $("#toolsCloseBtn").addEventListener("click", closeTools);
  $("#screenshotBtn").addEventListener("click", () => {
    closeTools();
    takeScreenshot();
  });
  $("#recordBtn").addEventListener("click", () => {
    closeTools();
    toggleRecording();
  });
  $("#loopBtn").addEventListener("click", handleLoop);
  $("#abSetABtn").addEventListener("click", () => setLoopPoint("A"));
  $("#abSetBBtn").addEventListener("click", () => setLoopPoint("B"));
  $("#abSetBCta").addEventListener("click", () => setLoopPoint(state.loopA === null ? "A" : "B"));
  $("#abClearBtn").addEventListener("click", clearLoop);
  $("#abCloseBtn").addEventListener("click", closeAbBar);
  $("#bookmarkBtn").addEventListener("click", addBookmark);
  $("#delayMinus").addEventListener("click", () => adjustSubtitleDelay(-0.1));
  $("#delayPlus").addEventListener("click", () => adjustSubtitleDelay(0.1));
  $$(".tool-row").forEach((row) => row.addEventListener("click", () => openPlanTool(row.dataset.plan || "此功能")));
  $("#shortcutsOpenBtn").addEventListener("click", openShortcuts);
  $("#toolsSettingsBtn").addEventListener("click", () => {
    closeTools();
    showView("settings");
  });

  /* Shortcuts overlay */
  $("#shortcutsCloseBtn").addEventListener("click", closeShortcuts);
  $("#shortcutsOverlay").addEventListener("click", (event) => {
    if (event.target === event.currentTarget) closeShortcuts();
  });

  /* Stage context menu */
  $("#stage").addEventListener("contextmenu", (event) => {
    event.preventDefault();
    closeTools();
    closeSegments(false);
    hideTrackPreview();
    showContextMenu(event.clientX, event.clientY);
  });
  $("#contextMenu").addEventListener("click", (event) => {
    const item = event.target.closest("[data-ctx-id], [data-ctx-action]");
    if (!item) return;
    hideContextMenu();
    if (item.dataset.ctxId) {
      document.getElementById(item.dataset.ctxId)?.click();
      return;
    }
    if (item.dataset.ctxAction === "minimal") setMinimal(true);
    if (item.dataset.ctxAction === "shortcuts") openShortcuts();
  });

  /* Outside-click closing for tools + context menu */
  document.addEventListener("click", (event) => {
    const inToolsFlow = event.target.closest("#toolsPopover") || event.target.closest("#moreToolsBtn") || event.target.closest("#segmentsPopover") || event.target.closest("#segmentsBtn") || event.target.closest("#segmentsBackBtn");
    if (!$("#toolsPopover").hidden && !inToolsFlow) closeTools();
    if (!$("#contextMenu").hidden) hideContextMenu();
  });

  $$("#subtitleModeSeg button").forEach((button) => {
    button.addEventListener("click", () => setSubtitleMode(button.dataset.mode));
  });

  /* URL / downloads */
  $("#sampleUrlBtn").addEventListener("click", () => {
    const input = $("#urlInput");
    input.value = "https://example.com/watch/northbound";
    input.focus();
    input.select();
    showToast("已填入示例链接，点「在线播放」或「下载」试试", "i-link");
  });

  $("#downloadUrlBtn").addEventListener("click", addDownloadFromUrl);
  $("#playUrlBtn").addEventListener("click", () => {
    const raw = ($("#urlInput").value || "").trim();
    if (!raw) {
      showToast("请先粘贴一个视频链接", "i-link");
      $("#urlInput").focus();
      return;
    }
    showView("player");
    state.currentTime = 84;
    updatePlayer();
    setPlaying(true);
    showToast("链接解析完成 · 开始在播放器中播放（演示）", "i-link");
  });

  $("#downloadList").addEventListener("click", (event) => {
    const button = event.target.closest("[data-action]");
    if (!button) return;
    const id = Number(button.dataset.id);
    const item = downloads.find((entry) => entry.id === id);
    if (!item) return;

    switch (button.dataset.action) {
      case "toggle-download":
        item.status = item.status === "downloading" ? "paused" : "downloading";
        renderDownloads();
        break;
      case "cancel-download":
      case "remove-download":
        downloads = downloads.filter((entry) => entry.id !== id);
        renderDownloads();
        showToast(button.dataset.action === "cancel-download" ? "已取消下载" : "已从列表移除", "i-trash");
        break;
      case "play-download":
        showView("player");
        state.currentTime = 84;
        updatePlayer();
        showToast(`正在打开已下载视频：${item.title}`, "i-play");
        break;
      default:
        break;
    }
  });

  /* Studio */
  $("#startSubtitlesBtn").addEventListener("click", startSubtitleJob);

  /* Settings */
  $("#testCloud").addEventListener("click", () => {
    showToast("正在测试云端连接…", "i-cloud");
    setTimeout(() => showToast("云端连接测试通过（演示）· 未发送真实数据", "i-check"), 700);
  });

  /* File picker (demo) */
  $("#hiddenSubtitleInput").addEventListener("change", (event) => {
    const file = event.target.files && event.target.files[0];
    showToast(file ? `已导入字幕：${file.name}（演示）` : "未选择文件", "i-upload");
    event.target.value = "";
  });

  /* Keyboard shortcuts */
  document.addEventListener("keydown", (event) => {
    const tag = (document.activeElement && document.activeElement.tagName) || "";

    if ((event.ctrlKey || event.metaKey) && event.shiftKey && (event.code === "Space" || event.key === " ")) {
      event.preventDefault();
      openQuickOpen();
      return;
    }
    if (event.key === "Escape" && !$("#quickOverlay").hidden) {
      event.preventDefault();
      closeQuickOpen();
      return;
    }
    if (event.key === "Escape" && !$("#listOverlay").hidden) {
      event.preventDefault();
      closeListModal();
      return;
    }
    if (event.key === "Escape" && !$("#seriesDrawerWrap").hidden) {
      event.preventDefault();
      closeSeriesDrawer();
      return;
    }
    if (event.key === "Escape" && !$("#segmentsPopover").hidden) {
      event.preventDefault();
      closeSegments();
      return;
    }
    if (event.key === "Escape" && !$("#toolsPopover").hidden) {
      event.preventDefault();
      closeTools();
      return;
    }
    if (event.key === "Escape" && !$("#shortcutsOverlay").hidden) {
      event.preventDefault();
      closeShortcuts();
      return;
    }
    if (event.key === "Escape" && !$("#contextMenu").hidden) {
      event.preventDefault();
      hideContextMenu();
      return;
    }
    if (["INPUT", "SELECT", "TEXTAREA"].includes(tag)) return;

    if (event.key === "Escape" && state.minimal) {
      event.preventDefault();
      setMinimal(false);
      return;
    }
    if (event.key.toLowerCase() === "b" && !event.ctrlKey && !event.metaKey && !event.altKey) {
      event.preventDefault();
      setMinimal(!state.minimal);
      return;
    }
    if (event.key.toLowerCase() === "l" && !event.ctrlKey && !event.metaKey && !event.altKey) {
      event.preventDefault();
      openSeriesDrawer();
      return;
    }
    if (event.key.toLowerCase() === "s" && !event.ctrlKey && !event.metaKey && !event.altKey) {
      event.preventDefault();
      takeScreenshot();
      return;
    }
    if (event.key.toLowerCase() === "r" && !event.ctrlKey && !event.metaKey && !event.altKey) {
      event.preventDefault();
      toggleRecording();
      return;
    }
    if (event.key === "?" && !event.ctrlKey && !event.metaKey && !event.altKey) {
      event.preventDefault();
      openShortcuts();
      return;
    }

    if (event.code === "Space") {
      if (["BUTTON", "A"].includes(tag)) return;
      event.preventDefault();
      togglePlayback();
      return;
    }
    if (event.key === "ArrowLeft") {
      event.preventDefault();
      seekBy(-5);
      return;
    }
    if (event.key === "ArrowRight") {
      event.preventDefault();
      seekBy(5);
      return;
    }
    if (event.key.toLowerCase() === "c") {
      toggleCaptions();
    }
  });

  /* Hash navigation */
  window.addEventListener("hashchange", () => {
    const name = location.hash.replace("#", "");
    if (viewMeta[name] && name !== state.view) showView(name, { silent: true });
  });

  /* In-app paste: Ctrl+V while focus is not in an input opens the quick palette prefilled. */
  document.addEventListener("paste", (event) => {
    const tag = (document.activeElement && document.activeElement.tagName) || "";
    if (["INPUT", "TEXTAREA"].includes(tag)) return;
    const text = event.clipboardData ? event.clipboardData.getData("text/plain") : "";
    const value = (text || "").trim();
    if (/^https?:\/\//i.test(value)) {
      event.preventDefault();
      openQuickOpen(value, "已从剪贴板粘贴链接 · Enter 播放");
    }
  });

  /* -----------------------------------------------------------------------
     Init
     ----------------------------------------------------------------------- */

  renderCues();
  renderEpisodes();
  renderSegmentsPanel();
  renderToolsState();
  renderDownloads();
  renderJobs();
  updateProviderDetail();
  updatePlayer();

  const initialView = location.hash.replace("#", "");
  showView(viewMeta[initialView] ? initialView : "player", { silent: true });

  if (new URLSearchParams(location.search).get("minimal") === "1") {
    setMinimal(true);
  }

  setInterval(advanceDownloads, 750);
  setInterval(advanceJobs, 900);
})();

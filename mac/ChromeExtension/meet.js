// Watches a Google Meet call for who is speaking, by the speaking indicator on each person's tile, and sends the
// stretches to OmanAI through the extension's background worker. It also tells OmanAI when a screen is shared. Meet's
// class names change often, so only the tiles' data-participant-id is relied on; the indicator is found as the part of
// a tile that keeps changing while its person talks. While the tab is in the background Meet stops updating its
// tiles, and while the call is in Meet's picture-in-picture window the tab has none, so then who speaks is heard from
// the call's sound streams instead (audio-hook.js), each matched to a tile while the tiles show. Set
// localStorage.omanaiDebug = "1" on the Meet page to see what it finds in the console.
"use strict";

(function () {
  const S = OmanSpeaking;
  const TILE = "[data-participant-id]";
  const TICK_MS = 250;
  const SEND_MS = 5000;
  // Meet redraws every tile at once when the tiles show again, which reads as everyone speaking.
  const QUIET_MS = 1500;
  // The tiles show speech about this late, so they are matched with the sound heard this long before.
  const TILE_LAG_MS = 500;
  // Sound heard while no stream could be matched yet waits this long for a match.
  const UNMATCHED_KEEP_MS = 2 * 60 * 60 * 1000;
  // How often the page tells the extension it is open, so the extension never reloads itself under it.
  const ALIVE_MS = 60 * 1000;
  const debug = (() => {
    try { return localStorage.getItem("omanaiDebug") === "1"; } catch { return false; }
  })();

  const counter = new S.ChangeCounter();
  const tracker = new S.StretchTracker();
  const names = new Map();
  let waiting = [];

  function selfName() {
    const element = document.querySelector("[data-self-name]");
    return element ? S.cleanName(element.getAttribute("data-self-name")) : "";
  }

  function tileName(tile) {
    for (const element of tile.querySelectorAll("[aria-label]")) {
      const name = S.nameInLabel(element.getAttribute("aria-label"));
      if (name) return name;
    }
    const walker = document.createTreeWalker(tile, NodeFilter.SHOW_ELEMENT);
    for (let element = walker.nextNode(); element; element = walker.nextNode()) {
      if (element.childElementCount > 0) continue;
      if (element.closest("button, [role='button'], [role='menu'], [aria-hidden='true']")) continue;
      const name = S.cleanName(element.textContent);
      if (name) return name;
    }
    return "";
  }

  function isSelf(tile, name) {
    if (tile.querySelector("[data-self-name]")) return true;
    const own = selfName();
    return !!own && own === name;
  }

  // A presentation's tile has no name here, so its changes never count as speech.
  function who(key) {
    const tile = document.querySelector(`${TILE}[data-participant-id="${CSS.escape(key)}"]`);
    let entry = names.get(key);
    if (tile) {
      if (S.isPresentationTileText(tile.textContent)) {
        entry = { name: "", self: false };
        names.set(key, entry);
      } else {
        const name = tileName(tile);
        if (name) {
          entry = { name, self: isSelf(tile, name) };
          names.set(key, entry);
        }
      }
    }
    return entry || { name: "", self: false };
  }

  // Meet moves the call into a picture-in-picture window when the person switches tabs, starts a share or opens it
  // themselves, and the tab shows a placeholder instead, even while it's in front.
  function inPictureInPicture() {
    try {
      return !!(window.documentPictureInPicture && window.documentPictureInPicture.window);
    } catch {
      return false;
    }
  }

  const view = new S.TileView(QUIET_MS);
  function tilesReadable(now) {
    return view.readable(now, !document.hidden && !inPictureInPicture() && document.querySelector(TILE) !== null);
  }

  const observer = new MutationObserver((records) => {
    const now = Date.now();
    if (!tilesReadable(now)) return;
    const seen = new Set();
    for (const record of records) {
      const target = record.target;
      if (!(target instanceof Element) || target.closest("video, canvas")) continue;
      const tile = target.closest(TILE);
      if (!tile) continue;
      const key = tile.getAttribute("data-participant-id");
      // One change a tile a batch: a single redraw touches many elements at once.
      if (!key || seen.has(key)) continue;
      seen.add(key);
      counter.note(key, now);
    }
  });
  observer.observe(document.documentElement, {
    subtree: true, attributes: true, attributeFilter: ["class", "style"],
  });

  function keep(stretches) {
    const meeting = S.meetingCode(location.pathname);
    for (const stretch of stretches) waiting.push({ ...stretch, meeting });
  }

  // The call's sound, from audio-hook.js: the newest report and those of the last two seconds.
  const matcher = new S.VoiceMatcher();
  const unmatchedTracker = new S.StretchTracker();
  let unmatched = [];
  let sounds = [];
  document.addEventListener("omanai-audio", (event) => {
    let heard = [];
    try {
      const value = JSON.parse(event.detail);
      if (Array.isArray(value.heard)) heard = value.heard;
    } catch {
      return;
    }
    const now = Date.now();
    sounds.push({ at: now, heard });
    while (sounds.length > 0 && now - sounds[0].at > 2000) sounds.shift();
  });

  // What was heard closest to `at`, if anything was heard within half a second of it.
  function heardAt(at) {
    let best = null;
    for (const sound of sounds) {
      if (!best || Math.abs(sound.at - at) < Math.abs(best.at - at)) best = sound;
    }
    return best && Math.abs(best.at - at) <= 500 ? best.heard : [];
  }

  // Sound no stream match was known for, once a match is: its stretches get the tile's name.
  function matchLater(now, leaving) {
    const left = [];
    for (const stretch of unmatched) {
      const key = matcher.keyOf(stretch.source);
      const entry = key ? names.get(key) : null;
      if (entry && entry.name) keep([{ name: entry.name, self: false, start: stretch.start, end: stretch.end }]);
      else if (!leaving && now - stretch.end < UNMATCHED_KEEP_MS) left.push(stretch);
    }
    unmatched = left;
  }

  function hearUnmatched(stretches) {
    for (const stretch of stretches) {
      unmatched.push({ source: Number(stretch.name.slice(4)), start: stretch.start, end: stretch.end });
    }
  }

  // To the extension's background worker, and its answer. Nothing once the extension was reloaded or removed while
  // the page stayed open.
  function post(message) {
    try {
      return chrome.runtime.sendMessage(message).catch(() => null);
    } catch {
      return Promise.resolve(null);
    }
  }

  function send() {
    if (waiting.length === 0) return;
    const items = waiting;
    waiting = [];
    post({ type: "speech", items });
    if (debug) console.log("[OmanAI] sent", items);
  }

  // Screen shares: the person's own from share-hook.js, which runs in the page, anyone else's from Meet's tiles.
  // OmanAI hears at each change and every 5 seconds. It asks for pictures of the person's own share only while it
  // records. Once the page shows the call's tiles, no share on them means nobody shares.
  const SHARE_MS = 1000;
  const SHARE_REPEAT_MS = 5000;
  const FRAME_MS = 2000;
  let own = { live: false, surface: null };
  let seen = false;
  let framesWanted = false;
  let lastShare = "";
  let lastShareSent = 0;
  let lastFrameAsked = 0;

  document.addEventListener("omanai-own-share", (event) => {
    try {
      const value = JSON.parse(event.detail);
      own = { live: !!value.live, surface: typeof value.surface === "string" ? value.surface : null };
    } catch {
      return;
    }
    if (!own.live) framesWanted = false;
    checkShare();
  });

  document.addEventListener("omanai-frame", (event) => {
    if (!framesWanted || !own.live) return;
    let jpeg = "";
    try {
      jpeg = JSON.parse(event.detail).jpeg;
    } catch {
      return;
    }
    // 600,000 bytes of JPEG at most, as Base64.
    if (typeof jpeg !== "string" || jpeg.length === 0 || jpeg.length > 800004) return;
    post({ type: "share-frame", jpeg });
    if (debug) console.log("[OmanAI] sent a picture of the share", jpeg.length);
  });

  function othersPresenting() {
    for (const tile of document.querySelectorAll(TILE)) {
      if (S.isPresentationText(tile.textContent)) return true;
    }
    for (const element of document.querySelectorAll("[aria-label]")) {
      if (S.isPresentationText(element.getAttribute("aria-label"))) return true;
    }
    return false;
  }

  function checkShare(leaving) {
    const meeting = S.meetingCode(location.pathname);
    if (!meeting) return;
    const others = !leaving && !own.live && othersPresenting();
    if (own.live || others || document.querySelector(TILE)) seen = true;
    const share = leaving ? S.shareMessage(null, false, true, meeting) : S.shareMessage(own, others, seen, meeting);
    const key = JSON.stringify(share);
    const now = Date.now();
    if (key === lastShare && now - lastShareSent < SHARE_REPEAT_MS) return;
    lastShare = key;
    lastShareSent = now;
    post(share).then((reply) => {
      framesWanted = !!(reply && reply.frames);
    });
    if (debug) console.log("[OmanAI] share", share);
  }

  setInterval(() => {
    const now = Date.now();
    const speakers = new Map();
    const strays = new Map();
    if (tilesReadable(now)) {
      const shown = counter.speaking(now);
      for (const key of shown) speakers.set(key, who(key));
      matcher.learn(heardAt(now - TILE_LAG_MS), shown.filter((key) => speakers.get(key).name && !speakers.get(key).self));
    } else {
      for (const source of S.loudSources(heardAt(now))) {
        const key = matcher.keyOf(source);
        if (key) speakers.set(key, who(key));
        else strays.set(`src:${source}`, { name: `src:${source}`, self: false });
      }
    }
    if (debug && (speakers.size > 0 || strays.size > 0)) {
      console.log("[OmanAI] speaking", [...speakers.values()].map((w) => w.name), [...strays.keys()],
        tilesReadable(now) ? "tiles" : "sound", heardAt(now));
    }
    keep(tracker.update(now, speakers));
    hearUnmatched(unmatchedTracker.update(now, strays));
    matchLater(now, false);
  }, TICK_MS);
  setInterval(send, SEND_MS);
  setInterval(() => post({ type: "alive" }), ALIVE_MS);
  setInterval(() => {
    checkShare(false);
    const now = Date.now();
    if (framesWanted && own.live && now - lastFrameAsked >= FRAME_MS) {
      lastFrameAsked = now;
      document.dispatchEvent(new CustomEvent("omanai-frame-request"));
    }
  }, SHARE_MS);
  window.addEventListener("pagehide", () => {
    keep(tracker.finish());
    hearUnmatched(unmatchedTracker.finish());
    matchLater(Date.now(), true);
    send();
    checkShare(true);
    post({ type: "bye" });
  });

  post({ type: "hello" });
})();

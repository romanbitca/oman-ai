// Watches a Google Meet call for who is speaking, by the speaking indicator on each person's tile, and sends the
// stretches to OmanAI through the extension's background worker. It also tells OmanAI when a screen is shared. Meet's class names change often, so only the tiles'
// data-participant-id is relied on; the indicator is found as the part of a tile that keeps changing while its person
// talks. Set localStorage.omanaiDebug = "1" on the Meet page to see what it finds in the console.
"use strict";

(function () {
  const S = OmanSpeaking;
  const TILE = "[data-participant-id]";
  const TICK_MS = 250;
  const SEND_MS = 5000;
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

  function who(key) {
    const tile = document.querySelector(`${TILE}[data-participant-id="${CSS.escape(key)}"]`);
    let entry = names.get(key);
    if (tile) {
      const name = tileName(tile);
      if (name) {
        entry = { name, self: isSelf(tile, name) };
        names.set(key, entry);
      }
    }
    return entry || { name: "", self: false };
  }

  const observer = new MutationObserver((records) => {
    const now = Date.now();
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
  // OmanAI hears at each change and every 5 seconds. It asks for pictures of a shared window or tab only while it
  // records, and never gets the whole screen.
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
    if (own.live || others) seen = true;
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
    for (const key of counter.speaking(now)) speakers.set(key, who(key));
    if (debug && speakers.size > 0) console.log("[OmanAI] speaking", [...speakers.values()].map((w) => w.name));
    keep(tracker.update(now, speakers));
  }, TICK_MS);
  setInterval(send, SEND_MS);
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
    send();
    checkShare(true);
  });

  post({ type: "hello" });
})();

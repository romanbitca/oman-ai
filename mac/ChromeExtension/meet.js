// Watches a Google Meet call for who is speaking, by the speaking indicator on each person's tile, and sends the
// stretches to OmanAI through the extension's background worker. Meet's class names change often, so only the tiles'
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

  function send() {
    if (waiting.length === 0) return;
    const items = waiting;
    waiting = [];
    try {
      chrome.runtime.sendMessage({ type: "speech", items }).catch(() => {});
    } catch {
      // The extension was reloaded or removed while the page stayed open.
    }
    if (debug) console.log("[OmanAI] sent", items);
  }

  setInterval(() => {
    const now = Date.now();
    const speakers = new Map();
    for (const key of counter.speaking(now)) speakers.set(key, who(key));
    if (debug && speakers.size > 0) console.log("[OmanAI] speaking", [...speakers.values()].map((w) => w.name));
    keep(tracker.update(now, speakers));
  }, TICK_MS);
  setInterval(send, SEND_MS);
  window.addEventListener("pagehide", () => {
    keep(tracker.finish());
    send();
  });

  try {
    chrome.runtime.sendMessage({ type: "hello" }).catch(() => {});
  } catch {}
})();

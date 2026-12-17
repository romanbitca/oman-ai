// Watches a Microsoft Teams call on the web for who is speaking, and sends the stretches to OmanAI through the
// extension's background worker, as meet.js does for Google Meet. Teams lights a ring around the tile of whoever
// talks: an element with data-tid="voice-level-stream-outline" whose ::before (or ::after) shows while they do.
// Teams' class names change often, so only data-tid values are relied on; the name is read from the tile around the
// ring. It also tells OmanAI when the person at this Mac shares a window, a tab or the screen.
// Set localStorage.omanaiDebug = "1" on the Teams page to see what it finds in the console.
"use strict";

(function () {
  const S = OmanSpeaking;
  const OUTLINE = '[data-tid="voice-level-stream-outline"]';
  const NAME_TIDS = [
    '[data-tid="participant-info-nametag"]',
    '[data-tid*="nametag"]',
    '[data-tid*="display-name"]',
    '[data-tid*="participant-name"]',
  ].join(", ");
  const TICK_MS = 250;
  const SEND_MS = 5000;
  // How far up from the ring the tile is looked for.
  const LEVELS = 8;
  const isTop = window.top === window;
  const debug = (() => {
    try { return localStorage.getItem("omanaiDebug") === "1"; } catch { return false; }
  })();

  const tracker = new S.StretchTracker();
  const keys = new WeakMap();
  let nextKey = 1;
  let waiting = [];

  function post(message) {
    try {
      return chrome.runtime.sendMessage(message).catch(() => null);
    } catch {
      // The extension was reloaded or removed while the page stayed open.
      return Promise.resolve(null);
    }
  }

  function keyOf(element) {
    let key = keys.get(element);
    if (!key) {
      key = `teams-${nextKey++}`;
      keys.set(element, key);
    }
    return key;
  }

  function isLit(outline) {
    for (const pseudo of ["::before", "::after"]) {
      const style = getComputedStyle(outline, pseudo);
      if (style && style.content !== "none" && parseFloat(style.opacity) > 0.5) return true;
    }
    return false;
  }

  // The tile a ring belongs to: the largest element around it that holds no other ring, so another person's name
  // on the stage is never read.
  function tileOf(outline) {
    let tile = outline;
    for (let level = 0; level < LEVELS && tile.parentElement; level++) {
      const parent = tile.parentElement;
      if (parent === document.body || parent.querySelectorAll(OUTLINE).length > 1) break;
      tile = parent;
    }
    return tile;
  }

  // The name on the tile around the ring, and whether Teams marks it as the person at this Mac. First its name tag,
  // then its label, such as "Ana Lee, video is on", then the first text on it that reads as a name.
  function who(outline) {
    const tile = tileOf(outline);
    for (const named of tile.querySelectorAll(NAME_TIDS)) {
      const name = S.cleanTeamsName(named.textContent);
      if (name) return { name, self: S.isTeamsSelf(named.textContent) };
    }
    const labelled = [tile, ...tile.querySelectorAll("[aria-label]")];
    for (const element of labelled) {
      const label = element.getAttribute("aria-label");
      const fromLabel = S.nameInTeamsLabel(label);
      if (fromLabel) return { name: fromLabel, self: S.isTeamsSelf(label ? label.split(",")[0] : "") };
    }
    const walker = document.createTreeWalker(tile, NodeFilter.SHOW_ELEMENT);
    for (let leaf = walker.nextNode(); leaf; leaf = walker.nextNode()) {
      if (leaf.childElementCount > 0) continue;
      if (leaf.closest("button, [role='button'], [role='menu'], [role='tooltip'], [aria-hidden='true']")) continue;
      const name = S.cleanTeamsName(leaf.textContent);
      if (name) return { name, self: S.isTeamsSelf(leaf.textContent) };
    }
    return { name: "", self: false };
  }

  function send() {
    if (waiting.length === 0) return;
    const items = waiting;
    waiting = [];
    post({ type: "speech", items });
    if (debug) console.log("[OmanAI] sent", items);
  }

  setInterval(() => {
    const now = Date.now();
    const speakers = new Map();
    for (const outline of document.querySelectorAll(OUTLINE)) {
      if (isLit(outline)) speakers.set(keyOf(outline), who(outline));
    }
    if (debug && speakers.size > 0) console.log("[OmanAI] speaking", [...speakers.values()].map((w) => w.name));
    for (const stretch of tracker.update(now, speakers)) waiting.push({ ...stretch, meeting: null });
  }, TICK_MS);
  setInterval(send, SEND_MS);
  window.addEventListener("pagehide", () => {
    for (const stretch of tracker.finish()) waiting.push({ ...stretch, meeting: null });
    send();
  });

  post({ type: "hello" });
  // The page tells the extension it is open, so the extension never reloads itself under it.
  if (isTop) {
    setInterval(() => post({ type: "alive" }), 60 * 1000);
    window.addEventListener("pagehide", () => post({ type: "bye" }));
  }

  // Screen shares, from the page's top frame only: the person's own from share-hook.js, which runs in the page, and
  // someone else's only when a label on the page says so. Teams' stage isn't read otherwise, so without either the
  // share is "unknown" and OmanAI goes by the text it reads in the call's window, as without the extension.
  if (!isTop) return;
  const SHARE_MS = 1000;
  const SHARE_REPEAT_MS = 5000;
  const FRAME_MS = 2000;
  let own = { live: false, surface: null };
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
    checkShare(false);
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
    for (const element of document.querySelectorAll("[aria-label]")) {
      if (S.isTeamsPresentingLabel(element.getAttribute("aria-label"))) return true;
    }
    return false;
  }

  function checkShare(leaving) {
    const others = !leaving && !own.live && othersPresenting();
    // Teams never says "none": a call without a share can't be told from a stage this can't read.
    const share = S.shareMessage(leaving ? null : own, others, false, null);
    const key = JSON.stringify(share);
    const now = Date.now();
    // "unknown" is said once when it starts, so a Teams tab left open all day doesn't keep OmanAI's helper busy.
    const repeat = share.presenting !== "unknown" && now - lastShareSent >= SHARE_REPEAT_MS;
    if (key === lastShare && !repeat) return;
    lastShare = key;
    lastShareSent = now;
    post(share).then((reply) => {
      framesWanted = !!(reply && reply.frames);
    });
    if (debug) console.log("[OmanAI] share", share);
  }

  setInterval(() => {
    checkShare(false);
    const now = Date.now();
    if (framesWanted && own.live && now - lastFrameAsked >= FRAME_MS) {
      lastFrameAsked = now;
      document.dispatchEvent(new CustomEvent("omanai-frame-request"));
    }
  }, SHARE_MS);
  window.addEventListener("pagehide", () => checkShare(true));
})();

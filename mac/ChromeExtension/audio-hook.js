// Runs in the Google Meet page itself, before the page's own scripts, so meet.js can tell who speaks while the Meet
// tab is in the background: then Meet stops updating its tiles. Meet sends the call's sound as a few streams, and
// each marks whose sound it carries with a number Meet gives that person (the stream's contributing source). Four
// times a second this tells meet.js which numbers it hears and how loud, as the browser measures it; meet.js learns
// which tile each number is while the tab is in front. Only numbers and levels: no sound is read, nothing leaves the
// Mac. Set localStorage.omanaiDebug = "1" on the Meet page to see them in meet.js's lines in the console.
"use strict";

(function () {
  const POLL_MS = 250;

  // What one of the call's sound streams carries now: the person whose sound came last, when it came since the last
  // look, and how loud, from the person's own level, else the stream's, else the stream's statistics. Null without
  // new sound or without a level. `seen` keeps each person's last time between looks.
  function current(contributing, synchronization, seen, statsLevel) {
    let newest = null;
    for (const item of Array.isArray(contributing) ? contributing : []) {
      if (!item || typeof item.source !== "number" || typeof item.timestamp !== "number") continue;
      if (!newest || item.timestamp > newest.timestamp) newest = item;
    }
    if (!newest || seen.get(newest.source) === newest.timestamp) return null;
    seen.set(newest.source, newest.timestamp);
    let level = typeof newest.audioLevel === "number" ? newest.audioLevel : null;
    const stream = Array.isArray(synchronization) ? synchronization[0] : null;
    if (level === null && stream && typeof stream.audioLevel === "number") level = stream.audioLevel;
    if (level === null && typeof statsLevel === "number") level = statsLevel;
    return level === null ? null : { source: newest.source, level };
  }

  // Whether the browser gives no level for a stream, so its statistics are asked.
  function lacksLevel(contributing, synchronization) {
    const levelled = (list) => Array.isArray(list) && list.some((item) => item && typeof item.audioLevel === "number");
    return !levelled(contributing) && !levelled(synchronization);
  }

  // Under node, for audio-hook.test.js.
  if (typeof window === "undefined") {
    if (typeof module !== "undefined") module.exports = { current, lacksLevel };
    return;
  }

  const Original = window.RTCPeerConnection;
  if (typeof Original !== "function") return;
  const connections = new Set();
  const seen = new Map();
  const statsLevels = new WeakMap();
  const asking = new WeakSet();

  // The page gets the browser's own connection, only noted here, so the call works as it would without OmanAI.
  const Watched = new Proxy(Original, {
    construct(target, args, newTarget) {
      const connection = Reflect.construct(target, args, newTarget);
      connections.add(connection);
      return connection;
    },
  });
  window.RTCPeerConnection = Watched;
  if (window.webkitRTCPeerConnection === Original) window.webkitRTCPeerConnection = Watched;

  function askStats(receiver) {
    if (asking.has(receiver)) return;
    asking.add(receiver);
    receiver.getStats()
      .then((report) => {
        report.forEach((stat) => {
          if (stat.type === "inbound-rtp" && typeof stat.audioLevel === "number") statsLevels.set(receiver, stat.audioLevel);
        });
      })
      .catch(() => {})
      .finally(() => asking.delete(receiver));
  }

  function look() {
    if (connections.size === 0) return;
    const heard = [];
    for (const connection of connections) {
      if (connection.signalingState === "closed") {
        connections.delete(connection);
        continue;
      }
      let receivers = [];
      try {
        receivers = connection.getReceivers();
      } catch {
        continue;
      }
      for (const receiver of receivers) {
        if (!receiver.track || receiver.track.kind !== "audio") continue;
        try {
          const contributing = receiver.getContributingSources();
          const synchronization = receiver.getSynchronizationSources();
          if (lacksLevel(contributing, synchronization)) askStats(receiver);
          const found = current(contributing, synchronization, seen, statsLevels.get(receiver));
          if (found) heard.push(found);
        } catch {
          // This stream says nothing this time.
        }
      }
    }
    if (seen.size > 2000) seen.clear();
    document.dispatchEvent(new CustomEvent("omanai-audio", { detail: JSON.stringify({ heard }) }));
  }

  setInterval(look, POLL_MS);
})();

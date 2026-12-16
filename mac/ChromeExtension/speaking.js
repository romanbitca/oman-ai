// Who is speaking, turned into stretches of speech with a start and an end. Kept apart from the page so it can be
// tested without a browser: `node --test` runs speaking.test.js.
"use strict";

var OmanSpeaking = (function () {
  // A tile counts as speaking while its speaking indicator changed this many times in the last window.
  const CHANGES = 3;
  const WINDOW_MS = 600;
  // A pause shorter than this joins two stretches; a stretch shorter than this is left out.
  const GAP_MS = 800;
  const SHORTEST_MS = 400;

  // Meet's icons are words in an icon font, such as mic_off; they are never names.
  const ICON_WORDS = new Set([
    "more_vert", "mic_off", "mic_none", "mic", "keep", "keep_off", "push_pin", "frame_person", "visual_effects",
    "videocam_off", "back_hand", "pan_tool", "present_to_all", "close", "fullscreen", "more_horiz", "cancel",
  ]);
  // Labels Meet puts on a tile that aren't the person's name.
  const NOT_NAMES = new Set([
    "you", "presentation", "presenting", "you are presenting", "pin", "unpin", "remove", "mute", "more options",
    "is presenting", "turn off camera", "turn on camera", "raised hand", "hand raised",
  ]);

  function cleanName(text) {
    if (typeof text !== "string") return "";
    let name = text.replace(/\s+/g, " ").trim();
    name = name.replace(/\s*\((presentation|you)\)$/i, "").trim();
    if (name.length === 0 || name.length > 80) return "";
    if (/_/.test(name) || ICON_WORDS.has(name) || NOT_NAMES.has(name.toLowerCase())) return "";
    if (/^\d+$/.test(name)) return "";
    return name;
  }

  // The name in an aria-label such as "More options for Ana Lee".
  function nameInLabel(label) {
    if (typeof label !== "string") return "";
    const match = label.match(/^More options for (.+)$/i);
    return match ? cleanName(match[1]) : "";
  }

  // Counts each tile's changes and tells which tiles are speaking now.
  class ChangeCounter {
    constructor() {
      this.changes = new Map();
    }
    note(key, now) {
      const list = this.changes.get(key) || [];
      list.push(now);
      while (list.length > 0 && now - list[0] > WINDOW_MS) list.shift();
      this.changes.set(key, list);
    }
    speaking(now) {
      const keys = [];
      for (const [key, list] of this.changes) {
        while (list.length > 0 && now - list[0] > WINDOW_MS) list.shift();
        if (list.length === 0) this.changes.delete(key);
        else if (list.length >= CHANGES) keys.push(key);
      }
      return keys;
    }
  }

  // Turns "who is speaking now", asked every quarter second, into stretches of speech.
  class StretchTracker {
    constructor() {
      this.open = new Map();
    }
    // `speakers` maps a tile's key to { name, self }. Returns the stretches that ended.
    update(now, speakers) {
      for (const [key, who] of speakers) {
        const stretch = this.open.get(key);
        if (stretch && who.name && stretch.name !== who.name) stretch.name = who.name;
        if (stretch) stretch.last = now;
        else this.open.set(key, { name: who.name, self: !!who.self, start: now, last: now });
      }
      const ended = [];
      for (const [key, stretch] of this.open) {
        if (speakers.has(key) || now - stretch.last < GAP_MS) continue;
        this.open.delete(key);
        if (stretch.name && stretch.last - stretch.start >= SHORTEST_MS) {
          ended.push({ name: stretch.name, self: stretch.self, start: stretch.start, end: stretch.last });
        }
      }
      return ended;
    }
    // Every stretch, as when the call is left.
    finish() {
      const ended = [];
      for (const stretch of this.open.values()) {
        if (stretch.name && stretch.last - stretch.start >= SHORTEST_MS) {
          ended.push({ name: stretch.name, self: stretch.self, start: stretch.start, end: stretch.last });
        }
      }
      this.open.clear();
      return ended;
    }
  }

  // What Teams on the web adds to a name, and words on its tiles that aren't names.
  const TEAMS_QUALIFIERS = /\s*\((guest|external|unverified|you|organizer|organiser|presenter|attendee)\)$/i;
  const TEAMS_NOT_NAMES = new Set([
    "muted", "unmuted", "mute", "unmute", "camera off", "video off", "pinned", "spotlighted", "organizer",
    "organiser", "presenter", "attendee", "raised hand", "hand raised", "speaking", "more options", "unknown user",
    "you", "me", "guest", "external", "unverified", "connecting", "reconnecting", "on hold", "is presenting",
  ]);

  // A name as Teams shows it on a tile, without "(Guest)" and the like. Nothing for a name Teams cut short.
  function cleanTeamsName(text) {
    if (typeof text !== "string") return "";
    let name = text.replace(/\s+/g, " ").trim();
    for (let i = 0; i < 3 && TEAMS_QUALIFIERS.test(name); i++) name = name.replace(TEAMS_QUALIFIERS, "").trim();
    if (/[…]|\.\.\.$/.test(name) || TEAMS_NOT_NAMES.has(name.toLowerCase())) return "";
    return cleanName(name);
  }

  // Whether Teams marks a tile's name as the person at this Mac.
  function isTeamsSelf(text) {
    return typeof text === "string" && /\(you\)\s*$/i.test(text.trim());
  }

  // The name at the start of a tile's label, such as "Ana Lee, muted, video on".
  function nameInTeamsLabel(label) {
    if (typeof label !== "string") return "";
    return cleanTeamsName(label.split(",")[0]);
  }

  // A label Teams on the web puts on someone else's share, such as "Ana Lee is presenting" or "Ana Lee is sharing".
  // The person's own share is known from the page itself, so a label about "you" doesn't count.
  function isTeamsPresentingLabel(label) {
    if (typeof label !== "string") return false;
    const text = label.replace(/\s+/g, " ").trim();
    if (/^(you|you're|you are)\b/i.test(text)) return false;
    return /\bis (presenting|sharing)\b/i.test(text);
  }

  // Meet names a presentation's tile after its presenter, as "Ana Lee (Presentation)", and some layouts say
  // "Ana Lee is presenting".
  function isPresentationText(text) {
    if (typeof text !== "string") return false;
    return /\(presentation\)/i.test(text) || /\bis presenting\b/i.test(text);
  }

  // What the page tells OmanAI about screen shares. `own` is the person's own share, from share-hook.js. Before the
  // page has seen any share, "unknown": then OmanAI can't tell a call without shares from a Meet page it can't read,
  // and goes by the text in the call's window.
  function shareMessage(own, othersPresenting, seen, meeting) {
    const live = !!(own && own.live);
    const presenting = live ? "self" : othersPresenting ? "others" : seen ? "none" : "unknown";
    return { type: "share", presenting, surface: live ? own.surface || null : null, meeting: meeting || null };
  }

  function meetingCode(path) {
    const match = /([a-z]{3}-[a-z]{4}-[a-z]{3})/.exec(path || "");
    return match ? match[1] : null;
  }

  return {
    cleanName, nameInLabel, ChangeCounter, StretchTracker, meetingCode, isPresentationText, shareMessage,
    cleanTeamsName, isTeamsSelf, nameInTeamsLabel, isTeamsPresentingLabel, GAP_MS, SHORTEST_MS, WINDOW_MS,
  };
})();

if (typeof module !== "undefined") module.exports = OmanSpeaking;

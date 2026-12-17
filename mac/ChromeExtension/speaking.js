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

  // The name Meet gives a presentation's tile, such as "Ana Lee (Presentation)", "Ana Lee (Your presentation)" or
  // "Ana Lee is presenting". A presentation never speaks: its tile changes with the slides.
  function isPresentationName(text) {
    if (typeof text !== "string") return false;
    const name = text.replace(/\s+/g, " ").trim();
    return /\((your )?presentation\)$/i.test(name) || /\bis presenting$/i.test(name) || /^you are presenting\b/i.test(name);
  }

  // Text on a tile that makes it a presentation's, even where Meet puts the name and "(Presentation)" apart.
  function isPresentationTileText(text) {
    return typeof text === "string" && /\((your\s+)?presentation\)/i.test(text);
  }

  function cleanName(text) {
    if (typeof text !== "string") return "";
    if (isPresentationName(text)) return "";
    let name = text.replace(/\s+/g, " ").trim();
    name = name.replace(/\s*\(you\)$/i, "").trim();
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

  // Whether the call's tiles can be read now. `shown` is whether they are on screen: the tab in front and the call not
  // in Meet's picture-in-picture window, which leaves a placeholder in the tab. Each time they show again, Meet redraws
  // every tile at once, which reads as everyone speaking, so they are left alone for `quietMs`.
  class TileView {
    constructor(quietMs) {
      this.quietMs = quietMs;
      this.quietUntil = 0;
      this.shown = false;
    }
    readable(now, shown) {
      if (shown && !this.shown) this.quietUntil = now + this.quietMs;
      this.shown = shown;
      return shown && now >= this.quietUntil;
    }
  }

  // How loud a sound stream must be to count as someone speaking: about -40 dBov, as the browser gives levels from 0
  // to 1. Two streams at once are told apart when the quieter is under half the louder.
  const LOUD = 0.01;
  // A stream is taken for a tile once they were heard together this many quarter seconds, and most of the times the
  // stream was heard alone with one tile speaking.
  const VOTES_LEAST = 8;
  const VOTES_SHARE = 0.6;

  // The sources of the call's sound loud enough to be speech, loudest first. `heard` is what audio-hook.js reports:
  // [{ source, level }].
  function loudSources(heard) {
    if (!Array.isArray(heard)) return [];
    return heard
      .filter((item) => item && typeof item.source === "number" && typeof item.level === "number" && item.level >= LOUD)
      .sort((a, b) => b.level - a.level)
      .map((item) => item.source);
  }

  // The one source clearly louder than the rest, or null.
  function clearlyLoudest(heard) {
    if (!Array.isArray(heard)) return null;
    const sorted = heard
      .filter((item) => item && typeof item.source === "number" && typeof item.level === "number")
      .sort((a, b) => b.level - a.level);
    if (sorted.length === 0 || sorted[0].level < LOUD) return null;
    if (sorted.length > 1 && sorted[1].level >= sorted[0].level / 2) return null;
    return sorted[0].source;
  }

  // Learns which tile each of the call's sound sources is: while the tab is in front, a source heard alone while one
  // tile speaks counts for that tile. Meet gives each person a source of their own for the call.
  class VoiceMatcher {
    constructor() {
      this.votes = new Map();
    }
    // `heard` as audio-hook.js reported it about when the tiles showed `keys` speaking.
    learn(heard, keys) {
      if (!Array.isArray(keys) || keys.length !== 1) return;
      const source = clearlyLoudest(heard);
      if (source === null) return;
      const counts = this.votes.get(source) || new Map();
      counts.set(keys[0], (counts.get(keys[0]) || 0) + 1);
      this.votes.set(source, counts);
    }
    // The tile's key a source is, once clear, or null.
    keyOf(source) {
      const counts = this.votes.get(source);
      if (!counts) return null;
      let best = null;
      let most = 0;
      let total = 0;
      for (const [key, count] of counts) {
        total += count;
        if (count > most) {
          best = key;
          most = count;
        }
      }
      return most >= VOTES_LEAST && most >= VOTES_SHARE * total ? best : null;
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

  // What the page tells OmanAI about screen shares. `own` is the person's own share, from share-hook.js. `seen` is
  // whether the page could tell: in Meet once it shows the call's tiles or any share. Before, "unknown": then OmanAI
  // can't tell a call without shares from a page it can't read.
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
    isPresentationName, isPresentationTileText, loudSources, clearlyLoudest, VoiceMatcher, LOUD, VOTES_LEAST,
    TileView,
  };
})();

if (typeof module !== "undefined") module.exports = OmanSpeaking;

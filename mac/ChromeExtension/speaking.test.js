// node --test mac/ChromeExtension/*.test.js
"use strict";
const test = require("node:test");
const assert = require("node:assert");
const S = require("./speaking.js");

test("names are cleaned and labels left out", () => {
  assert.equal(S.cleanName("  Ana   Lee "), "Ana Lee");
  assert.equal(S.cleanName("Ana Lee (You)"), "Ana Lee");
  assert.equal(S.cleanName("mic_off"), "");
  assert.equal(S.cleanName("more_vert"), "");
  assert.equal(S.cleanName("You"), "");
  assert.equal(S.cleanName("12"), "");
  assert.equal(S.cleanName("x".repeat(81)), "");
  assert.equal(S.nameInLabel("More options for Ana Lee"), "Ana Lee");
  assert.equal(S.nameInLabel("Pin Ana Lee"), "");
});

test("a tile changing often is speaking, a single change isn't", () => {
  const counter = new S.ChangeCounter();
  counter.note("a", 0);
  counter.note("b", 0);
  counter.note("a", 150);
  counter.note("a", 300);
  assert.deepEqual(counter.speaking(350), ["a"]);
  assert.deepEqual(counter.speaking(2000), []);
});

test("speaking turns into stretches, short pauses joined", () => {
  const tracker = new S.StretchTracker();
  const ana = new Map([["a", { name: "Ana", self: false }]]);
  const none = new Map();
  let ended = [];
  for (let t = 0; t <= 2000; t += 250) ended = ended.concat(tracker.update(t, ana));
  ended = ended.concat(tracker.update(2250, none)); // a short pause
  for (let t = 2500; t <= 3000; t += 250) ended = ended.concat(tracker.update(t, ana));
  assert.deepEqual(ended, []);
  for (let t = 3250; t <= 4500; t += 250) ended = ended.concat(tracker.update(t, none));
  assert.deepEqual(ended, [{ name: "Ana", self: false, start: 0, end: 3000 }]);
});

test("a blip is left out, and a nameless tile gives nothing", () => {
  const tracker = new S.StretchTracker();
  let ended = tracker.update(0, new Map([["a", { name: "Ana" }], ["b", { name: "" }]]));
  ended = ended.concat(tracker.update(250, new Map([["b", { name: "" }]])));
  ended = ended.concat(tracker.update(5000, new Map()));
  assert.deepEqual(ended, []);
});

test("leaving the call ends every stretch", () => {
  const tracker = new S.StretchTracker();
  tracker.update(0, new Map([["a", { name: "Ana", self: true }]]));
  tracker.update(1000, new Map([["a", { name: "Ana", self: true }]]));
  assert.deepEqual(tracker.finish(), [{ name: "Ana", self: true, start: 0, end: 1000 }]);
});

test("the meeting's code is read from the address", () => {
  assert.equal(S.meetingCode("/abc-defg-hij"), "abc-defg-hij");
  assert.equal(S.meetingCode("/landing"), null);
});

test("a presentation is read from Meet's labels", () => {
  assert.equal(S.isPresentationText("Ana Lee (Presentation)"), true);
  assert.equal(S.isPresentationText("Ana Lee is presenting"), true);
  assert.equal(S.isPresentationText("Present now"), false);
  assert.equal(S.isPresentationText("Stop presenting"), false);
  assert.equal(S.isPresentationText(null), false);
});

test("the share OmanAI is told of", () => {
  const meeting = "abc-defg-hij";
  assert.deepEqual(S.shareMessage({ live: false }, false, false, meeting),
    { type: "share", presenting: "unknown", surface: null, meeting });
  assert.deepEqual(S.shareMessage({ live: false }, false, true, meeting),
    { type: "share", presenting: "none", surface: null, meeting });
  assert.deepEqual(S.shareMessage({ live: false }, true, true, meeting),
    { type: "share", presenting: "others", surface: null, meeting });
  assert.deepEqual(S.shareMessage({ live: true, surface: "window" }, true, true, meeting),
    { type: "share", presenting: "self", surface: "window", meeting });
  assert.deepEqual(S.shareMessage({ live: true }, false, true, null),
    { type: "share", presenting: "self", surface: null, meeting: null });
});

test("Teams names lose what Teams adds to them", () => {
  assert.equal(S.cleanTeamsName("Ana Lee (Guest)"), "Ana Lee");
  assert.equal(S.cleanTeamsName("Ana Lee (External) (Unverified)"), "Ana Lee");
  assert.equal(S.cleanTeamsName(" Ana  Lee "), "Ana Lee");
  assert.equal(S.cleanTeamsName("Muted"), "");
  assert.equal(S.cleanTeamsName("Ana L…"), "");
  assert.equal(S.cleanTeamsName("Unknown user"), "");
  assert.equal(S.nameInTeamsLabel("Ana Lee, muted, video on"), "Ana Lee");
  assert.equal(S.nameInTeamsLabel("More options"), "");
  assert.equal(S.isTeamsSelf("Ana Lee (You)"), true);
  assert.equal(S.isTeamsSelf("Ana Lee"), false);
});

test("someone else's share in Teams is read only from a label that says so", () => {
  assert.equal(S.isTeamsPresentingLabel("Ana Lee is presenting"), true);
  assert.equal(S.isTeamsPresentingLabel("Ana Lee is sharing their screen"), true);
  assert.equal(S.isTeamsPresentingLabel("You're presenting"), false);
  assert.equal(S.isTeamsPresentingLabel("You are sharing your screen"), false);
  assert.equal(S.isTeamsPresentingLabel("Share content"), false);
  assert.equal(S.isTeamsPresentingLabel(null), false);
  // Teams never says "none", so OmanAI keeps reading the call's window when it can't tell.
  assert.deepEqual(S.shareMessage({ live: false }, false, false, null),
    { type: "share", presenting: "unknown", surface: null, meeting: null });
  assert.deepEqual(S.shareMessage({ live: true, surface: "browser" }, false, false, null),
    { type: "share", presenting: "self", surface: "browser", meeting: null });
});

test("a raised hand's number or a status is never a Teams name", () => {
  assert.equal(S.cleanTeamsName("1"), "");
  assert.equal(S.cleanTeamsName("Leaving..."), "");
  assert.equal(S.cleanTeamsName("Connecting"), "");
});

test("a presentation's tile is never a speaker", () => {
  assert.equal(S.cleanName("Ana Lee (Presentation)"), "");
  assert.equal(S.cleanName("Ana Lee (Your presentation)"), "");
  assert.equal(S.cleanName("Ana Lee is presenting"), "");
  assert.equal(S.nameInLabel("More options for Ana Lee (Presentation)"), "");
  assert.equal(S.isPresentationTileText("Ana Lee(Presentation)more_vert"), true);
  assert.equal(S.isPresentationTileText("Ana Lee (Your  presentation)"), true);
  assert.equal(S.isPresentationTileText("Ana Lee present_to_all"), false);
  assert.equal(S.isPresentationTileText(null), false);
});

test("the call's loud sound sources, loudest first", () => {
  const heard = [{ source: 1, level: 0.02 }, { source: 2, level: 0.3 }, { source: 3, level: 0.001 }, { source: "4", level: 1 }];
  assert.deepEqual(S.loudSources(heard), [2, 1]);
  assert.deepEqual(S.loudSources(null), []);
  assert.equal(S.clearlyLoudest(heard), 2);
  assert.equal(S.clearlyLoudest([{ source: 1, level: 0.2 }, { source: 2, level: 0.15 }]), null, "Two people at once");
  assert.equal(S.clearlyLoudest([{ source: 1, level: 0.005 }]), null, "Too quiet for speech");
  assert.equal(S.clearlyLoudest([]), null);
});

test("each sound source is matched to the tile seen speaking with it", () => {
  const matcher = new S.VoiceMatcher();
  const ana = [{ source: 11, level: 0.2 }];
  const ben = [{ source: 22, level: 0.1 }, { source: 11, level: 0.002 }];
  for (let i = 0; i < S.VOTES_LEAST - 1; i++) {
    matcher.learn(ana, ["tile-a"]);
    matcher.learn(ben, ["tile-b"]);
  }
  assert.equal(matcher.keyOf(11), null, "Not heard together long enough yet");
  matcher.learn(ana, ["tile-a"]);
  matcher.learn(ben, ["tile-b"]);
  assert.equal(matcher.keyOf(11), "tile-a");
  assert.equal(matcher.keyOf(22), "tile-b");
  assert.equal(matcher.keyOf(33), null);

  // Two tiles at once, or two loud sources at once, teach nothing.
  matcher.learn(ana, ["tile-a", "tile-b"]);
  matcher.learn([{ source: 11, level: 0.2 }, { source: 22, level: 0.2 }], ["tile-b"]);
  assert.equal(matcher.keyOf(11), "tile-a");

  // A source heard with different tiles as often is no one's.
  const mixed = new S.VoiceMatcher();
  for (let i = 0; i < 10; i++) {
    mixed.learn(ana, ["tile-a"]);
    mixed.learn(ana, ["tile-b"]);
  }
  assert.equal(mixed.keyOf(11), null);
});

test("tiles are read once Meet's redraw after they show again has settled", () => {
  const view = new S.TileView(1500);
  assert.equal(view.readable(0, true), false, "Just shown");
  assert.equal(view.readable(1499, true), false);
  assert.equal(view.readable(1500, true), true);
  // The tab in the background, or the call in Meet's picture-in-picture window.
  assert.equal(view.readable(2000, false), false);
  assert.equal(view.readable(100000, false), false);
  assert.equal(view.readable(100100, true), false, "Shown again");
  assert.equal(view.readable(101600, true), true);
});

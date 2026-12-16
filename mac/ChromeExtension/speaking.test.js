// node --test mac/ChromeExtension/*.test.js
"use strict";
const test = require("node:test");
const assert = require("node:assert");
const S = require("./speaking.js");

test("names are cleaned and labels left out", () => {
  assert.equal(S.cleanName("  Ana   Lee "), "Ana Lee");
  assert.equal(S.cleanName("Ana Lee (Presentation)"), "Ana Lee");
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

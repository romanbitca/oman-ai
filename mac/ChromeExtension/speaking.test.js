// node --test mac/ChromeExtension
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

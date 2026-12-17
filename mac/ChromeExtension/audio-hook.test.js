// node --test mac/ChromeExtension/*.test.js
"use strict";
const test = require("node:test");
const assert = require("node:assert");
const A = require("./audio-hook.js");

test("a sound stream carries the person whose sound came last, and how loud", () => {
  const seen = new Map();
  const contributing = [
    { source: 11, timestamp: 1000, audioLevel: 0.3 },
    { source: 22, timestamp: 1200, audioLevel: 0.05 },
  ];
  assert.deepEqual(A.current(contributing, [], seen, undefined), { source: 22, level: 0.05 });
  assert.equal(A.current(contributing, [], seen, undefined), null, "No new sound since the last look");
  contributing[1].timestamp = 1450;
  assert.deepEqual(A.current(contributing, [], seen, undefined), { source: 22, level: 0.05 });
});

test("without the person's own level, the stream's is used, then its statistics", () => {
  const seen = new Map();
  assert.deepEqual(A.current([{ source: 5, timestamp: 1 }], [{ source: 900, audioLevel: 0.2 }], seen, 0.4),
    { source: 5, level: 0.2 });
  assert.deepEqual(A.current([{ source: 5, timestamp: 2 }], [{ source: 900 }], seen, 0.4), { source: 5, level: 0.4 });
  assert.equal(A.current([{ source: 5, timestamp: 3 }], [], seen, undefined), null, "No level at all");
  assert.equal(A.current([], [{ source: 900, audioLevel: 0.2 }], seen, undefined), null, "No person named");
  assert.equal(A.lacksLevel([{ source: 5 }], [{ source: 900 }]), true);
  assert.equal(A.lacksLevel([{ source: 5 }], [{ source: 900, audioLevel: 0 }]), false);
});

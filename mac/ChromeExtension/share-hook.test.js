// node --test mac/ChromeExtension/*.test.js
"use strict";
const test = require("node:test");
const assert = require("node:assert");
const H = require("./share-hook.js");

test("pictures of a share are at most 1,920 pixels on the long edge", () => {
  assert.deepEqual(H.frameSize(3840, 2160, 1920), { width: 1920, height: 1080 });
  assert.deepEqual(H.frameSize(1000, 3000, 1920), { width: 640, height: 1920 });
  assert.deepEqual(H.frameSize(800, 600, 1920), { width: 800, height: 600 });
  assert.equal(H.frameSize(0, 600, 1920), null);
});

test("only a shared window or tab is pictured, never the whole screen", () => {
  assert.equal(H.picturable("window"), true);
  assert.equal(H.picturable("browser"), true);
  assert.equal(H.picturable("monitor"), false);
  assert.equal(H.picturable(undefined), false);
  assert.ok(H.LARGEST_BYTES <= 600000);
});

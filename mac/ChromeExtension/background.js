// Passes the Meet and Teams pages' speech and screen shares to OmanAI's helper, which Chrome starts through native
// messaging. The helper only writes them beside OmanAI's database on this Mac.
"use strict";

const HOST = "com.romanbitca.oman.meet";
let port = null;
// Whether OmanAI wants pictures of each tab's own shared window or tab, as its helper last answered.
const framesWanted = new Map();

function connect() {
  if (port) return port;
  try {
    port = chrome.runtime.connectNative(HOST);
  } catch {
    port = null;
    return null;
  }
  port.onMessage.addListener((message) => {
    if (message && message.type === "share" && typeof message.tab === "number") {
      framesWanted.set(message.tab, message.frames === true);
    }
  });
  port.onDisconnect.addListener(() => {
    // OmanAI isn't installed, or its helper's manifest isn't in this browser: Settings › Meetings in OmanAI writes it.
    void chrome.runtime.lastError;
    port = null;
  });
  port.postMessage({ type: "hello", version: chrome.runtime.getManifest().version });
  return port;
}

chrome.runtime.onMessage.addListener((message, sender, sendResponse) => {
  if (sender.id !== chrome.runtime.id || !message || typeof message.type !== "string") return;
  const target = connect();
  if (!target) return;
  const tab = sender.tab && typeof sender.tab.id === "number" ? sender.tab.id : null;
  if (message.type === "speech" && Array.isArray(message.items)) {
    target.postMessage({ type: "speech", items: message.items.slice(0, 500) });
  } else if (message.type === "share" && tab !== null) {
    target.postMessage({
      type: "share", tab, presenting: message.presenting, surface: message.surface, meeting: message.meeting,
    });
    sendResponse({ frames: framesWanted.get(tab) === true });
  } else if (message.type === "share-frame" && tab !== null && typeof message.jpeg === "string") {
    target.postMessage({ type: "share-frame", tab, jpeg: message.jpeg });
  }
});

chrome.tabs.onRemoved.addListener((tab) => framesWanted.delete(tab));

chrome.runtime.onInstalled.addListener(() => connect());
chrome.runtime.onStartup.addListener(() => connect());

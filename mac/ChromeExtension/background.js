// Passes the Meet page's speech to OmanAI's helper, which Chrome starts through native messaging. The helper only
// writes it beside OmanAI's database on this Mac.
"use strict";

const HOST = "com.romanbitca.oman.meet";
let port = null;

function connect() {
  if (port) return port;
  try {
    port = chrome.runtime.connectNative(HOST);
  } catch {
    port = null;
    return null;
  }
  port.onDisconnect.addListener(() => {
    // OmanAI isn't installed, or its helper's manifest isn't in this browser: Settings › Meetings in OmanAI writes it.
    void chrome.runtime.lastError;
    port = null;
  });
  port.postMessage({ type: "hello", version: chrome.runtime.getManifest().version });
  return port;
}

chrome.runtime.onMessage.addListener((message, sender) => {
  if (sender.id !== chrome.runtime.id || !message || typeof message.type !== "string") return;
  const target = connect();
  if (!target) return;
  if (message.type === "speech" && Array.isArray(message.items)) {
    target.postMessage({ type: "speech", items: message.items.slice(0, 500) });
  }
});

chrome.runtime.onInstalled.addListener(() => connect());
chrome.runtime.onStartup.addListener(() => connect());

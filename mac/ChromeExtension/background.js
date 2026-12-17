// Passes the Meet and Teams pages' speech and screen shares to OmanAI's helper, which Chrome starts through native
// messaging. The helper only writes them beside OmanAI's database on this Mac.
"use strict";

const HOST = "com.romanbitca.oman.meet";
let port = null;
// Whether OmanAI wants pictures of each tab's own shared window or tab, as its helper last answered.
const framesWanted = new Map();

// OmanAI copies a newer version of this extension into its folder when it updates. The browser keeps running the old
// one until the extension is reloaded, which this does by itself, but only while no Meet or Teams page is open: a
// page keeps the old version's scripts until it is opened again. The pages say they are open every minute.
const PAGE_QUIET_MS = 3 * 60 * 1000;
const CHECK_MS = 60 * 1000;
const startedAt = Date.now();
const pages = new Map();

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
    // An OmanAI updated since the helper started ends it too; the next message starts the new one.
    void chrome.runtime.lastError;
    port = null;
  });
  port.postMessage({ type: "hello", version: chrome.runtime.getManifest().version });
  return port;
}

// Whether the extension's folder holds another version than the one running.
async function updatedOnDisk() {
  try {
    const response = await fetch(chrome.runtime.getURL("manifest.json"), { cache: "no-store" });
    const manifest = await response.json();
    return typeof manifest.version === "string" && manifest.version !== chrome.runtime.getManifest().version;
  } catch {
    // OmanAI may be copying the folder right now; the next check sees it.
    return false;
  }
}

async function reloadIfUpdated() {
  const now = Date.now();
  // Until every open page had time to say so, a page may be open that hasn't.
  if (now - startedAt < PAGE_QUIET_MS) return;
  for (const [tab, heard] of pages) {
    if (now - heard >= PAGE_QUIET_MS) pages.delete(tab);
  }
  if (pages.size > 0) return;
  if (await updatedOnDisk()) chrome.runtime.reload();
}

chrome.runtime.onMessage.addListener((message, sender, sendResponse) => {
  if (sender.id !== chrome.runtime.id || !message || typeof message.type !== "string") return;
  const tab = sender.tab && typeof sender.tab.id === "number" ? sender.tab.id : null;
  if (message.type === "bye") {
    if (tab !== null) pages.delete(tab);
    return;
  }
  if (tab !== null) pages.set(tab, Date.now());
  if (message.type === "alive") return;
  const target = connect();
  if (!target) return;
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

chrome.tabs.onRemoved.addListener((tab) => {
  framesWanted.delete(tab);
  pages.delete(tab);
});

chrome.runtime.onInstalled.addListener(() => connect());
chrome.runtime.onStartup.addListener(() => connect());
setInterval(reloadIfUpdated, CHECK_MS);

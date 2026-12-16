// Runs in the Meet or Teams page itself, before the page's own scripts, to see the person's own screen share: both
// start it with getDisplayMedia. It tells OmanAI's content script (meet.js or teams.js) when a share starts and
// stops, and what the browser shares: a window, a tab ("browser") or the whole screen ("monitor"). Only a shared
// window or tab is ever pictured, when the content script asks, which it does only while OmanAI records. The whole
// screen never is. Nothing here leaves the Mac.
"use strict";

(function () {
  // The pictures stay below what OmanAI's helper takes: at most 600,000 bytes of JPEG.
  const LARGEST_BYTES = 600000;
  const TRIES = [
    { longest: 1920, quality: 0.7 },
    { longest: 1280, quality: 0.6 },
  ];

  function frameSize(width, height, longest) {
    if (!(width > 0) || !(height > 0)) return null;
    const scale = Math.min(1, longest / Math.max(width, height));
    return { width: Math.max(1, Math.round(width * scale)), height: Math.max(1, Math.round(height * scale)) };
  }

  function picturable(surface) {
    return surface === "window" || surface === "browser";
  }

  // Under node, for share-hook.test.js.
  if (typeof window === "undefined") {
    if (typeof module !== "undefined") module.exports = { frameSize, picturable, LARGEST_BYTES };
    return;
  }

  // The prototype's, so a call through it or through navigator.mediaDevices both pass here.
  const prototype = typeof MediaDevices === "function" ? MediaDevices.prototype : null;
  if (!prototype || typeof prototype.getDisplayMedia !== "function") return;
  const original = prototype.getDisplayMedia;
  let shared = null;
  let said = "";
  let video = null;
  let busy = false;

  function isLive() {
    return !!shared && shared.track.readyState === "live";
  }

  // Tells the content script the share as it is now, when it changed. The page stopping its own track fires no
  // event, so this is also asked every second.
  function announce() {
    const live = isLive();
    const detail = JSON.stringify({ live, surface: live ? shared.surface : null });
    if (detail === said) return;
    said = detail;
    if (!live && video) {
      video.srcObject = null;
      video = null;
    }
    document.dispatchEvent(new CustomEvent("omanai-own-share", { detail }));
  }

  prototype.getDisplayMedia = async function (...args) {
    const stream = await original.apply(this, args);
    try {
      const track = stream.getVideoTracks()[0];
      if (track) {
        const settings = typeof track.getSettings === "function" ? track.getSettings() : {};
        const surface = typeof settings.displaySurface === "string" ? settings.displaySurface : null;
        shared = { track, surface };
        track.addEventListener("ended", announce);
        announce();
      }
    } catch {
      // The share goes on as the page asked; OmanAI only doesn't see it.
    }
    return stream;
  };

  setInterval(announce, 1000);

  function encode(canvas, quality) {
    return new Promise((resolve) => canvas.toBlob(resolve, "image/jpeg", quality));
  }

  function base64(blob) {
    return new Promise((resolve) => {
      const reader = new FileReader();
      reader.onload = () => {
        const text = typeof reader.result === "string" ? reader.result : "";
        resolve(text.slice(text.indexOf(",") + 1));
      };
      reader.onerror = () => resolve("");
      reader.readAsDataURL(blob);
    });
  }

  // The newest frame of the share: from a video element playing the same track, or, where that has none yet, as
  // with a tab in the background, from ImageCapture, which a still window may keep waiting, so it gets 3 seconds.
  async function frame() {
    if (!video) {
      video = document.createElement("video");
      video.muted = true;
      video.playsInline = true;
      // The same track, not a copy: a copy would keep the share going after the page stops it.
      video.srcObject = new MediaStream([shared.track]);
      await video.play().catch(() => {});
    }
    if (video.videoWidth > 0 && video.videoHeight > 0) {
      return { source: video, width: video.videoWidth, height: video.videoHeight };
    }
    if (typeof ImageCapture !== "function") return null;
    const bitmap = await Promise.race([
      new ImageCapture(shared.track).grabFrame().catch(() => null),
      new Promise((resolve) => setTimeout(() => resolve(null), 3000)),
    ]);
    return bitmap ? { source: bitmap, width: bitmap.width, height: bitmap.height } : null;
  }

  // A picture of the shared window or tab, from the share itself, so it is what the others see even when the
  // window is behind another.
  async function grab() {
    if (!isLive() || !picturable(shared.surface)) return "";
    const found = await frame();
    if (!found) return "";
    for (const attempt of TRIES) {
      const size = frameSize(found.width, found.height, attempt.longest);
      if (!size) return "";
      const canvas = document.createElement("canvas");
      canvas.width = size.width;
      canvas.height = size.height;
      const context = canvas.getContext("2d");
      if (!context) return "";
      context.drawImage(found.source, 0, 0, size.width, size.height);
      const blob = await encode(canvas, attempt.quality);
      if (blob && blob.size <= LARGEST_BYTES) return base64(blob);
    }
    return "";
  }

  document.addEventListener("omanai-frame-request", async () => {
    if (busy) return;
    busy = true;
    try {
      const jpeg = await grab();
      if (jpeg) document.dispatchEvent(new CustomEvent("omanai-frame", { detail: JSON.stringify({ jpeg }) }));
    } catch {
      // No picture this time.
    } finally {
      busy = false;
    }
  });
})();

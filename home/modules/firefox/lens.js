// Chrome-style "Search with Google Lens": right-click anywhere -> drag over an
// area -> results open in a new tab. Runs as privileged autoconfig code, so it
// also works where extensions are locked out (PDF viewer, about: pages, AMO).
// The selection overlay lives in the browser UI on top of the tab, and the
// capture uses WindowGlobalParent.drawSnapshot, which (unlike the extension
// captureVisibleTab API) doesn't blur privileged pages.
try {
  const LENS_UPLOAD = "https://lens.google.com/v3/upload?ep=ccm&s=&st=";
  const XHTML = "http://www.w3.org/1999/xhtml";

  async function captureArea(win, browser, sel, cssRect) {
    const wgp = browser.browsingContext.currentWindowGlobal;
    const dpr = win.devicePixelRatio;
    const zoom = win.ZoomManager.getZoomForBrowser(browser);
    // null rect = the visible viewport. Output is in device pixels, so scale
    // the selection (chrome CSS px) by DPR to crop.
    const shot = await wgp.drawSnapshot(null, dpr * zoom, "white");
    const kx = shot.width / cssRect.width;
    const ky = shot.height / cssRect.height;
    const sx = Math.round(sel.x * kx);
    const sy = Math.round(sel.y * ky);
    const sw = Math.max(1, Math.round(sel.w * kx));
    const sh = Math.max(1, Math.round(sel.h * ky));
    const canvas = new win.OffscreenCanvas(sw, sh);
    canvas.getContext("2d").drawImage(shot, sx, sy, sw, sh, 0, 0, sw, sh);
    shot.close();
    const blob = await canvas.convertToBlob({ type: "image/png" });
    return { bytes: new Uint8Array(await blob.arrayBuffer()), w: sw, h: sh };
  }

  function openLens(win, img) {
    const boundary = "----mtswLens" + Math.random().toString(36).slice(2);
    // The autoconfig sandbox has no TextEncoder; borrow the window's.
    const enc = new win.TextEncoder();
    // No template literals or backslash escapes in this file: nixpkgs writes
    // mozilla.cfg through the shell, which would mangle them.
    const NL = String.fromCharCode(13, 10);
    const head = enc.encode(
      "--" + boundary + NL +
        'Content-Disposition: form-data; name="encoded_image"; filename="image.png"' + NL +
        "Content-Type: image/png" + NL + NL
    );
    const tail = enc.encode(
      NL + "--" + boundary + NL +
        'Content-Disposition: form-data; name="processed_image_dimensions"' + NL + NL +
        img.w + "," + img.h + NL + "--" + boundary + "--" + NL
    );
    const body = new Uint8Array(head.length + img.bytes.length + tail.length);
    body.set(head, 0);
    body.set(img.bytes, head.length);
    body.set(tail, head.length + img.bytes.length);

    const data = Components.classes["@mozilla.org/io/arraybuffer-input-stream;1"]
      .createInstance(Components.interfaces.nsIArrayBufferInputStream);
    data.setData(body.buffer, 0, body.length);
    const post = Components.classes["@mozilla.org/network/mime-input-stream;1"]
      .createInstance(Components.interfaces.nsIMIMEInputStream);
    post.addHeader("Content-Type", "multipart/form-data; boundary=" + boundary);
    post.setData(data);

    win.openTrustedLinkIn(LENS_UPLOAD + Date.now(), "tab", {
      postData: post,
      inBackground: false,
      relatedToCurrent: true,
      triggeringPrincipal: Services.scriptSecurityManager.getSystemPrincipal(),
    });
  }

  function startSelection(win) {
    const doc = win.document;
    const browser = win.gBrowser.selectedBrowser;
    const r = browser.getBoundingClientRect();
    const cssRect = { width: r.width, height: r.height };

    const overlay = doc.createElementNS(XHTML, "div");
    overlay.tabIndex = -1;
    Object.assign(overlay.style, {
      position: "fixed",
      left: r.left + "px",
      top: r.top + "px",
      width: r.width + "px",
      height: r.height + "px",
      zIndex: "2147483647",
      cursor: "crosshair",
      background: "rgba(0, 0, 0, 0.35)",
      outline: "none",
    });
    const box = doc.createElementNS(XHTML, "div");
    Object.assign(box.style, {
      position: "absolute",
      display: "none",
      border: "2px solid #fff",
      borderRadius: "8px",
      // Undim the selected area by punching it out of the overlay's tint.
      boxShadow: "0 0 0 100vmax rgba(0, 0, 0, 0.35)",
      pointerEvents: "none",
    });
    const hint = doc.createElementNS(XHTML, "div");
    hint.textContent = "Drag to search with Google Lens · Esc to cancel";
    Object.assign(hint.style, {
      position: "absolute",
      top: "16px",
      left: "50%",
      transform: "translateX(-50%)",
      padding: "6px 14px",
      borderRadius: "16px",
      background: "rgba(0, 0, 0, 0.75)",
      color: "#fff",
      font: "menu",
      pointerEvents: "none",
    });
    overlay.append(box, hint);
    doc.documentElement.appendChild(overlay);
    overlay.focus();

    let start = null;
    let sel = null;
    const done = () => {
      overlay.remove();
      win.removeEventListener("resize", done);
      win.removeEventListener("mousemove", onMove, true);
      win.removeEventListener("mouseup", onUp, true);
      win.gBrowser.tabContainer.removeEventListener("TabSelect", done);
    };

    overlay.addEventListener("keydown", (e) => {
      if (e.key === "Escape") {
        e.preventDefault();
        e.stopPropagation();
        done();
      }
    });
    overlay.addEventListener("contextmenu", (e) => {
      e.preventDefault();
      done();
    });
    overlay.addEventListener("mousedown", (e) => {
      if (e.button !== 0) return;
      e.preventDefault();
      start = { x: e.clientX - r.left, y: e.clientY - r.top };
      sel = { x: start.x, y: start.y, w: 0, h: 0 };
      hint.style.display = "none";
      overlay.style.background = "transparent";
      box.style.display = "block";
    });
    // Drag is tracked on the whole window so leaving the tab area mid-drag
    // just clamps the box instead of losing the mouseup.
    function onMove(e) {
      if (!start) return;
      const x = Math.min(Math.max(e.clientX - r.left, 0), r.width);
      const y = Math.min(Math.max(e.clientY - r.top, 0), r.height);
      sel = {
        x: Math.min(start.x, x),
        y: Math.min(start.y, y),
        w: Math.abs(x - start.x),
        h: Math.abs(y - start.y),
      };
      Object.assign(box.style, {
        left: sel.x + "px",
        top: sel.y + "px",
        width: sel.w + "px",
        height: sel.h + "px",
      });
    }
    async function onUp(e) {
      if (e.button !== 0 || !start) return;
      e.preventDefault();
      e.stopPropagation();
      const area = sel;
      done();
      // A click without a real drag cancels, like Escape.
      if (area.w < 8 || area.h < 8) return;
      try {
        openLens(win, await captureArea(win, browser, area, cssRect));
      } catch (err) {
        Components.utils.reportError("Google Lens area search failed: " + err);
      }
    }
    win.addEventListener("resize", done);
    win.addEventListener("mousemove", onMove, true);
    win.addEventListener("mouseup", onUp, true);
    win.gBrowser.tabContainer.addEventListener("TabSelect", done);
  }

  Services.obs.addObserver((win) => {
    const doc = win.document;
    const menu = doc.getElementById("contentAreaContextMenu");
    if (!menu) return;
    const item = doc.createXULElement("menuitem");
    item.id = "context-mtsw-lens-area";
    item.setAttribute("label", "Search with Google Lens");
    item.setAttribute("accesskey", "L");
    item.addEventListener("command", () => {
      // Let the context menu finish closing before covering the tab.
      win.setTimeout(() => startSelection(win), 0);
    });
    // Near the bottom like Chrome: just above "Inspect" (or last).
    const anchor = doc.getElementById("inspect-separator");
    if (anchor) menu.insertBefore(item, anchor);
    else menu.append(item);
  }, "browser-delayed-startup-finished");
} catch (e) {
  Services.console.logStringMessage("Google Lens area search failed to load: " + e);
}

// Applies a new palette while Spotify is running.
//
// colors.css is a link to the file wallbash rewrites on every wallpaper
// change. This re-reads it every 2 s and, when it differs, reloads the
// page's own colors.css sheet in place: same position in the cascade as at
// start-up, so the result is the same as reopening Spotify. Nothing leaves
// the client.
//
// The last outcome is kept in localStorage ("wallbash-live"), readable from
// the profile folder, to tell a stale read from a sheet that did not apply.
(function wallbashLive() {
  // The page address changes as you browse, so a relative "colors.css" can
  // point elsewhere later: always use the root (where index.html is).
  const isColors = (l) => /^\/?colors\.css(\?|$)/.test(l.getAttribute("href") || "");
  const sheet = () => [...document.querySelectorAll("link[rel=stylesheet]")].find(isColors);
  const status = { started: new Date().toISOString(), polls: 0, changes: 0, applied: 0 };
  let last = null;
  let pending = false; // a reload still loading

  function note(fields) {
    Object.assign(status, fields, { at: new Date().toISOString() });
    try {
      localStorage.setItem("wallbash-live", JSON.stringify(status));
    } catch (_) {
      // storage full or blocked: only the record is lost
    }
  }

  // A fresh <link> next to the old one; the old one goes once the new one
  // has loaded, so the window never shows the default colours in between.
  //
  // While the new sheet takes over, every colour eases across in 0.7 s, the
  // same time the wallpaper takes; the transitions are dropped afterwards so
  // they never slow down hovering or scrolling.
  const FADE_MS = 700;
  function fadeStyle() {
    if (document.getElementById("wallbash-fade")) return;
    const s = document.createElement("style");
    s.id = "wallbash-fade";
    s.textContent = `html.wallbash-fade *, html.wallbash-fade *::before, html.wallbash-fade *::after {
      transition: background-color ${FADE_MS}ms ease, color ${FADE_MS}ms ease,
        border-color ${FADE_MS}ms ease, fill ${FADE_MS}ms ease, stroke ${FADE_MS}ms ease,
        box-shadow ${FADE_MS}ms ease !important;
    }`;
    document.head.appendChild(s);
  }
  let fadeTimer = null;
  function reload(link) {
    pending = true;
    fadeStyle();
    const next = link.cloneNode();
    next.setAttribute("href", `/colors.css?t=${Date.now()}`);
    next.addEventListener("load", () => {
      link.remove();
      clearTimeout(fadeTimer);
      fadeTimer = setTimeout(() => document.documentElement.classList.remove("wallbash-fade"), FADE_MS + 150);
      pending = false;
      note({ applied: status.applied + 1 });
    });
    next.addEventListener("error", () => {
      next.remove();
      document.documentElement.classList.remove("wallbash-fade");
      pending = false;
      note({ error: "sheet reload failed" });
    });
    // transitions on first, so the new sheet is what eases in
    document.documentElement.classList.add("wallbash-fade");
    link.after(next);
  }

  async function poll() {
    if (pending) return;
    const link = sheet();
    if (!link) return note({ error: "colors.css sheet not found" });
    status.polls += 1;
    try {
      const res = await fetch(`/colors.css?t=${Date.now()}`, { cache: "no-store" });
      const css = await res.text();
      // the client's file handler may report status 0; judge by the content
      if (!css.includes("--spice-")) return note({ error: `unexpected reply (${res.status})` });
      if (last === null) note({ status: res.status, length: css.length, error: null });
      else if (css !== last) {
        note({ changes: status.changes + 1, status: res.status, length: css.length, error: null });
        reload(link);
      }
      last = css;
    } catch (e) {
      // the file is briefly missing while wallbash replaces it
      note({ error: String(e).slice(0, 120) });
    }
  }

  poll();
  setInterval(poll, 2000);
  // Timers in a hidden window may be held back: check again as soon as
  // Spotify is shown or focused.
  document.addEventListener("visibilitychange", () => document.hidden || poll());
  window.addEventListener("focus", poll);
})();

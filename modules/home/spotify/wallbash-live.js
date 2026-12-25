// Applies a new palette while Spotify is running.
//
// colors.css is a link to the file wallbash rewrites on every wallpaper
// change. This re-reads it four times a second and, when it differs,
// cross-fades the window into the new --spice-* colours in 0.7 s (the
// time the wallpaper takes), set inline on :root. Spotify's own colour
// tokens are built from these variables, so the whole window changes
// together, in step. Nothing leaves the client.
//
// The last outcome is kept in localStorage ("wallbash-live"), readable from
// the profile folder.
(function wallbashLive() {
  const POLL_MS = 250;
  const FADE_MS = 700;
  const root = document.documentElement;
  const status = { started: new Date().toISOString(), polls: 0, changes: 0, applied: 0 };
  let lastText = null;
  let current = null; // name -> [r, g, b] as shown right now


  function note(fields) {
    Object.assign(status, fields, { at: new Date().toISOString() });
    try {
      localStorage.setItem("wallbash-live", JSON.stringify(status));
    } catch (_) {
      // storage full or blocked: only the record is lost
    }
  }

  // "--spice-main: #472020;" and "--spice-rgb-main: 71,32,32;" -> { main: [71,32,32] }
  function parse(css) {
    const out = {};
    for (const m of css.matchAll(/--spice-(rgb-)?([\w-]+)\s*:\s*([^;]+);/g)) {
      const [, rgb, name, value] = m;
      const v = value.trim();
      let c = null;
      if (rgb) c = v.split(",").map((x) => parseInt(x, 10));
      else if (/^#[0-9a-f]{6}$/i.test(v)) c = [1, 3, 5].map((i) => parseInt(v.slice(i, i + 2), 16));
      if (c && c.length === 3 && c.every((x) => x >= 0 && x <= 255)) out[name] = c;
    }
    return out;
  }

  const hex = (c) => "#" + c.map((x) => Math.round(x).toString(16).padStart(2, "0")).join("");
  function paint(colours) {
    for (const [name, c] of Object.entries(colours)) {
      root.style.setProperty(`--spice-${name}`, hex(c));
      root.style.setProperty(`--spice-rgb-${name}`, c.map(Math.round).join(","));
    }
  }

  // The new colours are set once, inside a view transition: the browser
  // keeps a picture of the window as it was and cross-fades it into the new
  // one on the GPU, so the fade is smooth however big the page is (easing
  // each colour frame by frame re-styles the whole page every frame and
  // stutters).
  function transitionStyle() {
    if (document.getElementById("wallbash-fade")) return;
    const s = document.createElement("style");
    s.id = "wallbash-fade";
    s.textContent = `::view-transition-old(root), ::view-transition-new(root) {
      animation-duration: ${FADE_MS}ms;
      animation-timing-function: cubic-bezier(0.4, 0, 0.2, 1);
    }`;
    document.head.appendChild(s);
  }
  function fadeTo(target) {
    const done = () => {
      current = target;
      note({ applied: status.applied + 1 });
    };
    if (!document.hidden && typeof document.startViewTransition === "function") {
      transitionStyle();
      try {
        const vt = document.startViewTransition(() => paint(target));
        vt.finished.then(done, () => {
          paint(target);
          done();
        });
        return;
      } catch (_) {
        // a transition already running: fall through to a plain change
      }
    }
    paint(target);
    done();
  }

  let busy = false;
  async function poll() {
    if (busy) return;
    busy = true;
    status.polls += 1;
    try {
      const res = await fetch(`/colors.css?t=${Date.now()}`, { cache: "no-store" });
      const css = await res.text();
      // the client's file handler may report status 0; judge by the content
      if (!css.includes("--spice-")) note({ error: `unexpected reply (${res.status})` });
      else if (lastText === null) {
        current = parse(css); // what the sheet already shows at start-up
        note({ status: res.status, length: css.length, error: null, viewTransitions: typeof document.startViewTransition === "function" });
        lastText = css;
      } else if (css !== lastText) {
        note({ changes: status.changes + 1, error: null });
        fadeTo(parse(css));
        lastText = css;
      }
    } catch (e) {
      // the file is briefly missing while wallbash replaces it
      note({ error: String(e).slice(0, 120) });
    }
    busy = false;
  }

  poll();
  setInterval(poll, POLL_MS);
  // Timers in a hidden window may be held back: check again as soon as
  // Spotify is shown or focused.
  document.addEventListener("visibilitychange", () => document.hidden || poll());
  window.addEventListener("focus", poll);
})();

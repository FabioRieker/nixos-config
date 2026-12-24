// Applies a new palette while Spotify is running.
//
// colors.css is a link to the file wallbash rewrites on every wallpaper
// change. This polls it and, when it differs, injects its rules after the
// original sheet so they take precedence. Nothing leaves the client.
(function wallbashLive() {
  const url = "colors.css";
  let last = null;

  async function poll() {
    try {
      // a query string defeats any cache; the client's own file handler may
      // refuse it, so the plain name is the fallback
      let res = await fetch(`${url}?t=${Date.now()}`, { cache: "no-store" });
      if (!res.ok) res = await fetch(url, { cache: "no-store" });
      if (!res.ok) return;
      const css = await res.text();
      if (last !== null && css !== last) {
        let style = document.getElementById("wallbash-live");
        if (!style) {
          style = document.createElement("style");
          style.id = "wallbash-live";
          document.head.appendChild(style);
        }
        style.textContent = css;
      }
      last = css;
    } catch (_) {
      // Ignore: the file is briefly missing while wallbash replaces it.
    }
  }

  poll();
  setInterval(poll, 2000);
})();

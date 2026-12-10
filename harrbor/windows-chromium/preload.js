// Harrbor (Chromium engine, kit 2.33): the slide-down bar, drawn inside the page so it can blur the dashboard behind
// it, like the Gecko build's userChrome.css: a slim translucent bar with the name, minimise, maximise and close that
// slides down when the pointer touches the top edge of the window (a 14 px invisible strip: Windows keeps the outer
// few pixels of a frameless window for resizing, so a thinner strip never sees the pointer) and slides away a moment
// after it leaves. Drag it to move the window, double-click it to maximise.
"use strict";
const { ipcRenderer, contextBridge } = require("electron");

contextBridge.exposeInMainWorld("HarrborApp", { engine: "chromium", info: () => ipcRenderer.invoke("hb-info") });

function bar() {
  if (document.getElementById("harrbor-bar-host") || !document.documentElement) return;
  const host = document.createElement("div");
  host.id = "harrbor-bar-host";
  host.style.cssText = "position:fixed;top:0;left:0;right:0;height:0;z-index:2147483647;";
  const root = host.attachShadow({ mode: "closed" });
  root.innerHTML = `<style>
    .edge { position: fixed; top: 0; left: 0; right: 0; height: 14px; }
    .bar { position: fixed; top: 0; left: 0; right: 0; height: 30px; display: flex; align-items: center;
      background: rgba(16, 12, 24, 0.5); backdrop-filter: blur(18px) saturate(150%); -webkit-backdrop-filter: blur(18px) saturate(150%);
      box-shadow: 0 6px 20px rgba(0, 0, 0, 0.25); color: rgba(255, 255, 255, 0.85); font: 12px system-ui, "Segoe UI", sans-serif;
      opacity: 0; transform: translateY(-100%); transition: transform .18s ease .35s, opacity .18s ease .35s;
      -webkit-app-region: no-drag; user-select: none; pointer-events: none; }
    .bar.show { opacity: 1; transform: none; transition-delay: 0s; -webkit-app-region: drag; pointer-events: auto; }
    .name { padding-left: 12px; letter-spacing: .02em; opacity: .7; flex: 1; }
    button { -webkit-app-region: no-drag; background: transparent; border: 0; color: inherit; height: 30px; width: 46px;
      display: flex; align-items: center; justify-content: center; cursor: default; }
    button:hover { background: rgba(255, 255, 255, 0.1); }
    button.x:hover { background: #c42b1c; color: #fff; }
    svg { width: 10px; height: 10px; stroke: currentColor; fill: none; stroke-width: 1; }
  </style>
  <div class="wrap"><div class="edge"></div><div class="bar"><span class="name">Harrbor</span>
    <button data-w="min" title="Minimise"><svg viewBox="0 0 10 10"><path d="M0 5.5h10"/></svg></button>
    <button data-w="max" title="Maximise"><svg viewBox="0 0 10 10"><rect x=".5" y=".5" width="9" height="9"/></svg></button>
    <button data-w="close" class="x" title="Close"><svg viewBox="0 0 10 10"><path d="M0 0l10 10M10 0L0 10"/></svg></button>
  </div></div>`;
  // Windows hands a drag area's pointer to the system (no hover there), so the bar is only a drag area while shown:
  // the edge strip shows it, and it goes a moment after the pointer is back down in the page
  const barEl = root.querySelector(".bar");
  let hideT = 0;
  root.querySelector(".edge").addEventListener("mouseenter", () => { clearTimeout(hideT); barEl.classList.add("show"); });
  document.addEventListener("mousemove", e => {
    if (!barEl.classList.contains("show") || e.clientY <= 34) { clearTimeout(hideT); return; }
    clearTimeout(hideT); hideT = setTimeout(() => barEl.classList.remove("show"), 450);
  }, { passive: true });
  document.documentElement.addEventListener("mouseleave", () => { clearTimeout(hideT); hideT = setTimeout(() => barEl.classList.remove("show"), 1500); });
  root.querySelectorAll("button").forEach(b => b.addEventListener("click", () => ipcRenderer.send("hb-win", b.dataset.w)));
  root.querySelector(".bar").addEventListener("dblclick", e => { if (!e.target.closest("button")) ipcRenderer.send("hb-win", "max"); });
  const maxIcon = m => { root.querySelector('[data-w="max"] svg').innerHTML = m
    ? '<path d="M2.5 2.5v-2h7v7h-2"/><rect x=".5" y="2.5" width="7" height="7"/>' : '<rect x=".5" y=".5" width="9" height="9"/>'; };
  ipcRenderer.on("hb-max", (e, m) => maxIcon(m));
  ipcRenderer.invoke("hb-info").then(i => { root.querySelector(".name").textContent = i.name || "Harrbor"; maxIcon(i.max); }).catch(() => {});
  document.documentElement.appendChild(host);
}
document.addEventListener("DOMContentLoaded", bar);
// the bar sits on <html>, outside the page's own tree, so the page never removes it; only <html>'s own children are
// watched (watching the whole page would cost speed on every change the dashboard makes)
document.addEventListener("readystatechange", () => {
  bar();
  if (document.documentElement) new MutationObserver(() => { if (!document.getElementById("harrbor-bar-host")) bar(); })
    .observe(document.documentElement, { childList: true });
}, { once: true });

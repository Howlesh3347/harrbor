/* Umbrel Studio v1.13.0  (Updates tab with saved versions and diagnostics, download installers, apps open as windows inside the dashboard, saved copy for instant start, app identity, icon packs and per-icon menu with Umbrel Files picker, app addresses, lighter effects on phones, wallpapers with per-device framing, rotation, transparency and blur, icons, themes, layout, backup)
 * Loaded by the dashboard before Umbrel's own code. It REPLACES things rather than drawing over them:
 * when the dashboard is about to load one of Umbrel's wallpapers, Studio hands it your picture instead,
 * so the original is never downloaded. Restore = Studio stops redirecting.
 * Settings live on the server (/studio/api/config); a copy is kept in this browser so pages start fast.
 */
(function () {
  "use strict";
  // the ?v= this page loaded Studio with (install.sh puts the fingerprint of Studio's files there)
  var LOADED_V = (/[?&]v=([0-9a-f]+)/.exec((document.currentScript && document.currentScript.src) || "") || [])[1] || "";
  // safe mode: add ?studio=off to the address (or ?studio=on to undo) to load the dashboard without Studio
  try {
    var qs = /[?&]studio=(off|on)\b/.exec(location.search);
    if (qs) localStorage.setItem("umbrel-studio-off", qs[1] === "off" ? "1" : "");
    if (localStorage.getItem("umbrel-studio-off") === "1") {
      // safe mode also stops the saved copy, so the next visit comes straight from the server
      if (navigator.serviceWorker) navigator.serviceWorker.getRegistrations().then(function (regs) {
        regs.forEach(function (r) { var w = r.active || r.waiting || r.installing; if (w && /\/studio\/sw\.js/.test(w.scriptURL)) r.unregister(); });
      }).catch(function () {});
      window.UmbrelStudio = { off: true }; return;
    }
  } catch (e) {}
  // kit 2.18.8: an opening animation for each ready-made Harrbor icon (plus the custom logo). Each is the icon itself,
  // drawn in parts that move into place. Inline SVG ids are page-wide, so every id starts with "si".
  var INTRO_ART = {
    original: { name: "Original", svg:
      '<defs><linearGradient id="siSea" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#16324f"/><stop offset="1" stop-color="#0e7c86"/></linearGradient>' +
      '<clipPath id="siClipO"><rect width="512" height="512" rx="112"/></clipPath></defs>' +
      '<g class="si-tile"><g clip-path="url(#siClipO)"><rect width="512" height="512" fill="url(#siSea)"/>' +
      '<rect class="si-o-p1" x="148" y="112" width="56" height="236" rx="16" fill="#f4efe6"/>' +
      '<rect class="si-o-p2" x="308" y="112" width="56" height="236" rx="16" fill="#f4efe6"/>' +
      '<rect class="si-o-walk" x="148" y="206" width="216" height="44" rx="12" fill="#f4efe6"/>' +
      '<g class="si-bob"><path class="si-draw si-d1" pathLength="1" d="M96 372 q40 -30 80 0 t80 0 t80 0 t80 0" fill="none" stroke="#9fe3e6" stroke-width="22" stroke-linecap="round"/>' +
      '<path class="si-draw si-d2" pathLength="1" d="M136 420 q40 -26 80 0 t80 0 t80 0" fill="none" stroke="#9fe3e6" stroke-width="18" stroke-linecap="round" opacity=".6"/></g></g></g>',
      css: ".si-o-p1,.si-o-p2{transform-box:fill-box;transform-origin:50% 100%;animation:si-rise .7s .25s cubic-bezier(.2,.9,.3,1.15) both}.si-o-p2{animation-delay:.4s}" +
        ".si-o-walk{transform-box:fill-box;transform-origin:0 50%;animation:si-growx .5s .85s cubic-bezier(.3,.9,.3,1) both}" },
    beacon: { name: "Beacon", svg:
      '<defs><radialGradient id="siBgB" cx="50%" cy="45%" r="75%"><stop offset="0" stop-color="#2a2040"/><stop offset=".6" stop-color="#110f19"/><stop offset="1" stop-color="#08080b"/></radialGradient>' +
      '<radialGradient id="siGlowB" cx="50%" cy="50%" r="50%"><stop offset="0" stop-color="#ffd166" stop-opacity=".45"/><stop offset="1" stop-color="#ffd166" stop-opacity="0"/></radialGradient></defs>' +
      '<g class="si-tile"><rect width="512" height="512" rx="112" fill="url(#siBgB)"/><circle class="si-b-glow" cx="256" cy="330" r="150" fill="url(#siGlowB)"/>' +
      '<g fill="none" stroke="#ffd166" stroke-linecap="round"><path class="si-draw si-b1" pathLength="1" d="M166 330a90 90 0 0 1 180 0" stroke-width="26"/>' +
      '<path class="si-draw si-b2" pathLength="1" d="M110 330a146 146 0 0 1 292 0" stroke-width="19" opacity=".7"/>' +
      '<path class="si-draw si-b3" pathLength="1" d="M56 330a200 200 0 0 1 400 0" stroke-width="13" opacity=".42"/></g>' +
      '<circle class="si-b-dot" cx="256" cy="330" r="30" fill="#ffd166"/></g>',
      css: ".si-b1{animation-delay:.45s}.si-b2{animation-delay:.6s}.si-b3{animation-delay:.75s}" +
        ".si-b-dot{transform-box:fill-box;transform-origin:center;animation:si-pop .45s .25s cubic-bezier(.2,.9,.3,1.5) both}" +
        ".si-b-glow{transform-box:fill-box;transform-origin:center;animation:si-glowin .8s .3s ease both,si-breathe 1.6s 1.1s ease-in-out infinite}" },
    lighthouse: { name: "Lighthouse", svg:
      '<defs><linearGradient id="siSkyL" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#0d1b33"/><stop offset="1" stop-color="#1f3d63"/></linearGradient>' +
      '<linearGradient id="siBeamR" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#ffd166" stop-opacity=".6"/><stop offset="1" stop-color="#ffd166" stop-opacity="0"/></linearGradient>' +
      '<linearGradient id="siBeamL" x1="1" y1="0" x2="0" y2="0"><stop offset="0" stop-color="#ffd166" stop-opacity=".6"/><stop offset="1" stop-color="#ffd166" stop-opacity="0"/></linearGradient>' +
      '<clipPath id="siClipL"><rect width="512" height="512" rx="112"/></clipPath></defs>' +
      '<g class="si-tile"><g clip-path="url(#siClipL)"><rect width="512" height="512" fill="url(#siSkyL)"/>' +
      '<g class="si-l-beams"><path class="si-l-br" d="M256 150 L480 80 L480 230 Z" fill="url(#siBeamR)"/><path class="si-l-bl" d="M256 150 L32 80 L32 230 Z" fill="url(#siBeamL)"/></g>' +
      '<g class="si-l-tower"><path d="M226 132 h60 l-10 -26 h-40 z" fill="#f4efe6"/><rect class="si-l-lamp" x="222" y="132" width="68" height="40" rx="8"/>' +
      '<path d="M214 172 h84 l22 230 h-128 z" fill="#f4efe6"/><path d="M206 240 h100 l5 46 h-110 z M197 330 h118 l5 46 h-128 z" fill="#d1495b"/></g>' +
      '<path d="M0 420 q30 -20 60 0 q49 -30 98 0 t98 0 t98 0 t98 0 V512 H0 z" fill="#123457" opacity=".95"/>' +
      '<g class="si-bob"><path class="si-draw si-d1" pathLength="1" d="M70 430 q46 -26 92 0 t92 0 t92 0 t92 0" fill="none" stroke="#9fd5ff" stroke-width="12" stroke-linecap="round" opacity=".7"/></g></g></g>',
      css: ".si-l-tower{animation:si-up .8s .2s cubic-bezier(.2,.9,.3,1) both}" +
        ".si-l-lamp{fill:#3a4252;animation:si-lamp .5s 1s ease forwards}" +
        ".si-l-beams{opacity:0;animation:si-fadein .4s 1.1s ease forwards}" +
        ".si-l-br,.si-l-bl{transform-box:view-box;transform-origin:256px 150px;animation:si-sweep 1.6s 1.1s ease-in-out infinite}.si-l-bl{animation-delay:1.9s}" },
    anchor: { name: "Anchor", svg:
      '<defs><linearGradient id="siBgA" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#0b4f55"/><stop offset="1" stop-color="#062a33"/></linearGradient>' +
      '<clipPath id="siClipA"><rect width="512" height="512" rx="112"/></clipPath></defs>' +
      '<g class="si-tile"><g clip-path="url(#siClipA)"><rect width="512" height="512" fill="url(#siBgA)"/>' +
      '<circle class="si-a-ring1" cx="256" cy="400" r="40" fill="none" stroke="#9fe3e6" stroke-width="6"/>' +
      '<g class="si-a-drop"><g class="si-a-swing" fill="none" stroke="#ffd166" stroke-width="30" stroke-linecap="round" stroke-linejoin="round">' +
      '<circle cx="256" cy="128" r="34"/><path d="M256 162 V400"/><path d="M186 214 H326"/><path d="M118 300 Q130 400 256 404 Q382 400 394 300"/>' +
      '<path d="M96 326 L118 296 L146 322 M416 326 L394 296 L366 322"/></g></g></g></g>',
      css: ".si-a-drop{animation:si-drop .75s .2s cubic-bezier(.3,1.2,.5,1) both}" +
        ".si-a-swing{transform-box:view-box;transform-origin:256px 94px;animation:si-swing 1.5s .9s ease-out both}" +
        ".si-a-ring1{transform-box:fill-box;transform-origin:center;opacity:0;animation:si-ripple 1.1s .85s ease-out both}" },
    compass: { name: "Compass", svg:
      '<g class="si-tile"><rect width="512" height="512" rx="112" fill="#14121c"/>' +
      '<circle class="si-draw si-c1" pathLength="1" cx="256" cy="256" r="168" fill="none" stroke="#ffd166" stroke-width="14" opacity=".55" transform="rotate(-90 256 256)"/>' +
      '<circle class="si-draw si-c2" pathLength="1" cx="256" cy="256" r="130" fill="none" stroke="#ffd166" stroke-width="4" opacity=".35" transform="rotate(90 256 256)"/>' +
      '<path class="si-c-cross" d="M70 256 L256 228 L442 256 L256 284 Z" fill="#c9a24a"/>' +
      '<g class="si-c-needle"><path d="M256 70 L290 256 L256 442 L222 256 Z" fill="#ffd166"/><path d="M256 70 L290 256 H222 Z" fill="#fff2c7"/></g>' +
      '<circle cx="256" cy="256" r="20" fill="#14121c" stroke="#ffd166" stroke-width="8"/></g>',
      css: ".si-c1{animation-delay:.25s}.si-c2{animation-delay:.45s}" +
        ".si-c-cross{transform-box:view-box;transform-origin:256px 256px;animation:si-growx .5s .5s cubic-bezier(.3,.9,.3,1) both}" +
        ".si-c-needle{transform-box:view-box;transform-origin:256px 256px;animation:si-spin 1.6s .35s cubic-bezier(.25,.8,.3,1) both}" },
    monogram: { name: "Gold H", svg:
      '<defs><linearGradient id="siGoldM" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#ffe08a"/><stop offset="1" stop-color="#d9a434"/></linearGradient>' +
      '<linearGradient id="siShineM" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#fff" stop-opacity="0"/><stop offset=".5" stop-color="#fff" stop-opacity=".55"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></linearGradient>' +
      '<clipPath id="siClipM"><rect x="150" y="128" width="58" height="256" rx="16"/><rect x="304" y="128" width="58" height="256" rx="16"/><rect x="150" y="228" width="212" height="50" rx="14"/></clipPath></defs>' +
      '<g class="si-tile"><rect width="512" height="512" rx="112" fill="#0e0d14"/>' +
      '<rect class="si-draw si-m-frame" pathLength="1" x="22" y="22" width="468" height="468" rx="94" fill="none" stroke="url(#siGoldM)" stroke-width="10" opacity=".8"/>' +
      '<rect class="si-m-p1" x="150" y="128" width="58" height="256" rx="16" fill="url(#siGoldM)"/>' +
      '<rect class="si-m-p2" x="304" y="128" width="58" height="256" rx="16" fill="url(#siGoldM)"/>' +
      '<rect class="si-m-bar" x="150" y="228" width="212" height="50" rx="14" fill="url(#siGoldM)"/>' +
      '<g clip-path="url(#siClipM)"><rect class="si-m-shine" x="-140" y="100" width="120" height="320" fill="url(#siShineM)" transform="skewX(-20)"/></g></g>',
      css: ".si-m-frame{animation-duration:1.1s;animation-delay:.2s}" +
        ".si-m-p1,.si-m-p2{transform-box:fill-box;transform-origin:50% 100%;animation:si-growy .55s .35s cubic-bezier(.2,.9,.3,1.1) both}.si-m-p2{animation-delay:.5s}" +
        ".si-m-bar{transform-box:fill-box;transform-origin:center;animation:si-growx .45s .85s cubic-bezier(.3,.9,.3,1) both}" +
        ".si-m-shine{animation:si-shine 1s 1.3s ease-in-out both}" },
    sail: { name: "Sunset sail", svg:
      '<defs><linearGradient id="siBgS" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ff9a5a"/><stop offset=".55" stop-color="#e2546a"/><stop offset="1" stop-color="#3b2a6b"/></linearGradient>' +
      '<clipPath id="siClipS"><rect width="512" height="512" rx="112"/></clipPath></defs>' +
      '<g class="si-tile"><g clip-path="url(#siClipS)"><rect width="512" height="512" fill="url(#siBgS)"/>' +
      '<circle class="si-s-sun" cx="256" cy="300" r="96" fill="#ffd166" opacity=".9"/>' +
      '<g class="si-s-glide"><g class="si-s-boat"><path d="M262 96 V350 H400 Z" fill="#fff8ee"/><path d="M246 140 V350 H142 Z" fill="#fff8ee" opacity=".85"/>' +
      '<path d="M128 366 H392 L362 404 H160 Z" fill="#2a1f4d"/></g></g>' +
      '<g class="si-bob"><path class="si-draw si-d1" pathLength="1" d="M70 436 q47 -24 93 0 t93 0 t93 0 t93 0" fill="none" stroke="#fff8ee" stroke-width="12" stroke-linecap="round" opacity=".6"/></g></g></g>',
      css: ".si-s-sun{animation:si-sunrise 1s .2s cubic-bezier(.2,.8,.3,1) both}" +
        ".si-s-glide{animation:si-glide 1.1s .4s cubic-bezier(.2,.8,.25,1) both}" +
        ".si-s-boat{transform-box:view-box;transform-origin:262px 400px;animation:si-rock 2.2s 1.2s ease-in-out infinite}" },
    wave: { name: "Wave", svg:
      '<defs><linearGradient id="siBgW" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#3a86ff"/><stop offset="1" stop-color="#1b2a8a"/></linearGradient>' +
      '<clipPath id="siClipW"><rect width="512" height="512" rx="112"/></clipPath></defs>' +
      '<g class="si-tile"><g clip-path="url(#siClipW)"><rect width="512" height="512" fill="url(#siBgW)"/>' +
      '<path class="si-w-crest" d="M60 360 C120 360 130 170 260 150 C360 135 420 210 380 270 C350 310 290 290 300 250 C250 270 250 360 330 380 C390 395 430 370 452 360 V420 H60 Z" fill="#eaf4ff"/>' +
      '<g class="si-bob"><path class="si-draw si-d1" pathLength="1" d="M60 410 q49 -24 98 0 t98 0 t98 0 t98 0" fill="none" stroke="#9fd5ff" stroke-width="14" stroke-linecap="round"/></g></g></g>',
      css: ".si-w-crest{transform-box:view-box;transform-origin:60px 420px;animation:si-surge 1.1s .25s cubic-bezier(.2,.9,.3,1.1) both,si-sway 2.4s 1.35s ease-in-out infinite}" },
    night: { name: "Night harbour", svg:
      '<defs><linearGradient id="siBgN" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#1a1035"/><stop offset="1" stop-color="#4b2a7b"/></linearGradient>' +
      '<clipPath id="siClipN"><rect width="512" height="512" rx="112"/></clipPath></defs>' +
      '<g class="si-tile"><g clip-path="url(#siClipN)"><rect width="512" height="512" fill="url(#siBgN)"/>' +
      '<circle class="si-n-moon" cx="300" cy="190" r="86" fill="#ffe7a8"/><circle class="si-n-shadow" cx="340" cy="164" r="78" fill="#241546"/>' +
      '<g fill="#fff"><circle class="si-n-star" cx="130" cy="130" r="5"/><circle class="si-n-star" cx="190" cy="90" r="3.5"/><circle class="si-n-star" cx="410" cy="300" r="4"/>' +
      '<circle class="si-n-star" cx="110" cy="240" r="3"/><circle class="si-n-star" cx="420" cy="110" r="3"/></g>' +
      '<path d="M0 360 H512 V512 H0 Z" fill="#160d2e"/>' +
      '<g stroke="#ffe7a8" stroke-linecap="round" fill="none"><path class="si-n-ref" d="M190 390 H290" stroke-width="12" opacity=".8"/>' +
      '<path class="si-n-ref" d="M210 426 H270" stroke-width="10" opacity=".55"/><path class="si-n-ref" d="M226 458 H254" stroke-width="8" opacity=".35"/></g></g></g>',
      css: ".si-n-moon{animation:si-fadein .6s .2s ease both}" +
        ".si-n-shadow{animation:si-phase 1.2s .3s cubic-bezier(.4,0,.2,1) both}" +
        ".si-n-star{opacity:0;transform-box:fill-box;transform-origin:center;animation:si-twinkle 1.8s ease-in-out infinite}" +
        ".si-n-star:nth-child(1){animation-delay:.5s}.si-n-star:nth-child(2){animation-delay:.8s}.si-n-star:nth-child(3){animation-delay:1.05s}.si-n-star:nth-child(4){animation-delay:.65s}.si-n-star:nth-child(5){animation-delay:1.2s}" +
        ".si-n-ref{transform-box:fill-box;transform-origin:center;animation:si-growx .5s 1.1s ease both,si-shimmer 1.4s 1.6s ease-in-out infinite}" +
        ".si-n-ref:nth-child(2){animation-delay:1.2s,1.8s}.si-n-ref:nth-child(3){animation-delay:1.3s,2s}" },
    logo: { name: "Your logo" }
  };
  var INTRO_CSS =
    "#studio-intro .si-mark{width:150px;height:150px;position:relative}" +
    "#studio-intro svg{width:100%;height:100%;overflow:visible;filter:drop-shadow(0 18px 40px rgba(0,0,0,.45))}" +
    "#studio-intro .si-tile{transform-box:view-box;transform-origin:256px 256px;animation:si-tilein .55s cubic-bezier(.2,.8,.3,1.15) both}" +
    "#studio-intro .si-draw{stroke-dasharray:1;stroke-dashoffset:1;animation:si-draw .8s .3s cubic-bezier(.5,0,.2,1) forwards}" +
    "#studio-intro .si-d2{animation-delay:.45s}" +
    "#studio-intro .si-bob{animation:si-bobble 2s 1s ease-in-out infinite}" +
    "@keyframes si-tilein{from{opacity:0;transform:scale(.82)}}@keyframes si-draw{to{stroke-dashoffset:0}}" +
    "@keyframes si-bobble{50%{transform:translate(-10px,6px)}}@keyframes si-rise{from{transform:translateY(120%) scaleY(.6);opacity:0}}" +
    "@keyframes si-growx{from{transform:scaleX(0)}}@keyframes si-growy{from{transform:scaleY(0)}}@keyframes si-pop{from{transform:scale(0)}}" +
    "@keyframes si-glowin{from{opacity:0;transform:scale(.4)}}@keyframes si-breathe{50%{opacity:.6;transform:scale(1.1)}}" +
    "@keyframes si-up{from{transform:translateY(340px)}}@keyframes si-lamp{to{fill:#ffd166}}@keyframes si-fadein{from{opacity:0}to{opacity:1}}" +
    "@keyframes si-sweep{0%,100%{transform:scaleX(1)}50%{transform:scaleX(.08)}}" +
    "@keyframes si-drop{from{transform:translateY(-420px)}}@keyframes si-swing{0%{transform:rotate(9deg)}30%{transform:rotate(-6deg)}55%{transform:rotate(3deg)}78%{transform:rotate(-1deg)}100%{transform:rotate(0)}}" +
    "@keyframes si-ripple{0%{opacity:.8;transform:scale(.4)}100%{opacity:0;transform:scale(3.2)}}" +
    "@keyframes si-spin{0%{transform:rotate(-600deg)}75%{transform:rotate(14deg)}88%{transform:rotate(-5deg)}100%{transform:rotate(0)}}" +
    "@keyframes si-shine{from{transform:skewX(-20deg) translateX(0)}to{transform:skewX(-20deg) translateX(620px)}}" +
    "@keyframes si-sunrise{from{transform:translateY(150px);opacity:0}}@keyframes si-glide{from{transform:translateX(-380px)}}" +
    "@keyframes si-rock{50%{transform:rotate(-3deg) translateY(4px)}}" +
    "@keyframes si-surge{0%{transform:translateX(-440px) scaleY(.5)}70%{transform:translateX(12px) scaleY(1.05)}100%{transform:none}}" +
    "@keyframes si-sway{50%{transform:translateX(-8px) scaleY(1.03)}}" +
    "@keyframes si-phase{from{transform:translate(-40px,26px)}}@keyframes si-twinkle{0%,100%{opacity:.25;transform:scale(.6)}50%{opacity:1;transform:scale(1.2)}}" +
    "@keyframes si-shimmer{50%{transform:scaleX(.7);opacity:.35}}" +
    "#studio-intro .si-logo{width:100%;height:100%;object-fit:contain;filter:drop-shadow(0 6px 24px rgba(255,209,102,.25));animation:si-tilein .6s cubic-bezier(.2,.8,.3,1.15) both}" +
    "#studio-intro .si-glow{position:absolute;inset:-50px;border-radius:50%;background:radial-gradient(circle,rgba(255,209,102,.2),transparent 62%);animation:si-breathe 1.8s ease-in-out infinite}";
  // The opening (kit 2.18.5, 3 seconds from 2.18.8): it covers the moment the page still shows the cached look, then
  // the picture opens out from the centre. Optimizations > Opening animation turns it off (per device) and picks the
  // animation (for every device): "auto" plays the one made for the app icon chosen in Studio > Apps.
  function introStyle(cc) {
    var it = (cc && cc.intro) || {}, logo = introLogo(cc), st = it.style || "auto";
    if (st === "auto") st = INTRO_ART[it.icon] && it.icon !== "logo" ? it.icon : (logo ? "logo" : "beacon");
    if (!INTRO_ART[st] || (st === "logo" && !logo)) st = "beacon";
    return st;
  }
  function introLogo(cc) {
    var logo = cc && cc.layout && cc.layout.logoImg && cc.layout.logoImg.url;
    return logo && /^\/studio\/media\/[a-f0-9]{20}\.(png|webp|svg)$/.test(logo) ? logo : null;
  }
  function introShow(style, logo, onGone) {
    var css = document.createElement("style");
    var cssBase = "#studio-intro{position:fixed;inset:0;z-index:2147483646;display:flex;align-items:center;justify-content:center;" +
      "background:radial-gradient(120% 90% at 50% 45%,#1d1630 0%,#0c0b12 60%,#07070a 100%);clip-path:circle(150% at 50% 50%);" +
      "transition:clip-path .55s cubic-bezier(.6,0,.2,1),opacity .55s ease}" +
      "#studio-intro.is-out{clip-path:circle(0% at 50% 50%);opacity:.6}" + INTRO_CSS +
      "@media (prefers-reduced-motion:reduce){#studio-intro,#studio-intro *{animation-duration:.01s!important;animation-iteration-count:1!important;transition-duration:.15s!important}}";
    css.textContent = cssBase;
    var box = document.createElement("div");
    box.id = "studio-intro"; box.setAttribute("aria-hidden", "true");
    function art(st, lg) {
      box.setAttribute("data-intro", st);
      css.textContent = cssBase + (INTRO_ART[st].css || "");
      box.innerHTML = '<div class="si-mark"><div class="si-glow"></div>' + (st === "logo" ? '<img class="si-logo" alt="" src="' + lg + '">' :
        '<svg viewBox="0 0 512 512">' + INTRO_ART[st].svg + "</svg>") + "</div>";
    }
    (document.head || document.documentElement).appendChild(css);
    document.documentElement.appendChild(box);
    if (typeof style === "function") style(art); else art(style, logo);     // kit 2.18.15: may pick it a moment later
    // 3 seconds in all: the animation plays for about 2.45 s, then the dashboard opens out (0.55 s)
    setTimeout(function () {
      box.classList.add("is-out");
      setTimeout(function () { box.remove(); css.remove(); if (onGone) onGone(); }, 600);
    }, 2450);
  }
  var INTRO = (function () {
    try {
      if (window.top !== window || location.pathname !== "/" || localStorage.getItem("umbrel-studio-intro") === "off") return;
      var cc = {}; try { cc = JSON.parse(localStorage.getItem("umbrel-studio-config") || "{}"); } catch (e) {}
      // kit 2.34 (Local-First Ships): render immediately at 0 ms from cached config; never wait on server or swap mid-animation.
      // Any updated logo/animation ID fetched by start() in the background is saved for the next launch.
      introShow(introStyle(cc), introLogo(cc));
    } catch (e) {}
  })();
  // connection diagnostics (only when switched on in this browser): records Umbrel's live-connection attempts
  try {
    if (localStorage.getItem("umbrel-studio-wsdebug") === "1" && window.WebSocket) {
      var NativeWS = window.WebSocket, wsLog = window.__studioWsLog = [];
      var WrappedWS = function (url, protocols) {
        var ws = protocols === undefined ? new NativeWS(url) : new NativeWS(url, protocols), t0 = Date.now();
        var rec = { at: Math.round(performance.now()), url: String(url).replace(/ticket=[^&]+/, "ticket=(hidden)") };
        wsLog.push(rec);
        ws.addEventListener("open", function () { rec.open = Date.now() - t0; });
        ws.addEventListener("error", function () { rec.error = Date.now() - t0; });
        ws.addEventListener("close", function (e) { rec.close = { after: Date.now() - t0, code: e.code, reason: e.reason, clean: e.wasClean }; });
        rec.sent = []; rec.got = [];
        var oSend = ws.send;
        ws.send = function (d) { if (rec.sent.length < 30) rec.sent.push((Date.now() - t0) + " " + String(d).slice(0, 120)); return oSend.call(ws, d); };
        ws.addEventListener("message", function (e) { if (rec.got.length < 60) rec.got.push((Date.now() - t0) + " " + String(e.data).slice(0, 90)); });
        return ws;
      };
      WrappedWS.prototype = NativeWS.prototype;
      ["CONNECTING", "OPEN", "CLOSING", "CLOSED"].forEach(function (k) { WrappedWS[k] = NativeWS[k]; });
      window.WebSocket = WrappedWS;
    }
  } catch (e) {}
  // kit 2.34: Local-First Virtual tRPC WebSocket Cache + online/offline state + early WS pre-connect
  var TRPC_KEY = "umbrel-studio-trpc-cache", USER_NAME_KEY = "umbrel-studio-user-name";
  var trpcCache = {};
  try { trpcCache = JSON.parse(localStorage.getItem(TRPC_KEY) || "{}") || {}; } catch (e) { trpcCache = {}; }
  var studioOnline = typeof navigator !== "undefined" && navigator.onLine === false ? false : true;
  var onlineListeners = [], trpcDiffHandlers = [];
  function setStudioOnline(on) {
    on = !!on;
    if (on === studioOnline) return;
    studioOnline = on;
    for (var i = 0; i < onlineListeners.length; i++) try { onlineListeners[i](on); } catch (e) {}
  }
  function trpcSave() {
    try {
      var s = JSON.stringify(trpcCache);
      if (s.length > 1200000) {
        var keys = Object.keys(trpcCache).sort(function (a, b) { return (trpcCache[a].t || 0) - (trpcCache[b].t || 0); });
        while (s.length > 900000 && keys.length) { delete trpcCache[keys.shift()]; s = JSON.stringify(trpcCache); }
      }
      localStorage.setItem(TRPC_KEY, s);
    } catch (e) {}
  }
  var TRPC_ALLOW = /^(user\.(get|wallpaper|language|is2faEnabled|listAccounts|listSessions|listAccountSessions)|apps\.(list|state|recentlyOpened|memberShares|getTorEnabled|logs)|shortcuts\.list|widget\.(enabled|data)|notifications\.get|appStore\.repositories|device\.|system\.(version|deviceName|getHostname|getIpAddresses|getNetworkInterfaces|getReleaseChannel|uptime|memorySize|diskUsage|systemDiskUsage|systemMemoryUsage|cpuUsage|memoryUsage|cpuTemperature|gpuUsage|updateStatus|logs|isExternalDns|hiddenService)|mcp\.(getSettings|listTokens)|backups\.|internalStorage\.|raid\.|lanIngress\.|migration\.|wifi\.(supported|connected)|thunderbolt\.getDevices|gpu\.getInfo|umbrelPro\.|cloud\.(providers|accounts|syncs)|files\.(list|favorites|recents|externalDevices|viewPreferences|shares|sharedWithMe|memberShares|listNetworkShares)|albums\.list|items\.list|library\.(summary|status)|machines\.(list|capabilities|osImages|agentControls))$/;
  var TRPC_TELEMETRY = /^system\.(uptime|cpuUsage|memoryUsage|cpuTemperature|gpuUsage|systemMemoryUsage|systemDiskUsage|diskUsage|logs)$/;
  function trpcKey(path, input) { return path + ":" + JSON.stringify(input === undefined ? null : input); }
  function trpcInvalidatePrefix(path) {
    var pre = String(path || "").split(".")[0] + ".", changed = false;
    Object.keys(trpcCache).forEach(function (k) { if (k.indexOf(pre) === 0) { delete trpcCache[k]; changed = true; } });
    if (changed) trpcSave();
  }
  function trpcOfflineTicketResp() {
    var txt = '{"result":{"data":"studio-offline-ticket"}}';
    if (typeof Response === "function") return new Response(txt, { status: 200, headers: { "Content-Type": "application/json" } });
    return { ok: true, status: 200, text: function () { return Promise.resolve(txt); }, json: function () { return Promise.resolve(JSON.parse(txt)); }, clone: function () { return trpcOfflineTicketResp(); } };
  }
  try {
    if (window.fetch && !window.__studioFetch) {
      var origFetch = window.fetch.bind(window);
      window.__studioFetch = 1;
      window.fetch = function (input, init) {
        var u = typeof input === "string" ? input : (input && input.url) || "";
        var isTicket = /\/trpc\/user\.createWebSocketTicket(\?|$)/.test(u);
        var isOurs = u.indexOf("/") === 0 || (location && u.indexOf(location.origin) === 0);
        if (isTicket && !studioOnline) return Promise.resolve(trpcOfflineTicketResp());
        return origFetch(input, init).then(function (res) {
          if (isOurs && res && res.status < 500) setStudioOnline(true);
          return res;
        }, function (err) {
          if (isOurs && err && err.name !== "AbortError") setStudioOnline(false);
          if (isTicket) return trpcOfflineTicketResp();
          throw err;
        });
      };
    }
  } catch (e) {}
  try {
    if (window.WebSocket && !window.__studioWs) {
      var LiveWS = window.WebSocket, wsLive = window.__studioWs = { tries: 0, ok: 0, failsInRow: 0, lastOpenMs: null, early: "", vws: null };
      var FAILS_KEY = "umbrel-studio-ws-fails";
      var watch = function (ws, t0) {
        var opened = ws.readyState === 1;
        wsLive.tries++;
        if (opened) { wsLive.ok++; wsLive.failsInRow = 0; }
        ws.addEventListener("open", function () { opened = true; wsLive.ok++; wsLive.failsInRow = 0; wsLive.lastOpenMs = Date.now() - t0; setStudioOnline(true); try { localStorage.removeItem(FAILS_KEY); } catch (e) {} });
        ws.addEventListener("close", function () {
          if (opened) return;
          wsLive.failsInRow++;
          try { localStorage.setItem(FAILS_KEY, String((+localStorage.getItem(FAILS_KEY) || 0) + 1)); } catch (e) {}
        });
      };
      var early = null;
      try {
        var tok = localStorage.getItem("umbrel-auth-token");
        var fails = +localStorage.getItem(FAILS_KEY) || 0;
        if (tok && fails < 3 && studioOnline && !/^\/(login|onboarding|studio)/.test(location.pathname) && window.fetch) {
          var e0 = Date.now();
          early = { at: e0, ws: null, used: false };
          wsLive.early = "asking";
          fetch("/trpc/user.createWebSocketTicket", { method: "POST", cache: "no-store",
            headers: { Authorization: "Bearer " + tok, "Content-Type": "application/json" }, body: JSON.stringify({ target: "trpc" }) })
            .then(function (r) { return r.json(); }).then(function (j) {
              var me = early, ticket = j && j.result && j.result.data;
              if (!me || me.used) { wsLive.early = "not needed (the dashboard was quicker)"; return; }
              if (!ticket || typeof ticket !== "string" || ticket === "studio-offline-ticket") { wsLive.early = "no ticket"; early = null; return; }
              var ws = me.ws = new LiveWS((location.protocol === "https:" ? "wss://" : "ws://") + location.host + "/trpc?ticket=" + encodeURIComponent(ticket));
              ws.addEventListener("open", function () {
                if (me.used && early !== me && !me.handed) { try { ws.close(); } catch (e) {} return; }
                wsLive.early = "open after " + (Date.now() - e0) + " ms" + (me.handed ? ", handed to the dashboard" : "");
              });
              ws.addEventListener("close", function () { if (early === me) early = null; });
              wsLive.early = "connecting";
            }).catch(function () { wsLive.early = "failed"; early = null; });
        }
      } catch (e) { early = null; }
      var bgSeq = 0, resyncTimer = 0, lastResyncAt = 0, studioSyntheticFocus = false;
      function scheduleTrpcResync(delayMs) {
        var vws = wsLive.vws;
        if (!vws || vws.readyState !== 1) return;
        clearTimeout(resyncTimer);
        resyncTimer = setTimeout(function () {
          var cur = wsLive.vws;
          if (!cur || cur.readyState !== 1 || Date.now() - lastResyncAt < 4000) return;
          lastResyncAt = Date.now();
          studioSyntheticFocus = true;
          try { window.dispatchEvent(typeof Event === "function" ? new Event("focus") : { type: "focus" }); } catch (e) {}
          studioSyntheticFocus = false;
        }, delayMs || 80);
      }
      function VirtualTrpcSocket(url, protocols) {
        var self = this;
        this._vws = true;
        this.url = String(url);
        this.binaryType = "blob";
        this._ls = { open: [], message: [], close: [], error: [] };
        this._pendingOut = [];
        this._bgOut = [];
        this._normalPending = {};
        this._bgPending = {};
        this._closed = false;
        this._openedFired = false;
        var hasCache = Object.keys(trpcCache).length > 0;
        this._offline = !studioOnline || /[?&]ticket=studio-offline-ticket\b/.test(this.url);
        this._real = null;
        if (!this._offline) {
          if (protocols === undefined && early && early.ws && !early.used && early.ws.readyState <= 1 &&
              Date.now() - early.at < 30000 && /[?&]ticket=/.test(this.url)) {
            this._real = early.ws; early.used = early.handed = true; early = null;
            wsLive.early += ", handed to the dashboard";
          } else {
            if (early) { early.used = true; if (early.ws && early.ws.readyState === 1) try { early.ws.close(); } catch (e) {} early = null; }
            this._real = protocols === undefined ? new LiveWS(url) : new LiveWS(url, protocols);
          }
          watch(this._real, Date.now());
        }
        this.readyState = (this._offline || (hasCache && this._real && this._real.readyState <= 1)) ? 0 : (this._real ? this._real.readyState : 0);
        wsLive.vws = this;
        function emit(type, ev) {
          if (self._closed && type !== "close") return;
          var h = self["on" + type];
          if (typeof h === "function") try { h.call(self, ev); } catch (e) {}
          var arr = (self._ls[type] || []).slice();
          for (var i = 0; i < arr.length; i++) try { arr[i].call(self, ev); } catch (e) {}
        }
        this._emit = emit;
        function fireOpenOnce() {
          if (self._closed || self._openedFired) return;
          self._openedFired = true;
          self.readyState = 1;
          emit("open", typeof Event === "function" ? new Event("open") : { type: "open" });
        }
        if (this._offline || hasCache || (this._real && this._real.readyState === 1)) {
          setTimeout(fireOpenOnce, 0);
        }
        if (this._real) {
          this._real.addEventListener("open", function () {
            if (self._closed) return;
            fireOpenOnce();
            while (self._pendingOut.length) {
              try { self._real.send(self._pendingOut.shift()); } catch (e) { break; }
            }
            while (self._bgOut.length) {
              try { self._real.send(self._bgOut.shift()); } catch (e) { break; }
            }
          });
          this._real.addEventListener("message", function (e) {
            if (self._closed) return;
            var d = e.data;
            if (d === "PONG") {
              if (self._syntheticPongs > 0) { self._syntheticPongs--; return; }
              return emit("message", e);
            }
            var parsed = null;
            try { parsed = typeof d === "string" ? JSON.parse(d) : null; } catch (er) {}
            if (!parsed) return emit("message", e);
            var list = Array.isArray(parsed) ? parsed : [parsed], pass = [];
            list.forEach(function (item) {
              if (!item || item.id === undefined) { pass.push(item); return; }
              var sid = String(item.id);
              if (sid.indexOf("__sbg_") === 0) {
                var bg = self._bgPending[sid]; delete self._bgPending[sid];
                if (bg && item.result && item.result.type === "data") {
                  var prev = trpcCache[bg.key];
                  if (!prev || JSON.stringify(prev.d) !== JSON.stringify(item.result)) {
                    trpcCache[bg.key] = { d: item.result, t: Date.now(), _bgAt: Date.now() };
                    trpcSave();
                    var delay = 80;
                    for (var hi = 0; hi < trpcDiffHandlers.length; hi++) {
                      try { var rDelay = trpcDiffHandlers[hi](bg.path, bg.input, prev ? prev.d : null, item.result); if (typeof rDelay === "number" && rDelay > delay) delay = rDelay; } catch (er) {}
                    }
                    scheduleTrpcResync(delay);
                  } else if (prev) { prev.t = Date.now(); prev._bgAt = Date.now(); }
                }
                return;
              }
              var np = self._normalPending[sid];
              if (np) {
                delete self._normalPending[sid];
                if (np.method === "query" && np.cacheable && item.result && item.result.type === "data") {
                  trpcCache[np.key] = { d: item.result, t: Date.now() };
                  trpcSave();
                  if (np.path === "user.get") {
                    try {
                      var gu = unwrapUserPayload(item.result), gname = gu && (gu.name || gu.username);
                      if (gname) { cachedUserName = gname; localStorage.setItem(USER_NAME_KEY, gname); }
                    } catch (er) {}
                  }
                } else if (np.method === "mutation" && item.result) {
                  trpcInvalidatePrefix(np.path);
                }
              }
              pass.push(item);
            });
            if (!pass.length) return;
            var outStr = JSON.stringify(Array.isArray(parsed) ? pass : pass[0]);
            var ev = typeof MessageEvent === "function" ? new MessageEvent("message", { data: outStr }) : { type: "message", data: outStr };
            emit("message", ev);
          });
          this._real.addEventListener("error", function (e) { if (!self._closed) emit("error", e); });
          this._real.addEventListener("close", function (e) {
            if (self._closed) return;
            self._closed = true; self.readyState = 3;
            emit("close", e);
          });
        }
        this._syntheticPongs = 0;
        this._softBounce = function () {
          if (self._closed) return;
          self._closed = true; self.readyState = 3;
          try { if (self._real) self._real.close(); } catch (e) {}
          emit("close", typeof CloseEvent === "function" ? new CloseEvent("close", { code: 1000, wasClean: true }) : { type: "close", code: 1000, wasClean: true });
        };
      }
      var Watched = function (url, protocols) {
        if (/\/trpc(\?|$)/.test(String(url))) return new VirtualTrpcSocket(url, protocols);
        var ws = protocols === undefined ? new LiveWS(url) : new LiveWS(url, protocols);
        return ws;
      };
      Watched.prototype = VirtualTrpcSocket.prototype;
      VirtualTrpcSocket.prototype.addEventListener = function (t, fn) {
        if (!this._ls[t]) this._ls[t] = [];
        if (this._ls[t].indexOf(fn) < 0) this._ls[t].push(fn);
      };
      VirtualTrpcSocket.prototype.removeEventListener = function (t, fn) {
        var a = this._ls[t]; if (!a) return;
        var i = a.indexOf(fn); if (i >= 0) a.splice(i, 1);
      };
      VirtualTrpcSocket.prototype.dispatchEvent = function (ev) {
        if (!ev || !ev.type) return true;
        this._emit(ev.type, ev);
        return true;
      };
      VirtualTrpcSocket.prototype.close = function (code, reason) {
        if (this._closed) return;
        this._closed = true; this.readyState = 3;
        try { if (this._real) this._real.close(code, reason); } catch (e) {}
        this._emit("close", typeof CloseEvent === "function" ? new CloseEvent("close", { code: code || 1000, reason: reason || "", wasClean: true }) : { type: "close", code: code || 1000, wasClean: true });
      };
      VirtualTrpcSocket.prototype._rawSend = function (d) {
        var self = this;
        if (d === "PING") {
          if (this._real && this._real.readyState === 1) return this._real.send(d);
          this._syntheticPongs++;
          setTimeout(function () {
            if (!self._closed) self._emit("message", typeof MessageEvent === "function" ? new MessageEvent("message", { data: "PONG" }) : { type: "message", data: "PONG" });
          }, 0);
          return;
        }
        var msgs = null;
        try { msgs = typeof d === "string" ? JSON.parse(d) : null; } catch (e) {}
        if (!msgs) {
          if (this._real && this._real.readyState === 1) return this._real.send(d);
          if (this._real) this._pendingOut.push(d);
          return;
        }
        var arr = Array.isArray(msgs) ? msgs : [msgs], forward = [];
        arr.forEach(function (m) {
          if (!m || !m.params || !m.params.path) { forward.push(m); return; }
          var path = m.params.path, input = m.params.input, method = m.method;
          if (method === "query" && TRPC_ALLOW.test(path)) {
            var k = trpcKey(path, input), hit = trpcCache[k];
            var freshTelem = TRPC_TELEMETRY.test(path) && self._real && self._real.readyState === 1 && hit && hit.replayedAt && Date.now() - hit.replayedAt < 4000;
            if (hit && hit.d && !freshTelem) {
              hit.replayedAt = Date.now();
              var reply = JSON.stringify({ id: m.id, result: hit.d });
              setTimeout(function () {
                if (!self._closed) self._emit("message", typeof MessageEvent === "function" ? new MessageEvent("message", { data: reply }) : { type: "message", data: reply });
              }, 0);
              if (!self._offline && self._real && (!hit._bgAt || Date.now() - hit._bgAt >= 2500)) {
                var bid = "__sbg_" + (++bgSeq);
                self._bgPending[bid] = { key: k, path: path, input: input };
                var bgMsg = JSON.stringify({ id: bid, method: "query", params: { path: path, input: input } });
                if (self._real.readyState === 1) self._real.send(bgMsg);
                else self._bgOut.push(bgMsg);
              }
              return;
            }
          }
          if (self._offline) {
            if (method === "query" || method === "mutation") {
              var errPayload = JSON.stringify({ id: m.id, error: { message: "Needs a connection", code: -32000, data: { code: "BAD_REQUEST", httpStatus: 503, path: path } } });
              setTimeout(function () {
                if (!self._closed) self._emit("message", typeof MessageEvent === "function" ? new MessageEvent("message", { data: errPayload }) : { type: "message", data: errPayload });
              }, 0);
            }
            return;
          }
          if (m.id !== undefined) self._normalPending[String(m.id)] = { method: method, path: path, key: trpcKey(path, input), cacheable: method === "query" && TRPC_ALLOW.test(path) };
          forward.push(m);
        });
        if (!forward.length) return;
        var payload = JSON.stringify(Array.isArray(msgs) ? forward : forward[0]);
        if (this._real && this._real.readyState === 1) this._real.send(payload);
        else if (this._real) this._pendingOut.push(payload);
      };
      VirtualTrpcSocket.prototype.send = function (d) {
        if (this && this._vws) return this._rawSend(d);
        return LiveWS.prototype.send.apply(this, arguments);
      };
      ["CONNECTING", "OPEN", "CLOSING", "CLOSED"].forEach(function (k) { Watched[k] = LiveWS[k]; VirtualTrpcSocket.prototype[k] = LiveWS[k]; });
      window.WebSocket = Watched;
    }
  } catch (e) {}
  var VERSION = "2.38.1";
  var API = "/studio/api";
  var CACHE_KEY = "umbrel-studio-config";
  var DOCK_RE = /\/assets\/dock\/dock-([a-z0-9-]+)\.(webp|png|jpe?g|svg)/i;
  var APP_RE = /umbrel-apps-gallery\/([^\/?#]+)\/icon\.(svg|png|jpe?g|webp)/i;
  var DOCK_ITEMS = [["files", "Files"], ["photos", "Photos"], ["app-store", "App Store"], ["machines", "Machines"], ["settings", "Settings"], ["live-usage", "Live Usage"]];
  // ready-made dock icon packs (original artwork), drawn here as SVG; applying one uploads its icons like any other
  var ICON_PACKS = (function () {
    function gear(cx, cy, ro, ri, teeth, tooth) {
      var pts = [], step = 2 * Math.PI / teeth, fr = [[-0.5, ri], [-tooth / 2, ri], [-tooth / 2 + 0.06, ro], [tooth / 2 - 0.06, ro], [tooth / 2, ri]];
      for (var i = 0; i < teeth; i++) {
        var a = i * step - Math.PI / 2;
        fr.forEach(function (f) { var t = a + f[0] * step; pts.push((cx + f[1] * Math.cos(t)).toFixed(1) + " " + (cy + f[1] * Math.sin(t)).toFixed(1)); });
      }
      return "M" + pts.join(" L") + " Z";
    }
    var G = {   // [outlined shapes, solid details], drawn in a 256 box
      "files": [['<path d="M62 92 q0-14 14-14 h32 l14 16 h58 q14 0 14 14 v62 q0 14-14 14 H76 q-14 0-14-14 Z"/>', '<path d="M62 116 h132"/>'], []],
      "photos": [['<rect x="62" y="74" width="132" height="108" rx="18"/>', '<path d="M66 164 l38-40 30 30 18-18 38 38"/>'], ['<circle cx="158" cy="108" r="12"/>']],
      "app-store": [['<rect x="64" y="64" width="54" height="54" rx="14"/>', '<rect x="138" y="64" width="54" height="54" rx="14"/>',
        '<rect x="64" y="138" width="54" height="54" rx="14"/>', '<path d="M165 142 v46 M142 165 h46"/>'], []],
      "machines": [['<rect x="60" y="68" width="136" height="38" rx="12"/>', '<rect x="60" y="122" width="136" height="38" rx="12"/>',
        '<path d="M128 160 v20 M92 186 h72"/>'], ['<circle cx="84" cy="87" r="7"/>', '<circle cx="84" cy="141" r="7"/>']],
      "settings": [['<path d="' + gear(128, 128, 66, 50, 8, 0.42) + '"/>', '<circle cx="128" cy="128" r="20"/>'], []],
      "live-usage": [['<rect x="60" y="66" width="136" height="124" rx="22"/>', '<path d="M74 136 h26 l14-34 22 66 16-46 10 14 h20"/>'], []],
      // the app dial's button (kit 2.16): a half dial with apps around it
      "dial": [['<path d="M52 176 a76 76 0 0 1 152 0"/>', '<path d="M92 176 a36 36 0 0 1 72 0"/>', '<path d="M44 190 h168"/>'],
        ['<circle cx="70" cy="132" r="11"/>', '<circle cx="104" cy="98" r="11"/>', '<circle cx="152" cy="98" r="11"/>', '<circle cx="186" cy="132" r="11"/>']]
    };
    function svg(defs, body) { return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256"><defs>' + defs + "</defs>" + body + "</svg>"; }
    function tile(fill, extra) { return '<rect x="8" y="8" width="240" height="240" rx="56" fill="' + fill + '"' + (extra || "") + "/>"; }
    function glyph(n, stroke, fill, width, extra) {
      extra = extra || "";
      return '<g fill="none" stroke="' + stroke + '" stroke-width="' + width + '" stroke-linecap="round" stroke-linejoin="round"' + extra + ">" + G[n][0].join("") +
        '</g><g fill="' + fill + '"' + extra + ">" + G[n][1].join("") + "</g>";
    }
    function lin(id, stops, vertical) {
      return '<linearGradient id="' + id + '" x1="0" y1="0" x2="' + (vertical ? 0 : 1) + '" y2="1">' + stops.map(function (s) {
        return '<stop offset="' + s[0] + '" stop-color="' + s[1] + '"' + (s[2] !== undefined ? ' stop-opacity="' + s[2] + '"' : "") + "/>"; }).join("") + "</linearGradient>";
    }
    var HUES = { "dial": ["#ffb347", "#e8455e"], "files": ["#4f8cff", "#2f5bd8"], "photos": ["#ff7a59", "#e8455e"], "app-store": ["#3ad0c0", "#1f8fd0"],
      "machines": ["#8b6cff", "#5a3fd6"], "settings": ["#9aa4b5", "#5d6676"], "live-usage": ["#4ad97a", "#1ea86a"] };
    var PASTEL = { "dial": ["#ffe9d1", "#c25a1b"], "files": ["#dbe7ff", "#2f5bd8"], "photos": ["#ffe1d6", "#d8452f"], "app-store": ["#d4f5ef", "#138a7c"],
      "machines": ["#e7e0ff", "#5a3fd6"], "settings": ["#e8eaef", "#4a5263"], "live-usage": ["#d9f7e3", "#178a52"] };
    var STYLES = [
      ["aurora", "Aurora", "A bright colour for each icon, glossy", function (n) {
        return svg(lin("g", [["0", HUES[n][0]], ["1", HUES[n][1]]]) + lin("h", [["0", "#fff", ".28"], [".5", "#fff", "0"]], true),
          tile("url(#g)") + tile("url(#h)") + glyph(n, "#fff", "#fff", 14)); }],
      ["midnight", "Midnight Neon", "Dark tiles, glowing cyan-to-violet lines", function (n) {
        return svg(lin("t", [["0", "#1b1f2e"], ["1", "#0b0d14"]], true) + lin("n", [["0", "#3ee8ff"], ["1", "#c45bff"]]) +
          '<filter id="glow" x="-30%" y="-30%" width="160%" height="160%"><feGaussianBlur stdDeviation="5" result="b"/><feMerge><feMergeNode in="b"/><feMergeNode in="SourceGraphic"/></feMerge></filter>',
          tile("url(#t)", ' stroke="#ffffff" stroke-opacity=".10" stroke-width="3"') + glyph(n, "url(#n)", "url(#n)", 12, ' filter="url(#glow)"')); }],
      ["pastel", "Pastel", "Soft light tiles, coloured lines", function (n) { return svg("", tile(PASTEL[n][0]) + glyph(n, PASTEL[n][1], PASTEL[n][1], 14)); }],
      ["frosted", "Frosted Glass", "See-through white glass; takes the colour of your wallpaper", function (n) {
        return svg(lin("f", [["0", "#fff", ".38"], ["1", "#fff", ".16"]], true),
          tile("url(#f)", ' stroke="#ffffff" stroke-opacity=".55" stroke-width="3"') + glyph(n, "#fff", "#fff", 13)); }],
      ["sunset", "Sunset", "One warm gradient for all six, matching", function (n) {
        return svg(lin("s", [["0", "#ffb347"], [".55", "#ff6a6a"], ["1", "#c94b9b"]]), tile("url(#s)") + glyph(n, "#fff", "#fff", 14)); }],
      ["floating", "Floating", "No tile at all: white line icons with a soft shadow", function (n) {
        return svg('<filter id="d" x="-30%" y="-30%" width="160%" height="160%"><feDropShadow dx="0" dy="4" stdDeviation="6" flood-color="#000" flood-opacity=".55"/></filter>',
          glyph(n, "#fff", "#fff", 15, ' filter="url(#d)"')); }]
    ];
    return STYLES.map(function (s) {
      var icons = {};
      Object.keys(G).forEach(function (n) { icons[n] = s[3](n); });
      return { id: s[0], name: s[1], sub: s[2], icons: icons };
    });
  })();
  var WALLPAPER_RE = /\/assets\/wallpapers\/[^?#]+\.(jpe?g|png|webp|avif)/i;

  // ------------------------------------------------------------------ settings
  var DEFAULTS = { version: 1, wallpaper: { managed: false, images: [], current: null, rotate: 0 } };
  // rotation interval in whole minutes, 1 minute to 7 days; 0 means off
  function cleanMinutes(v, dflt) { v = Math.round(+v); return isFinite(v) && v >= 0 ? Math.min(v, 10080) : dflt; }
  function clampNum(v, lo, hi, dflt) { v = +v; return isFinite(v) ? Math.min(hi, Math.max(lo, Math.round(v * 2) / 2)) : dflt; }
  // Umbrel's own values (read from its stylesheet), used as the starting point and for Restore
  var LOOKS = {
    dock:    { title: "Dock", sub: "Bottom bar, dock button, and app dial", tint: 5, blur: 4.5 },
    windows: { title: "App windows", sub: "Settings, App Store, and app frames", tint: 70, blur: 40 },
    menus:   { title: "Menus and pop-ups", sub: "Context menus, search, dialogs, and notifications", tint: 40, blur: 20 }
  };
  function clone(o) { return JSON.parse(JSON.stringify(o)); }
  function normalize(c) {
    c = (c && typeof c === "object") ? c : {};
    var out = clone(DEFAULTS);
    for (var k in c) out[k] = c[k];
    out.wallpaper = Object.assign(clone(DEFAULTS.wallpaper), c.wallpaper || {});
    if (!Array.isArray(out.wallpaper.images)) out.wallpaper.images = [];
    out.wallpaper.images = out.wallpaper.images.filter(function (i) { return i && typeof i.name === "string" && typeof i.url === "string"; }).map(function (i) {
      var o = { name: i.name, url: i.url, label: String(i.label || "") };
      var a = i.adjust && typeof i.adjust === "object" ? i.adjust : null;
      if (a && (a.desktop || a.phone)) o.adjust = { desktop: normAdj(a.desktop), phone: normAdj(a.phone) };
      if (typeof i.small === "string" && /^\/studio\/media\/[a-f0-9]{20}\.[a-z]{3,4}$/.test(i.small)) o.small = i.small;
      if (typeof i.blur === "string" && /^\/studio\/media\/[a-f0-9]{20}\.[a-z]{3,4}$/.test(i.blur)) { o.blur = i.blur; if (i.blurV > 0) o.blurV = +i.blurV; }   // kit 2.22: pre-blurred copy
      var f = i.fit;   // screen-sized copies (kit 2.15): {w, h, v: [[url, long side], ...]}
      if (f && f.w > 0 && f.h > 0 && Array.isArray(f.v)) o.fit = { w: +f.w, h: +f.h, v: f.v.filter(function (x) {
        return Array.isArray(x) && /^\/studio\/media\/[a-f0-9]{20}\.[a-z]{3,4}$/.test(x[0]) && x[1] > 0; }).map(function (x) { return [x[0], +x[1]]; }) };
      return o;
    });
    out.wallpaper.rotate = cleanMinutes(out.wallpaper.rotate, 0);
    out.wallpaper.rotateEvery = cleanMinutes(out.wallpaper.rotateEvery, 30) || 30;
    out.icons = normIcons(c.icons);
    out.appearance = normLook(c.appearance);
    out.themes = (Array.isArray(c.themes) ? c.themes : []).slice(0, 50).map(normTheme).filter(Boolean);
    var sc = (c.schedule && typeof c.schedule === "object") ? c.schedule : {};
    out.schedule = { on: sc.on === true, dayTheme: String(sc.dayTheme || ""), nightTheme: String(sc.nightTheme || ""),
      dayAt: cleanTime(sc.dayAt, "07:00"), nightAt: cleanTime(sc.nightAt, "19:00") };
    out.layout = normLayout(c.layout);
    out.dial = normDial(c.dial);
    // kit 2.16.8: Icons > Round icons, for the home screen, the dock and the dial (2.16.7 kept it on the dial)
    out.iconShape = c.iconShape === "round" || (c.iconShape === undefined && c.dial && c.dial.round === true) ? "round" : "square";
    return out;
  }
  // the app dial (kit 2.16): a round button in the middle of the dock opens your apps on a dial you turn
  function normDial(d) {
    d = (d && typeof d === "object") ? d : {};
    var lab = d.labels === "all" || d.labels === "none" ? d.labels : "center";
    var st = typeof d.style === "string" && /^(auto|line|[a-z0-9-]{1,30})$/.test(d.style) ? d.style : "auto";
    var order = (Array.isArray(d.order) ? d.order : []).filter(function (k) { return typeof k === "string" && /^(dock|app):[a-z0-9._-]{1,60}$/i.test(k); }).slice(0, 300);
    return { on: d.on !== false, home: d.home === "show" ? "show" : "hide", search: d.search === true,
      perRing: Math.round(clampNum(d.perRing, 2, 16, 8)), rows: Math.round(clampNum(d.rows, 1, 3, 2)),
      icon: clampNum(d.icon, 50, 150, 80), gap: clampNum(d.gap, 70, 160, 100), button: clampNum(d.button, 70, 150, 100),
      labels: lab, sort: d.sort === "az" ? "az" : "mine", order: order, style: st, haptics: d.haptics !== false,
      // kit 2.18.13: room between the button and the first ring
      inner: clampNum(d.inner, 60, 250, 100),
      // kit 2.18.16: where the dock button sits: left/right in % of the screen width (0 = middle), up in % of its height
      bx: clampNum(d.bx, -45, 45, 0), by: clampNum(d.by, 0, 60, 0) };
  }
  // home screen layout, separately for computers and phones (Umbrel switches to its phone layout below 640 px wide)
  var PHONE_MAX = 639;
  var DEVICES = { computer: { title: "Desktop", media: "(min-width: 640px)", appW: 120, appH: 110, gapX: 30, gapY: 12 },
                  phone: { title: "Phone", media: "(max-width: 639px)", appW: 70, appH: 90, gapX: 20, gapY: 0 } };
  function normDevice(v) {
    v = (v && typeof v === "object") ? v : {};
    var g = v.greeting === "custom" || v.greeting === "hidden" ? v.greeting : "umbrel";
    return { on: v.on === true, icon: clampNum(v.icon, 60, 130, 100), spacing: clampNum(v.spacing, 40, 200, 100),
      labels: v.labels !== false, greeting: g, greetingText: String(v.greetingText || "").slice(0, 60),
      logo: v.logo !== false, dock: clampNum(v.dock, 60, 140, 100), search: v.search !== false,
      logoMode: v.logoMode === "custom" || v.logoMode === "hidden" || v.logoMode === "umbrel" ? v.logoMode : (v.logo === false ? "hidden" : "umbrel"),
      // kit 2.18.12: where the greeting and logo sit (0 = top, 50 = middle) and their size, for each style
      gyMenu: clampNum(v.gyMenu, 0, 100, 0), gsMenu: clampNum(v.gsMenu, 60, 160, 100),
      gyDock: v.gyDock === null || v.gyDock === undefined ? null : clampNum(v.gyDock, 0, 100, 50), gsDock: clampNum(v.gsDock, 60, 160, 100) };
  }
  function normLayout(l) {
    l = (l && typeof l === "object") ? l : {};
    var ids = function (a) { return (Array.isArray(a) ? a : []).filter(function (x) { return typeof x === "string" && /^[a-z0-9._-]{1,60}$/i.test(x); }).slice(0, 200); };
    return { computer: normDevice(l.computer), phone: normDevice(l.phone), hiddenApps: ids(l.hiddenApps), hiddenDock: ids(l.hiddenDock), snappy: l.snappy === true,
      lite: (l.lite === "phone" || l.lite === "all") ? l.lite : "off",
      winbg: (l.winbg === "soft" || l.winbg === "umbrel") ? l.winbg : "dark", umbrelAll: l.umbrelAll === true,
      logoImg: l.logoImg && typeof l.logoImg.url === "string" && /^\/studio\/media\/[a-f0-9]{20}\.(png|webp|svg)$/.test(l.logoImg.url) ? { url: l.logoImg.url, name: l.logoImg.url.slice(13) } : null };
  }
  // framing of one wallpaper on one kind of screen: x/y = which part stays in view (0-100 %),
  // z = zoom, fit = show the whole picture with a blurred copy filling the edges
  function normAdj(a) {
    a = (a && typeof a === "object") ? a : {};
    return { x: clampNum(a.x, 0, 100, 50), y: clampNum(a.y, 0, 100, 50), z: Math.min(3, Math.max(1, Math.round((+a.z || 1) * 100) / 100)), fit: a.fit === true };
  }
  function adjIsDefault(a) { return !a || (a.x === 50 && a.y === 50 && a.z === 1 && !a.fit); }
  function normIcons(ic) {
    var out = {};
    ic = (ic && typeof ic === "object") ? ic : {};
    Object.keys(ic).forEach(function (k) {
      var v = ic[k];
      if (/^(dock|app):[a-z0-9._-]+$/i.test(k) && v && typeof v.url === "string" && v.url.indexOf("/studio/media/") === 0) { out[k] = { name: String(v.name || ""), url: v.url, label: String(v.label || "") }; if (typeof v.pack === "string" && /^[a-z0-9-]{1,30}$/.test(v.pack)) out[k].pack = v.pack; }
    });
    return out;
  }
  function normLook(a) {
    var out = {};
    a = (a && typeof a === "object") ? a : {};
    Object.keys(LOOKS).forEach(function (k) {
      var g = (a[k] && typeof a[k] === "object") ? a[k] : {}, def = LOOKS[k];
      out[k] = { on: g.on === true, tint: clampNum(g.tint, 0, 100, def.tint), blur: clampNum(g.blur, 0, 60, def.blur) };
    });
    return out;
  }
  function normWall(w) {
    w = (w && typeof w === "object") ? w : {};
    return { managed: w.managed === true, current: typeof w.current === "string" ? w.current : null,
      rotate: cleanMinutes(w.rotate, 0), rotateEvery: cleanMinutes(w.rotateEvery, 30) || 30 };
  }
  function normTheme(t) {
    if (!t || typeof t !== "object" || typeof t.id !== "string" || !/^[a-z0-9-]{1,40}$/.test(t.id)) return null;
    var dt = (t.data && typeof t.data === "object") ? t.data : {};
    return { id: t.id, name: String(t.name || "Theme").slice(0, 40), saved: +t.saved || 0,
      data: { wallpaper: normWall(dt.wallpaper), appearance: normLook(dt.appearance), icons: normIcons(dt.icons) } };
  }
  function cleanTime(v, dflt) { return (typeof v === "string" && /^([01]\d|2[0-3]):[0-5]\d$/.test(v)) ? v : dflt; }
  var config = null;
  try { config = normalize(JSON.parse(localStorage.getItem(CACHE_KEY))); } catch (e) {}
  if ((!config || !localStorage.getItem(CACHE_KEY)) && navigator.onLine !== false) {
    // first visit on this browser: ask the server once, synchronously, so the wrong wallpaper never flashes
    try {
      var x = new XMLHttpRequest();
      x.open("GET", API + "/config", false); x.send();
      if (x.status === 200) config = normalize(JSON.parse(x.responseText));
    } catch (e) {}
  }
  config = normalize(config);

  // ------------------------------------------------------------------ themes and presets
  function lookOf(dock, windows, menus) {
    return { dock: { on: true, tint: dock[0], blur: dock[1] }, windows: { on: true, tint: windows[0], blur: windows[1] }, menus: { on: true, tint: menus[0], blur: menus[1] } };
  }
  // ready-made looks; they change only transparency and blur, your wallpaper and icons stay
  var PRESETS = [
    { id: "preset-umbrel", name: "Umbrel original", sub: "Umbrel's own wallpaper, icons and glass", full: true, winbg: "umbrel",
      data: { wallpaper: { managed: false, current: null, rotate: 0, rotateEvery: 30 }, appearance: normLook({}), icons: {} } },
    { id: "preset-clear", name: "Clear glass", sub: "Very see-through, light blur", winbg: "umbrel", data: { appearance: lookOf([0, 12], [35, 28], [15, 22]) } },
    { id: "preset-frosted", name: "Frosted", sub: "Soft, milky blur everywhere", winbg: "umbrel", data: { appearance: lookOf([22, 30], [55, 60], [35, 40]) } },
    { id: "preset-midnight", name: "Midnight", sub: "Dark and calm, good for night", winbg: "soft", data: { appearance: lookOf([62, 20], [88, 40], [78, 24]) } }
  ];
  function findTheme(id) {
    if (!id) return null;
    for (var i = 0; i < PRESETS.length; i++) if (PRESETS[i].id === id) return PRESETS[i];
    for (var j = 0; j < config.themes.length; j++) if (config.themes[j].id === id) return config.themes[j];
    return null;
  }
  function toMin(hhmm) { var p = hhmm.split(":"); return (+p[0]) * 60 + (+p[1]); }
  function scheduledTheme() {
    var sc = config.schedule;
    if (!sc.on) return null;
    var now = new Date(), m = now.getHours() * 60 + now.getMinutes(), d = toMin(sc.dayAt), n = toMin(sc.nightAt);
    var isDay = d === n ? true : (d < n ? (m >= d && m < n) : !(m >= n && m < d));
    return findTheme(isDay ? sc.dayTheme : sc.nightTheme);
  }
  // what is showing right now: your saved settings, or the scheduled theme laid over them
  function live() {
    var t = scheduledTheme();
    if (!t) return config;
    var dt = t.data;
    return {
      wallpaper: dt.wallpaper ? Object.assign({}, config.wallpaper, dt.wallpaper, { images: config.wallpaper.images }) : config.wallpaper,
      appearance: dt.appearance || config.appearance,
      icons: dt.icons || config.icons
    };
  }

  // ------------------------------------------------------------------ appearance (transparency and blur)
  // Umbrel draws its glass from a handful of CSS settings; Studio replaces those settings rather than
  // painting over anything. Restore = Studio removes its values and Umbrel's own come back.
  var lookStyle = document.createElement("style");
  lookStyle.id = "umbrel-studio-look";
  (document.head || document.documentElement).appendChild(lookStyle);
  function lookCss(look) {
    var css = [], root = [];
    var d = look.dock, w = look.windows, m = look.menus;
    // kit 2.17: the settings show Transparency (100 - tint); at 100 % the part is invisible: no tint, no blur, no edge
    var bl = function (g) { return g.tint === 0 ? 0 : g.blur; };
    if (m.on) root.push("--material-tint-opacity:" + (m.tint / 100) + " !important", "--material-blur:" + bl(m) + "px !important");
    if (w.on) root.push("--window-background-tint-opacity:" + (w.tint / 100) + " !important", "--window-background-blur:" + bl(w) + "px !important");
    if (root.length) css.push("html:root{" + root.join(";") + "}");
    if (m.on) css.push(".umbrel-material-toast{--material-tint-opacity:" + (m.tint / 100) + " !important;--material-blur:" + Math.max(0, bl(m) / 2) + "px !important}");
    if (d.on && d.tint === 0) css.push(".shadow-dock-drop{box-shadow:none !important}.shadow-dock-drop > div[aria-hidden]{display:none !important}.studio-dial-glass,.studio-dial-edge{display:none !important}");
    else if (d.on) css.push(".shadow-dock-drop > div[aria-hidden]:first-child{backdrop-filter:blur(" + bl(d) + "px) saturate(1.4) brightness(.9) !important;" +
      "-webkit-backdrop-filter:blur(" + bl(d) + "px) saturate(1.4) brightness(.9) !important;background-color:rgba(0,0,0," + (d.tint / 100) + ") !important}");
    if (m.on && m.tint === 0) css.push(".umbrel-material-context-menu,.umbrel-material-toast{box-shadow:none !important;border-color:transparent !important}");
    if (w.on && w.tint === 0) css.push(".umbrel-window-shadow{box-shadow:none !important}");
    return css.join("\n");
  }
  function cssText(t) { return '"' + String(t).replace(/\\/g, "\\\\").replace(/"/g, '\\"').replace(/[\r\n]+/g, " ") + '"'; }
  // kit 2.18.12: the greeting's place for a device and style. Dock style with no apps on the home screen starts in
  // the middle on desktop and a little down on phones; otherwise at the top, where Umbrel puts it.
  function greetPos(v, k, mode) {
    var d = config && config.dial ? config.dial : {};
    if (mode === "dock") return { y: v.gyDock !== null ? v.gyDock : (d.home === "show" ? 0 : (k === "phone" ? 12 : 50)), s: v.gsDock };
    return { y: v.gyMenu, s: v.gsMenu };
  }
  function layoutCss(l) {
    var css = [":root{--studio-icon:48px;--studio-h1:19px}@media (min-width: 768px){:root{--studio-icon:64px;--studio-h1:3rem}}",
      // Settings on phones: Umbrel keeps a row's text and its buttons (or wallpaper strip) on one line, which squeezes
      // the text to a word or two per line; let the buttons drop below the text when there is not enough room
      "@media (max-width: 639px){div.settings-list-row{flex-wrap:wrap !important}" +
        "div.settings-list-row > span.flex-1:first-child{flex:1 1 240px !important}" +
        "div.settings-list-row > :not(:first-child){margin-left:auto}" +
        'div.settings-list-row > div[class*="max-w-[170px]"]{max-width:100% !important;flex:1 1 100%;margin-left:0}}'];
    var gmode = config && config.dial && config.dial.on ? "dock" : "menu";
    Object.keys(DEVICES).forEach(function (k) {
      var gp = greetPos(l[k], k, gmode), gr = [], G = "html:not([data-studio-login]) div:has(> h1.text-19)";
      if (gp.y > 0) gr.push("margin-top:calc((100vh - " + (k === "phone" ? 200 : 240) + "px) * " + (gp.y / 100).toFixed(3) + ") !important");
      if (gp.s !== 100) gr.push("transform:scale(" + (gp.s / 100).toFixed(2) + ");transform-origin:50% 0");
      if (gr.length) css.push("@media " + DEVICES[k].media + "{" + G + "{" + gr.join(";") + ";transition:margin-top .3s ease,transform .3s ease}}");
    });
    Object.keys(DEVICES).forEach(function (k) {
      var v = l[k], dv = DEVICES[k];
      if (!v.on) return;
      var r = [], s = v.icon / 100, sp = v.spacing / 100;
      var root = ["--app-w:" + Math.round(dv.appW * Math.max(1, s)) + "px !important",
        "--app-h:" + Math.round(dv.appH + 48 * (s - 1) - (v.labels ? 0 : 22)) + "px !important",
        "--app-x-gap:" + Math.round(dv.gapX * sp) + "px !important",
        "--app-y-gap:" + Math.max(0, Math.round(dv.gapY * sp + (sp - 1) * 12)) + "px !important"];
      r.push("html:root{" + root.join(";") + "}");
      // Umbrel's icon is 48 px, or 64 px on screens 768 px and wider
      if (s !== 1) r.push('button.group[class*="--app-w"] > div.aspect-square{width:calc(var(--studio-icon) * ' + s + ') !important;border-radius:calc(var(--studio-icon) * ' + (0.21 * s).toFixed(3) + ') !important}');
      if (!v.labels) r.push('button.group[class*="--app-w"] > :not(div.aspect-square){display:none !important}');
      if (v.greeting === "hidden") r.push("h1.text-19{display:none !important}");
      if (v.greeting === "custom" && v.greetingText) r.push("h1.text-19{font-size:0 !important}h1.text-19::after{content:" + cssText(v.greetingText) + ";font-size:var(--studio-h1);line-height:1.15}");
      if (v.logoMode === "hidden" || !v.logo) r.push("div:has(> h1.text-19) > svg{display:none !important}");
      else if (v.logoMode === "custom" && l.logoImg) r.push("div:has(> h1.text-19) > svg{display:none !important}" +
        "div:has(> h1.text-19)::before{content:\"\";display:block;width:min(240px,70vw);height:" + (k === "phone" ? 40 : 56) + "px;background:url(" + cssText(l.logoImg.url) + ") center/contain no-repeat}");
      // Umbrel's Search button on the home screen (kit 2.16); Ctrl+K still opens search
      if (!v.search) r.push("div.flex.h-full.w-full.flex-col.items-center.justify-between > button.umbrel-material-context-menu:has(canvas){display:none !important}");
      if (v.dock !== 100) r.push(".shadow-dock-drop{zoom:" + (v.dock / 100) + "}");
      css.push("@media " + dv.media + "{" + r.join("\n") + "}");
    });
    l.hiddenApps.forEach(function (id) { css.push('.grid.content-center > div:has(img[data-studio-orig*="/' + id + '/icon."]){display:none !important}'); });
    l.hiddenDock.forEach(function (id) { css.push('.shadow-dock-drop > div:has([data-studio-dock="' + id + '"]){display:none !important}'); });
    // the dock's order (Layout > Arrange, kit 2.17)
    ((config && config.dial && config.dial.sort === "mine" && config.dial.order) || []).filter(function (x) { return x.indexOf("dock:") === 0; })
      .forEach(function (x, i) { css.push('.shadow-dock-drop > div:has([data-studio-dock="' + x.slice(5) + '"]){order:' + (i + 1) + "}"); });
    // shorter fades and slides: things appear sooner, nothing else changes
    var SNAPPY = ".animate-in{animation-duration:.18s !important;animation-delay:0s !important}" +
      ".umbrel-window-wallpaper{animation-duration:.2s !important;animation-delay:0s !important}" +
      '.umbrel-sheet-zoom[data-state="open"]{animation-duration:.18s !important}.umbrel-sheet-zoom[data-state="closed"]{animation-duration:.12s !important}' +
      "img.transition-opacity{transition-duration:.15s !important}";
    if (l.snappy) css.push(SNAPPY);
    css.push(winbgCss(l.winbg));
    // kit 2.24.1: Lighter effects is no longer a separate setting: Window background covers the windows everywhere,
    // and phones (where live blur costs most) always get the light version, unless Umbrel's own blur is chosen
    var liteMode = l.winbg === "umbrel" ? "off" : "phone";
    if (liteMode !== "off") {
      // Lighter effects: Umbrel's live blur and glass are the heaviest work a phone does here, so they are
      // switched off and the glass becomes a solid dark tint instead. Your wallpaper stays sharp.
      // (the login screen keeps Umbrel's blurred wallpaper: it is built from a small, enlarged copy that only looks
      // right blurred, and a still screen costs almost nothing to blur)
      var NL = "html:not([data-studio-login]) ";
      var lite = "html:root:not([data-studio-login]){--wallpaper-blur:0px !important}" +
        "html:root{--material-blur:0px !important;--window-background-blur:0px !important;" +
          "--material-tint-opacity:.85 !important;--window-background-tint-opacity:.9 !important}" +
        "*,*::before,*::after{backdrop-filter:none !important;-webkit-backdrop-filter:none !important}" +
        "html .shadow-dock-drop > div[aria-hidden]:first-child{backdrop-filter:none !important;-webkit-backdrop-filter:none !important;background-color:rgba(0,0,0,.55) !important}" +
        ".umbrel-window-wallpaper," + NL + "img.absolute[class*=\"blur-\"]{display:none !important}" +
        NL + "img[data-wallpaper-full]," + NL + "img.scale-125,img[data-studio-backdrop],[class*=\"drop-shadow\"]{filter:none !important}" +
        // App Store: glows and reflections behind every icon, and sections that sharpen from a blur as you scroll
        ".umbrel-store-reveal,.umbrel-store-reveal-soft{filter:none !important}" +
        ["div.blur-sm", "div.blur-md", "div.blur-lg", "div.blur-xl", "div.blur-2xl", "div.blur-3xl", 'div[class*="blur-["]', 'div.opacity-10[class*="mask-image"]'].map(function (x) { return NL + x; }).join(",") + "{display:none !important}" +
        // Firefox redraws a masked scrolling panel on every scroll step: drop the soft fade at the panel edges,
        // and the large shadow around windows
        '[class*="umbrel-fade-scroller"],[class*="wallpaper-fade-scroller"]{mask-image:none !important;-webkit-mask-image:none !important}' +
        ".umbrel-window-shadow{box-shadow:none !important}" +
        ".studio-panel{background:rgba(22,22,26,.97) !important}" + SNAPPY;
      css.push("@media (max-width: 767px), (hover: none) and (pointer: coarse){" + lite + "}");
    }
    return css.join("\n");
  }
  // kit 2.22.4: Appearance > Window background, the same for every window (Umbrel's Settings, Storage Manager, App
  // settings, Files... and Harrbor's) and for the dial. Measured on the live dashboard, Umbrel builds a window from:
  // the wallpaper's 480 px copy shown full-screen behind it (zoomed 125 %, blurred 12 px), the same 480 px copy again
  // inside the window (img.umbrel-window-wallpaper, blurred), a 70 % black tint, and for dialogs a full-screen layer
  // and the window itself blurring what is behind them (24 px and 80 px, the expensive "blur behind" kind).
  // Without their blur the 480 px copies look blocky, so both modes hide them instead of un-blurring them.
  //   dark   = every window is one dark tile (12,12,16 at 93 %, dialogs on top of a window 97 %) over the sharp full-size wallpaper; the page around a
  //            window gets the same 50 % shade everywhere. No blur at all.
  //   soft   = the same tiles and shade, and behind them Umbrel's blurred 480 px copy (a still picture: blurred once
  //            when a window opens, not redone while scrolling). No blur-behind layers.
  //   umbrel = Umbrel's own glass, unchanged.
  var WIN_TILE = "rgba(12,12,16,.93)", WIN_TOP = "rgba(12,12,16,.97)", WIN_SHADE = "rgba(0,0,0,.5)";   // WIN_TOP: dialogs, which always sit on another window
  function winbgCss(mode) {
    if (mode === "umbrel") return "";
    var NL = "html:not([data-studio-login]) ", nob = "backdrop-filter:none !important;-webkit-backdrop-filter:none !important";
    var css =
      // inside Umbrel's windows: no wallpaper copy, the tint becomes the tile
      "img.umbrel-window-wallpaper,.umbrel-window-wallpaper{display:none !important}" +
      ".umbrel-window-surface-top{background:transparent !important}" +
      ".umbrel-window-tint{background:" + WIN_TILE + " !important}" +
      // the page around a big window (Settings, App Store...): a shade drawn by the window's own shadow, no extra layer
      ".umbrel-window-shadow{box-shadow:0 0 0 200vmax " + WIN_SHADE + ",0 30px 80px rgba(0,0,0,.45) !important}" +
      // dialogs (Storage Manager, Troubleshoot, Users...): the same shade and the same tile, no blur behind
      "div.fixed.inset-0.z-50[data-state]{" + nob + ";background:" + WIN_SHADE + " !important}" +
      ".umbrel-material-modal{" + nob + ";background:" + WIN_TOP + " !important}" +
      // Harrbor's windows (rows in Settings and Harrbor classic): they open on top of Settings, so the dialog tile
      ".studio-overlay,.studio-overlay.is-native,.studio-overlay.is-native.is-sheet{" + nob + ";background:" + WIN_SHADE + " !important}" +
      ".studio-panel.is-native:not(.is-embedded),.studio-panel:not(.is-native){" + nob + ";background:" + WIN_TOP + " !important}" +
      // the dial: the same dark glass, without blur
      ".studio-dial-glass{" + nob + ";background:rgba(12,12,16,.55) !important}.studio-dial-disc .studio-dial-glass{background:rgba(12,12,16,.72) !important}" +
      ".studio-dial-name.is-pill{" + nob + ";background:rgba(12,12,16,.9) !important}" +
      // kit 2.23.1: the dial button looks like the dial's own buttons (Files, Settings): dark glass, soft white edge,
      // white symbol; Umbrel's tinted dock glass under it is hidden
      ".shadow-dock-drop:has(.studio-dial-btn) > div[aria-hidden]{opacity:0 !important}" +
      // kit 2.24.1: in the ring's own design: the ring's dark glass and its fine edge line
      ".studio-dial-btn{background:rgba(12,12,16,.72) !important;box-shadow:inset 0 0 0 1px rgba(255,255,255,.14) !important}" +
      ".studio-dial-btn:hover{box-shadow:inset 0 0 0 1px rgba(255,255,255,.24) !important}";
    if (mode === "dark") css += NL + "img.fixed.inset-0.scale-125{display:none !important}";   // the blocky 480 px copy behind windows
    return css;
  }
  var layoutStyle = document.createElement("style");
  layoutStyle.id = "umbrel-studio-layout";
  (document.head || document.documentElement).appendChild(layoutStyle);
  var wallStyle = document.createElement("style");
  wallStyle.id = "umbrel-studio-wallpaper";
  (document.head || document.documentElement).appendChild(wallStyle);
  var DEVICE_MQ = { desktop: "(orientation: landscape)", phone: "(orientation: portrait)" };
  function wallCss(draft) {
    var css = ["img[data-studio-backdrop]{display:none}"];
    config.wallpaper.images.forEach(function (im) {
      var adj = draft && draft.name === im.name ? draft.adjust : im.adjust;
      if (!adj) return;
      ["desktop", "phone"].forEach(function (dev) {
        var a = adj[dev];
        if (adjIsDefault(a)) return;
        var sel = 'img[data-studio-wall="' + im.name + '"]:not([data-studio-backdrop])', r;
        if (a.fit) r = 'img[data-studio-main][data-studio-wall="' + im.name + '"]' + "{object-fit:contain !important;object-position:50% 50% !important;transform:none !important}" +
          'img[data-studio-backdrop][data-studio-wall="' + im.name + '"]{display:block !important}';
        else r = sel + "{object-position:" + a.x + "% " + a.y + "% !important;transform:scale(" + a.z + ");transform-origin:" + a.x + "% " + a.y + "%}";
        css.push("@media " + DEVICE_MQ[dev] + "{" + r + "}");
      });
    });
    return css.join("\n");
  }
  var wallDraft = null;  // framing being edited right now (shown live, not saved yet)
  function applyWallCss(draft) { if (draft !== undefined) wallDraft = draft; var css = wallCss(wallDraft); if (wallStyle.textContent !== css) wallStyle.textContent = css; }
  applyWallCss();
  function applyLayout() { var css = layoutCss(config.layout); if (layoutStyle.textContent !== css) layoutStyle.textContent = css; }
  applyLayout();
  function applyLook(look) { var css = lookCss(look || live().appearance); if (lookStyle.textContent !== css) lookStyle.textContent = css; }
  applyLook();
  function cacheConfig() { try { localStorage.setItem(CACHE_KEY, JSON.stringify(config)); } catch (e) {} }

  function token() { try { return localStorage.getItem("umbrel-auth-token") || ""; } catch (e) { return ""; } }

  // ------------------------------------------------------------------ app addresses
  // Umbrel opens an app at <dashboard>:<port>, which the firewall blocks. With the app router installed,
  // every app also has its own address (https://<app id>.<dashboard>/); Studio sends the click there.
  var LINKS_KEY = "umbrel-studio-applinks", KNOWN_APPS_KEY = "umbrel-studio-known-apps", appLinks = {}, knownAppIds = null;
  try { appLinks = JSON.parse(localStorage.getItem(LINKS_KEY)) || {}; } catch (e) {}
  try { knownAppIds = JSON.parse(localStorage.getItem(KNOWN_APPS_KEY) || "null"); } catch (e) {}
  var linksInFlight = null, linksAt = 0;
  function refreshAppLinks(force) {   // one request at a time; returns immediately if called offline, revalidates in background
    if (!token()) return Promise.reject(new Error("not logged in"));
    if (linksInFlight) return linksInFlight;
    if (!force && Date.now() - linksAt < 20000) return Promise.resolve(appLinks);
    linksInFlight = api("GET", "/apps").then(function (j) {
      linksInFlight = null; linksAt = Date.now();
      if (j && j.ports) { appLinks = j.ports; try { localStorage.setItem(LINKS_KEY, JSON.stringify(appLinks)); } catch (e) {} }
      if (j && Array.isArray(j.apps)) {
        knownAppIds = j.apps.map(function (a) { return String(a.id || "").toLowerCase(); }).filter(Boolean);
        try { localStorage.setItem(KNOWN_APPS_KEY, JSON.stringify(knownAppIds)); } catch (e) {}
      }
      return appLinks;
    }, function (err) { linksInFlight = null; throw err; });
    return linksInFlight;
  }
  function needsConnection(what) {
    var msg = (what ? what + " needs a connection to your server." : "This action needs a connection to your server.");
    if (typeof umToast === "function") { try { umToast.info("Needs a connection", { description: msg, duration: 4000 }); return; } catch (e) {} }
    if (typeof ask === "function") ask("Needs a connection\n\n" + msg, "OK").catch(function () {});
  }
  function appAddress(url) {   // {to: its own address} | {to: Studio's server-side redirect} (not known yet) | null
    if (typeof url !== "string" && !(url instanceof URL)) return null;
    var u; try { u = new URL(String(url), location.href); } catch (e) { return null; }
    if (u.hostname !== location.hostname || !u.port || u.port === location.port) return null;
    var rest = (u.pathname || "/") + u.search + u.hash, base = appLinks[u.port];
    if (base) return { to: base.replace(/\/$/, "") + rest };
    // not in the list yet (a fresh phone, a new app): the new tab asks Studio's server, which redirects it.
    // Never an empty tab filled in later: phones pause the dashboard tab as soon as the new tab shows.
    return { to: location.origin + "/studio/open?port=" + u.port + "&path=" + encodeURIComponent(rest), unknown: true };
  }
  var nativeOpen = window.open;
  window.open = function (url, target, features) {
    var a = appAddress(url);
    if (!a) return nativeOpen.apply(window, arguments);
    if (!studioOnline) { needsConnection("Opening this app"); return null; }
    var t = (!features && (!target || target === "_blank")) ? windowTarget(a.to) : null;
    if (t) {   // shown as a window inside the dashboard
      var w = wmOpen(t);
      return { closed: false, focus: function () { wmShow(w); }, close: function () { wmClose(w); }, blur: function () {}, postMessage: function () {} };
    }
    if (a.unknown) refreshAppLinks(true).catch(function () {});
    return nativeOpen.call(window, a.to, target || "_blank", features);
  };
  document.addEventListener("click", function (e) {
    var link = e.target && e.target.closest ? e.target.closest("a[href]") : null;
    if (!link || e.defaultPrevented || e.button !== 0 || e.ctrlKey || e.metaKey) return;
    if (!appAddress(link.href)) return;
    e.preventDefault();
    window.open(link.href, link.target || "_blank");
  }, true);
  function api(method, path, body, ctype) {
    if (!studioOnline && method !== "GET") return Promise.reject(new Error("Needs a connection"));
    var headers = { Authorization: "Bearer " + token() };
    if (ctype) headers["Content-Type"] = ctype;
    return fetch(API + path, { method: method, headers: headers, body: body, cache: "no-store" }).then(function (r) {
      return r.json().catch(function () { return {}; }).then(function (j) {
        if (!r.ok) throw new Error(j.error || ("HTTP " + r.status));
        return j;
      });
    });
  }
  function menuCacheGet(k, dflt) {
    try { var v = JSON.parse(localStorage.getItem("umbrel-studio-cache-" + k) || "null"); return v !== null ? v : dflt; } catch (e) { return dflt; }
  }
  function menuCacheSet(k, v) { try { localStorage.setItem("umbrel-studio-cache-" + k, JSON.stringify(v)); } catch (e) {} }
  function offlineNoteEl() { return !studioOnline ? el("div", { class: "studio-offline-note", text: "Offline \u00b7 showing last saved data" }) : null; }
  // snapshot current keyed rows before re-rendering a list, then animate added/removed rows gracefully
  function snapshotRows(container) {
    var out = {};
    if (!container) return out;
    [].forEach.call(container.querySelectorAll("[data-row-key]"), function (r, idx) {
      if (r.classList.contains("is-row-leaving")) return;
      out[r.getAttribute("data-row-key")] = { el: r.cloneNode(true), idx: idx };
    });
    return out;
  }
  function diffRows(container, prev) {
    if (!container || !prev || !Object.keys(prev).length) return;
    var nowKeys = {};
    [].forEach.call(container.querySelectorAll("[data-row-key]"), function (r) {
      var k = r.getAttribute("data-row-key");
      nowKeys[k] = 1;
      if (!prev[k]) {
        r.classList.add("is-row-entering");
        setTimeout(function () { if (r.isConnected) r.classList.remove("is-row-entering"); }, 300);
      }
    });
    Object.keys(prev).forEach(function (k) {
      if (nowKeys[k]) return;
      var ghost = prev[k].el;
      ghost.classList.remove("is-row-entering");
      ghost.removeAttribute("data-row-key");
      var kids = container.children;
      if (prev[k].idx < kids.length) container.insertBefore(ghost, kids[prev[k].idx]);
      else container.appendChild(ghost);
      void ghost.offsetHeight;
      ghost.classList.add("is-row-leaving");
      setTimeout(function () { if (ghost.parentNode) ghost.remove(); }, 260);
    });
  }
  // kit 2.34: underline-drop morph when the welcome greeting name changes after background sync
  var greetingAnimBusy = false;
  function animateGreetingName(h1, oldName, newName) {
    if (!h1 || !oldName || !newName || oldName === newName || greetingAnimBusy) return false;
    var txt = h1.textContent || "", idx = txt.lastIndexOf(oldName);
    if (idx < 0) return false;
    var still = false; try { still = window.matchMedia("(prefers-reduced-motion: reduce)").matches; } catch (e) {}
    var pre = txt.slice(0, idx), post = txt.slice(idx + oldName.length);
    if (still) { h1.textContent = pre + newName + post; return false; }
    greetingAnimBusy = true;
    var word = el("span", { class: "studio-greet-word", text: oldName });
    var line = el("i", { class: "studio-greet-line", "aria-hidden": "true" });
    var morph = el("span", { class: "studio-greet-morph" }, [el("span", { class: "studio-greet-clip" }, [word]), line]);
    h1.textContent = "";
    if (pre) h1.appendChild(document.createTextNode(pre));
    h1.appendChild(morph);
    if (post) h1.appendChild(document.createTextNode(post));
    void morph.offsetWidth;
    line.classList.add("is-on");
    word.classList.add("is-down");
    setTimeout(function () {
      if (!morph.isConnected) { greetingAnimBusy = false; return; }
      word.classList.add("is-ready");
      word.textContent = newName;
      void word.offsetWidth;
      word.classList.remove("is-ready", "is-down");
    }, 260);
    setTimeout(function () {
      if (line.isConnected) line.classList.remove("is-on");
    }, 560);
    setTimeout(function () {
      if (h1.isConnected) h1.textContent = pre + newName + post;
      greetingAnimBusy = false;
    }, 820);
    return true;
  }
  function unwrapUserPayload(res) {
    var d = res && res.data;
    if (d && d.json !== undefined) d = d.json;
    return d;
  }
  var cachedUserName = "";
  try { cachedUserName = localStorage.getItem(USER_NAME_KEY) || ""; } catch (e) {}
  trpcDiffHandlers.push(function (path, input, prevRes, nextRes) {
    if (path === "user.get") {
      var u0 = unwrapUserPayload(prevRes), u1 = unwrapUserPayload(nextRes);
      var n0 = (u0 && (u0.name || u0.username)) || cachedUserName;
      var n1 = (u1 && (u1.name || u1.username)) || "";
      if (n1) {
        cachedUserName = n1;
        try { localStorage.setItem(USER_NAME_KEY, n1); } catch (e) {}
      }
      if (n0 && n1 && n0 !== n1 && location.pathname === "/") {
        var h1 = document.querySelector("h1.text-19");
        if (h1 && animateGreetingName(h1, n0, n1)) return 900;
      }
    }
    if (path === "apps.list" && typeof dialApplyList === "function") {
      var list = unwrapUserPayload(nextRes);
      if (Array.isArray(list)) {
        var mapped = list.map(function (a) { return { id: a.id, name: a.name || appName(a.id), icon: a.icon }; });
        dialApplyList(mapped);
      }
    }
  });
  var localEdits = 0;   // bumped by every local change, so a slower background refresh never overwrites it
  function save() {
    localEdits++;
    cacheConfig();
    applyAll();
    return api("PUT", "/config", JSON.stringify(config), "application/json");
  }

  // ------------------------------------------------------------------ replacing images
  function rotating() { var w = live().wallpaper; return w.managed && w.rotate > 0 && w.images.length >= 2; }
  function shownImage(at) {
    // when rotating, every device works the picture out from the clock, so they all stay in step
    var w = live().wallpaper;
    if (!w.managed || !w.images.length) return null;
    if (rotating()) return w.images[Math.floor((at || Date.now()) / (w.rotate * 60000)) % w.images.length];
    for (var i = 0; i < w.images.length; i++) if (w.images[i].name === w.current) return w.images[i];
    return null;
  }
  function wallpaperUrl() { var im = shownImage(); return im ? im.url : null; }
  // the copy of a wallpaper that suits this screen (kit 2.15): the smallest screen-sized copy that still covers the
  // screen at full sharpness (zoom included), or the original when none does (4K screens, wide pictures on phones)
  function fitOf(url) {
    var imgs = config.wallpaper.images, im = null;
    for (var i = 0; i < imgs.length; i++) if (imgs[i].url === url) { im = imgs[i]; break; }
    if (!im || !im.fit || !im.fit.v.length) return url;
    var dpr = window.devicePixelRatio || 1, sw = (screen.width || innerWidth) * dpr, sh = (screen.height || innerHeight) * dpr;
    var z = 1, a = im.adjust || {};
    [a.desktop, a.phone].forEach(function (x) { if (x && x.z > z) z = x.z; });
    var long = Math.max(im.fit.w, im.fit.h), need = Math.max(sw / im.fit.w, sh / im.fit.h) * long * z;
    var pick = null;
    im.fit.v.slice().sort(function (p, q) { return p[1] - q[1]; }).forEach(function (v) { if (!pick && v[1] >= need * 0.92) pick = v[0]; });
    return pick || url;
  }
  // the wallpaper actually on screen; it only moves to a new picture through a fade (see fadeWallpaper)
  var shownWall = wallpaperUrl();
  (function preloadWallpaper() {
    var u = wallpaperUrl();
    if (!u) return;
    var l = document.createElement("link");
    l.rel = "preload"; l.as = "image"; l.href = fitOf(u); l.setAttribute("fetchpriority", "high");
    (document.head || document.documentElement).appendChild(l);
  })();
  function iconKey(url) {
    var m = DOCK_RE.exec(url); if (m) return "dock:" + m[1].toLowerCase();
    m = APP_RE.exec(url); if (m) return "app:" + m[1].toLowerCase();
    return null;
  }
  function isManaged(url) { return typeof url === "string" && (WALLPAPER_RE.test(url) || DOCK_RE.test(url) || APP_RE.test(url)); }
  function mapUrl(url) {
    if (typeof url !== "string") return url;
    if (WALLPAPER_RE.test(url)) { if (shownWall) return fitOf(shownWall); }
    var k = iconKey(url);
    var icons = live().icons;
    if (k && icons[k]) return icons[k].url;
    if (k && k.indexOf("app:") === 0) return "/studio/api/app-icon/" + k.slice(4);
    return url;
  }
  function mapCss(v) {
    // swap the address inside url(...) in a CSS value such as background-image
    return typeof v !== "string" ? v : v.replace(/url\((['"]?)([^'")]+)\1\)/g, function (all, q, u) { return "url(" + q + mapUrl(u) + q + ")"; });
  }
  // remember app names as Studio sees them on screen, so the Icons tab can list your apps
  var APPS_KEY = "umbrel-studio-apps", seenApps = {};
  try { seenApps = JSON.parse(localStorage.getItem(APPS_KEY)) || {}; } catch (e) {}
  // kit 2.18.23: each app's own icon address, from Umbrel's app list. Community apps (Foto Scale) keep their icon
  // elsewhere than Umbrel's gallery, so the dial showed them blank.
  var ICONS_KEY = "umbrel-studio-app-icons", appIcons = {};
  try { appIcons = JSON.parse(localStorage.getItem(ICONS_KEY)) || {}; } catch (e) {}
  function remoteGalleryIcon(id) { return "https://getumbrel.github.io/umbrel-apps-gallery/" + id + "/icon.svg"; }
  function galleryIcon(id) { return "/studio/api/app-icon/" + id; }
  function ownIcon(id) { return appIcons[id] || galleryIcon(id); }
  function noteApp(url, name) {
    var m = APP_RE.exec(url || ""); if (!m) return;
    var id = m[1].toLowerCase();
    if (!name || seenApps[id] === name) return;
    seenApps[id] = name;
    try { localStorage.setItem(APPS_KEY, JSON.stringify(seenApps)); } catch (e) {}
    if (typeof panel !== "undefined" && panel && activeTab === tabOf("icons")) setTimeout(function () { if (panel && activeTab === tabOf("icons")) openStudio(); }, 0);
  }

  var srcDesc = Object.getOwnPropertyDescriptor(HTMLImageElement.prototype, "src");
  var origSetAttr = Element.prototype.setAttribute;
  function remember(img, url) {
    // keep Umbrel's own address on the element, so Restore can put it back
    if (isManaged(url)) origSetAttr.call(img, "data-studio-orig", url);
  }
  if (srcDesc && srcDesc.set) {
    Object.defineProperty(HTMLImageElement.prototype, "src", {
      configurable: true, enumerable: srcDesc.enumerable,
      get: function () { return srcDesc.get.call(this); },
      set: function (v) { remember(this, v); srcDesc.set.call(this, mapUrl(v)); }
    });
  }
  // Umbrel shows its wallpaper as a <picture> whose <source srcset> (AVIF, in two sizes) wins over
  // the <img src>, so the srcset is redirected as well
  // Umbrel loads a tiny preview of its wallpaper wherever the picture is blurred (window backgrounds,
  // glows, the soft copy behind windows); Studio hands those spots its own small copy, not the full photo
  var SMALL_RE = /generated-avif\/(thumbnails|small)\//;
  function smallOf(url) {
    var imgs = config.wallpaper.images;
    for (var i = 0; i < imgs.length; i++) if (imgs[i].url === url) return imgs[i].small || url;
    return url;
  }
  function mapSrcset(v) {
    if (typeof v !== "string" || !WALLPAPER_RE.test(v)) return v;
    if (!shownWall) return v;
    return SMALL_RE.test(v) ? smallOf(shownWall) : fitOf(shownWall);
  }
  // the sharp, full-screen wallpaper (not one of the blurred copies)
  function isMainWall(im) {
    if (im.classList.contains("scale-125")) return false;
    if (im.hasAttribute("data-wallpaper-full")) return true;
    var p = im.parentElement, s = p && p.tagName === "PICTURE" ? p.querySelector("source") : null;
    return !!s && /generated-avif\/(medium|large)\//.test(s.getAttribute("data-studio-orig-srcset") || "");
  }
  function rememberSet(node, v) { if (typeof v === "string" && WALLPAPER_RE.test(v)) origSetAttr.call(node, "data-studio-orig-srcset", v); }
  Element.prototype.setAttribute = function (name, value) {
    if (typeof name === "string") {
      var n = name.toLowerCase();
      if (this instanceof HTMLImageElement && n === "src") { remember(this, value); value = mapUrl(value); }
      else if (n === "srcset" && (this instanceof HTMLSourceElement || this instanceof HTMLImageElement)) { rememberSet(this, value); value = mapSrcset(value); }
    }
    return origSetAttr.call(this, name, value);
  };
  [window.HTMLSourceElement, window.HTMLImageElement].forEach(function (C) {
    var d = C && Object.getOwnPropertyDescriptor(C.prototype, "srcset");
    if (!d || !d.set || !d.configurable) return;
    Object.defineProperty(C.prototype, "srcset", { configurable: true, enumerable: d.enumerable,
      get: function () { return d.get.call(this); },
      set: function (v) { rememberSet(this, v); d.set.call(this, mapSrcset(v)); } });
  });
  // the dock draws its icons as CSS backgrounds: catch those the same way, before they download
  var styleProto = Object.getPrototypeOf(document.documentElement.style), bgDesc = null;
  while (styleProto && !(bgDesc = Object.getOwnPropertyDescriptor(styleProto, "backgroundImage"))) styleProto = Object.getPrototypeOf(styleProto);
  var bgOrig = new WeakMap();
  if (bgDesc && bgDesc.set && bgDesc.configurable) {
    Object.defineProperty(styleProto, "backgroundImage", {
      configurable: true, enumerable: bgDesc.enumerable,
      get: function () { return bgDesc.get.call(this); },
      set: function (v) {
        if (typeof v === "string" && v.indexOf("url(") >= 0 && isManaged(v)) { bgOrig.set(this, v); v = mapCss(v); }
        bgDesc.set.call(this, v);
      }
    });
  }
  // some browsers keep these settings on each element instead of a shared place; for those, Studio
  // swaps the picture the moment the style is written (before the screen is drawn), via fixStyle below
  function fixStyle(node) {
    var st = node.style, cur = st && st.backgroundImage;
    if (!cur || cur.indexOf("url(") < 0) return;
    var orig = bgOrig.get(st);
    if (!orig || (cur !== orig && cur !== mapCss(orig) && isManaged(cur))) {
      if (!isManaged(cur)) return;
      orig = cur; bgOrig.set(st, orig);
    }
    var dm = DOCK_RE.exec(orig);
    if (dm && node.getAttribute("data-studio-dock") !== dm[1].toLowerCase()) origSetAttr.call(node, "data-studio-dock", dm[1].toLowerCase());
    var want = mapCss(orig);
    if (cur !== want) st.backgroundImage = want;
  }
  function applyStyles() {
    var els = document.querySelectorAll('[style*="url("]');
    for (var i = 0; i < els.length; i++) fixStyle(els[i]);
  }

  // fade from the old wallpaper to the new one: a copy of the old picture sits on top while the real
  // wallpaper switches underneath, and once the new picture has loaded the copy fades away
  var fadeBusy = false;
  function wallpaperImgs() {
    return [].filter.call(document.querySelectorAll("img[data-studio-orig]"), function (im) {
      return WALLPAPER_RE.test(im.getAttribute("data-studio-orig")) && !im.closest(".settings-list-row") && im.getBoundingClientRect().width >= 150;
    });
  }
  function fadeWallpaper() {
    var target = wallpaperUrl();
    if (target === shownWall || fadeBusy) return;
    var imgs = wallpaperImgs();
    var still = false;
    try { still = window.matchMedia("(prefers-reduced-motion: reduce)").matches; } catch (e) {}
    if (!imgs.length || still || document.visibilityState === "hidden") { shownWall = target; return; }
    fadeBusy = true;
    var copies = imgs.map(function (im) {
      var c = im.cloneNode(false);
      ["srcset", "data-studio-orig", "loading"].forEach(function (a) { c.removeAttribute(a); });
      origSetAttr.call(c, "data-studio-fade", "1");
      origSetAttr.call(c, "aria-hidden", "true");
      srcDesc.set.call(c, im.currentSrc || im.src);
      c.style.pointerEvents = "none";
      c.style.opacity = "1";
      var anchor = im.parentElement && im.parentElement.tagName === "PICTURE" ? im.parentElement : im;
      anchor.parentNode.insertBefore(c, anchor.nextSibling);
      return c;
    });
    shownWall = target;
    applyImages();
    var main = imgs.filter(isMainWall)[0] || imgs[0], done = false;
    function reveal() {
      if (done) return; done = true;
      copies.forEach(function (c) { c.style.transition = "opacity 0.9s ease"; void c.offsetWidth; c.style.opacity = "0"; });
      setTimeout(function () { copies.forEach(function (c) { c.remove(); }); fadeBusy = false; fadeWallpaper(); }, 1000);
    }
    if (main.complete && main.naturalWidth && main.currentSrc.indexOf(target || "/assets/wallpapers/") >= 0) setTimeout(reveal, 30);
    else { main.addEventListener("load", reveal, { once: true }); main.addEventListener("error", reveal, { once: true }); }
    setTimeout(reveal, 4000);  // never leave the old picture on screen for long
  }
  function applyImages() {
    fadeWallpaper();
    var imgs = document.querySelectorAll("img");
    for (var i = 0; i < imgs.length; i++) {
      var img = imgs[i];
      if (img.hasAttribute("data-studio-fade") || img.hasAttribute("data-studio-backdrop")) continue;
      var orig = img.getAttribute("data-studio-orig");
      var cur = img.getAttribute("src") || "";
      if (!orig && isManaged(cur)) { orig = cur; origSetAttr.call(img, "data-studio-orig", cur); }
      if (!orig) continue;
      noteApp(orig, img.getAttribute("alt"));
      // Umbrel's own wallpaper picker (in Settings on wide screens) keeps showing Umbrel's pictures
      var want = img.closest(".settings-list-row") ? orig : mapUrl(orig);
      if (cur !== want) srcDesc.set.call(img, want);
    }
    var byUrl = {};
    config.wallpaper.images.forEach(function (im) { byUrl[im.url] = im.name; });
    for (var k = 0; k < imgs.length; k++) {
      var wi = imgs[k];
      if (wi.hasAttribute("data-studio-fade") || wi.hasAttribute("data-studio-backdrop")) continue;
      var wo = wi.getAttribute("data-studio-orig");
      if (!wo || !WALLPAPER_RE.test(wo) || wi.closest(".settings-list-row")) continue;
      var nm = byUrl[wi.getAttribute("src")] || "";
      if ((wi.getAttribute("data-studio-wall") || "") !== nm) { if (nm) origSetAttr.call(wi, "data-studio-wall", nm); else wi.removeAttribute("data-studio-wall"); }
      var anchor = wi.parentElement && wi.parentElement.tagName === "PICTURE" ? wi.parentElement : wi;
      var bd = anchor.previousElementSibling && anchor.previousElementSibling.hasAttribute("data-studio-backdrop") ? anchor.previousElementSibling : null;
      var isMain = !!nm && isMainWall(wi);
      if (isMain !== wi.hasAttribute("data-studio-main")) { if (isMain) origSetAttr.call(wi, "data-studio-main", ""); else wi.removeAttribute("data-studio-main"); }
      if (!isMain) { if (bd) bd.remove(); continue; }
      if (!bd) {
        bd = wi.cloneNode(false);
        ["srcset", "data-studio-orig", "loading", "data-studio-main", "data-wallpaper-full"].forEach(function (a) { bd.removeAttribute(a); });
        origSetAttr.call(bd, "data-studio-backdrop", "1"); origSetAttr.call(bd, "aria-hidden", "true");
        bd.style.objectFit = "cover"; bd.style.filter = "blur(48px) brightness(0.7) saturate(1.2)"; bd.style.transform = "scale(1.2)"; bd.style.pointerEvents = "none";
        anchor.parentNode.insertBefore(bd, anchor);
      }
      if (bd.getAttribute("src") !== wi.getAttribute("src")) srcDesc.set.call(bd, wi.getAttribute("src"));
      if (bd.getAttribute("data-studio-wall") !== nm) origSetAttr.call(bd, "data-studio-wall", nm);
    }
    var sets = document.querySelectorAll("source[srcset], img[srcset]");
    for (var j = 0; j < sets.length; j++) {
      var node = sets[j], o2 = node.getAttribute("data-studio-orig-srcset"), c2 = node.getAttribute("srcset") || "";
      if (!o2 && WALLPAPER_RE.test(c2)) { o2 = c2; origSetAttr.call(node, "data-studio-orig-srcset", c2); }
      if (!o2) continue;
      var w2 = node.closest(".settings-list-row") ? o2 : mapSrcset(o2);
      if (c2 !== w2) origSetAttr.call(node, "srcset", w2);
    }
  }

  // ------------------------------------------------------------------ Settings integration
  function textSpans(row) {
    // a settings row holds an icon and a text column (title, description); Umbrel nests these
    // differently on narrow and wide screens, so look for the text column itself
    var col = row.querySelector("span.flex-col");
    if (!col) {
      var kids = row.children;
      for (var i = 0; i < kids.length; i++) if (!kids[i].classList.contains("settings-list-icon") && kids[i].querySelector("span")) { col = kids[i]; break; }
    }
    return col ? col.querySelectorAll(":scope > span") : [];
  }
  var STUDIO_ICON = '<svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 3l1.9 5.1L19 10l-5.1 1.9L12 17l-1.9-5.1L5 10l5.1-1.9z"/><path d="M19 15l.8 2.2L22 18l-2.2.8L19 21l-.8-2.2L16 18l2.2-.8z"/></svg>';
  function firstText(node) {   // the first piece of text inside, however deeply Umbrel wraps it
    var w = document.createTreeWalker(node, NodeFilter.SHOW_TEXT), n;
    while ((n = w.nextNode())) if (n.textContent.trim()) return n.textContent.trim();
    return "";
  }
  function findSettingsRow(title) {
    var rows = document.querySelectorAll(".settings-list-row:not([data-studio-row])");
    for (var i = 0; i < rows.length; i++) {
      var t = textSpans(rows[i])[0];
      // the title text alone: Umbrel adds badges inside some titles ("AI agents (MCP)" + "Beta")
      if (t && (t.textContent.trim() === title || firstText(t) === title)) return rows[i];
    }
    return null;
  }
  function el(tag, attrs, kids) {
    var e = document.createElement(tag);
    for (var k in (attrs || {})) {
      if (attrs[k] === null || attrs[k] === undefined) continue;
      if (k === "text") e.textContent = attrs[k];
      else if (k === "html") e.innerHTML = attrs[k];
      else if (k === "class") e.className = attrs[k];
      else if (k.indexOf("on") === 0) e.addEventListener(k.slice(2), attrs[k]);
      else origSetAttr.call(e, k, attrs[k]);
    }
    (kids || []).forEach(function (c) { if (c) e.appendChild(typeof c === "string" ? document.createTextNode(c) : c); });
    return e;
  }

  // kit 2.20 (One Settings): Studio's parts live in Umbrel's own Settings, each as a native row next to the Umbrel
  // setting it belongs with. A row whose neighbour can't be found (an Umbrel update moved it) goes to a "Harrbor"
  // group at the end, so nothing disappears. The full Studio window stays as safe mode (#harrbor-safe or the link
  // at the bottom of every dialog).
  var NATIVE_ROWS = [
    { id: "appearance", style: "sheet", side: false, after: "Wallpaper", title: "Appearance", desc: "Wallpapers, themes, transparency, icons, dock and layout", tabs: ["visuals", "layout"],
      icon: '<svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="13.5" cy="6.5" r="1.5"/><circle cx="17.5" cy="10.5" r="1.5"/><circle cx="8.5" cy="7.5" r="1.5"/><circle cx="6.5" cy="12.5" r="1.5"/><path d="M12 2C6.5 2 2 6.5 2 12s4.5 10 10 10c.9 0 1.7-.8 1.7-1.7 0-.4-.2-.8-.4-1.1-.3-.3-.4-.7-.4-1.1 0-.9.8-1.7 1.7-1.7H16c3.1 0 5.6-2.5 5.6-5.6C21.9 6 17.5 2 12 2z"/></svg>' },
    { id: "appaddr", style: "sheet", side: true, after: ["umbrelOS*", "Software update"], title: "Harrbor Apps (Desktop / Android)", desc: "Build, update, and download the Windows and Android clients", tabs: ["apps"],
      icon: '<svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3a14 14 0 0 1 0 18M12 3a14 14 0 0 0 0 18"/></svg>' },
    { id: "offsite", style: "sheet", after: "Backups", pill: "More backups", title: "Harrbor backups", desc: "Studio backups, restore points, and server recovery", tabs: ["backup"],
      icon: '<svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M17.5 19a4.5 4.5 0 1 0-1.4-8.8A6 6 0 0 0 4.5 12a3.5 3.5 0 0 0 .5 7z"/><path d="M12 12v6M9.5 15.5 12 18l2.5-2.5"/></svg>' },
    { id: "kitupdate", style: "dialog", after: ["Software update", "umbrelOS*"], pill: "All updates", title: "All updates", desc: "System updates, changelog, and version rollback", tabs: ["updates"],
      icon: '<svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M21 12a9 9 0 1 1-3-6.7L21 8"/><path d="M21 3v5h-5"/></svg>' },
    { id: "speed", style: "dialog", after: "Advanced settings", title: "Speed and diagnostics", desc: "App launch, animations, notifications, network diagnostics, and classic view", tabs: ["optimize"],
      icon: '<svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M13 2 3 14h9l-1 8 10-12h-9z"/></svg>' }
,
    { id: "classic", classic: true, hidden: true, after: "Support", title: "Harrbor classic", desc: "All Harrbor settings in a single view", tabs: [],
      icon: '<svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 3l1.9 5.1L19 10l-5.1 1.9L12 17l-1.9-5.1L5 10l5.1-1.9z"/></svg>' }
  ];
  // kit 2.25: Umbrel's settings that do nothing on a VPS (no Wi-Fi, drives, Thunderbolt; SMB and Tor not wanted) are
  // hidden; Settings search and Speed and diagnostics > Show all of Umbrel's settings bring them back
  var UMBREL_HIDE = ["Wallpaper", "File sharing", "Migration Assistant", "Wi-Fi"];
  var UMBREL_HIDE_ADV = ["umbrelOS Beta Program", "Network", "Thunderbolt", "Remote Tor access"];
  function hideNode(n, on) { if (on) { if (!n.hasAttribute("data-studio-hide")) origSetAttr.call(n, "data-studio-hide", "1"); } else if (n.hasAttribute("data-studio-hide")) n.removeAttribute("data-studio-hide"); }
  function umbrelTidy() {
    var all = !!(config.layout && config.layout.umbrelAll);
    var show = all || !!settingsQuery();
    [].forEach.call(document.querySelectorAll("[data-studio-hide]"), function (n) { if (all) n.removeAttribute("data-studio-hide"); });
    if (location.pathname.indexOf("/settings") !== 0) return;
    UMBREL_HIDE.forEach(function (t) { var r = findSettingsRow(t); if (r) hideNode(r, !show); });
    [].forEach.call(document.querySelectorAll('[role="dialog"] h3'), function (h) {
      if (UMBREL_HIDE_ADV.indexOf(h.textContent.trim()) < 0) return;
      var card = h.closest(".rounded-12"); if (card && !card.closest(".studio-overlay")) hideNode(card, !all);
    });
  }
  setInterval(function () { if (document.visibilityState === "visible" && location.pathname.indexOf("/settings") === 0) { umbrelTidy(); mcpFixDom(); } }, 600);

  // kit 2.26: Umbrel's AI agents window writes the address as http://<this domain>/mcp even on https, so the
  // message it gives you to paste into an AI would send the token unencrypted. On an https page, every copy of
  // that address (on screen, in fields, and in what you copy) becomes https://.
  function mcpProto() { return window.__studioMcpProto || location.protocol; }   // (tests set __studioMcpProto)
  function mcpFix(s) {
    if (typeof s !== "string" || mcpProto() !== "https:") return s;
    var bad = "http://" + location.host + "/mcp";
    return s.indexOf(bad) < 0 ? s : s.split(bad).join("https://" + location.host + "/mcp");
  }
  function mcpFixDom() {
    if (mcpProto() !== "https:") return;
    var bad = "http://" + location.host + "/mcp";
    var w = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT), n;
    while ((n = w.nextNode())) if (n.nodeValue.indexOf(bad) >= 0) n.nodeValue = mcpFix(n.nodeValue);
    [].forEach.call(document.querySelectorAll("input, textarea"), function (f) { if (f.value && f.value.indexOf(bad) >= 0) f.value = mcpFix(f.value); });
  }
  try {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      var clipWrite = navigator.clipboard.writeText.bind(navigator.clipboard);
      navigator.clipboard.writeText = function (t) { return clipWrite(mcpFix(t)); };
    }
  } catch (e) {}
  document.addEventListener("copy", function (e) {   // Ctrl+C, and copy buttons that select text and copy it
    var a = document.activeElement, t;
    if (a && (a.tagName === "TEXTAREA" || a.tagName === "INPUT") && typeof a.selectionStart === "number") t = a.value.slice(a.selectionStart, a.selectionEnd);
    else t = String(window.getSelection ? window.getSelection() : "");
    var f = mcpFix(t);
    if (f !== t && e.clipboardData) { e.clipboardData.setData("text/plain", f); e.preventDefault(); }
  }, true);
  function settingsQuery() {
    var i = document.querySelector('input[type="search"], input[placeholder*="earch"]');
    return i ? i.value.trim().toLowerCase() : "";
  }
  document.addEventListener("input", function (e) {   // re-check right after Umbrel redraws its search results
    if (location.pathname.indexOf("/settings") !== 0 || !e.target || e.target.tagName !== "INPUT") return;
    setTimeout(decorateSettings, 30); setTimeout(decorateSettings, 250);
  }, true);
  function nativeRow(id) { for (var i = 0; i < NATIVE_ROWS.length; i++) if (NATIVE_ROWS[i].id === id) return NATIVE_ROWS[i]; return null; }
  function openNative(id, part) {
    var r = nativeRow(id); if (!r || r.classic) return openStudio(part, null);
    openStudio(part || r.tabs[0], { title: r.title, tabs: r.tabs, row: r.id, style: r.style || "dialog", side: !!r.side, icon: r.icon, desc: r.desc });
  }
  function noResultsMsg() {   // Umbrel's "No settings found for …" line
    var c = document.querySelectorAll(".umbrel-fade-scroller-y p, .umbrel-fade-scroller-y div, .umbrel-fade-scroller-y span");
    for (var i = 0; i < c.length; i++) if (!c[i].children.length && /^No settings found/.test(c[i].textContent.trim())) return c[i];
    return null;
  }
  function harrborGroup(model) {   // the fallback group at the end of Settings, made once
    var g = document.querySelector("[data-studio-group] > .settings-list-group");   // kit 2.22.5: the group, not its section
    if (g) return g;
    var old = document.querySelector("[data-studio-group]"); if (old) old.parentNode.removeChild(old);
    var lists = document.querySelectorAll(".settings-list-group");
    var last = lists[lists.length - 1], msg = !last && noResultsMsg();
    if (!last && !msg) return null;   // kit 2.23.1: a search that matches no Umbrel row at all still shows ours
    var sec = el("section", { class: last ? (last.closest("section") || {}).className || "" : "", "data-studio-group": "1", "aria-label": "Harrbor" });
    g = el("div", { class: model.className });
    sec.appendChild(g);
    var host = last ? last.closest("section") || last : msg;
    host.parentNode.insertBefore(sec, last ? host.nextSibling : host);
    return g;
  }
  // kit 2.22.5: every row lives in its Umbrel category (the section #settings-category-<cat>), right after its
  // neighbour or at the end of that category. With another category's tab open, or hidden by the search, it waits in
  // a hidden holder (so it never lands in the wrong place). The "Harrbor" group at the end is only for a row whose
  // category isn't drawn at all while searching (no Umbrel row of that category matches), or if Umbrel ever stops
  // drawing categories.
  var NATIVE_CAT = { appearance: "account", appaddr: "system", offsite: "storage", kitupdate: "system", speed: "system", classic: "troubleshoot" };
  function findAnchor(spec, scope) {
    var names = [].concat(spec.after || []), rows = scope.querySelectorAll(".settings-list-row:not([data-studio-row])");
    for (var n = 0; n < names.length; n++) {
      var name = names[n], pre = name.slice(-1) === "*" ? name.slice(0, -1) : null;
      for (var i = 0; i < rows.length; i++) {
        var t = textSpans(rows[i])[0]; if (!t) continue;
        var a = t.textContent.trim(), b = firstText(t);
        if (pre ? (a.indexOf(pre) === 0 || (b || "").indexOf(pre) === 0) : (a === name || b === name)) return rows[i];
      }
    }
    return null;
  }
  var rowPark = null;
  function parkRow(row) {
    if (!rowPark || !rowPark.isConnected) { rowPark = el("div", { "data-studio-park": "1", "aria-hidden": "true" }); rowPark.style.display = "none"; document.body.appendChild(rowPark); }
    if (row.parentNode !== rowPark) rowPark.appendChild(row);
    row.removeAttribute("data-studio-at");
  }
  function placeRow(row, spec, q, model) {
    row.style.display = "";
    if (q && (spec.title + " " + spec.desc + " harrbor studio").toLowerCase().indexOf(q) < 0) return parkRow(row);   // the search hides it
    if (spec.hidden && !q) return parkRow(row);   // kit 2.25: only through search (Harrbor classic lives in Speed and diagnostics)
    var sec = document.getElementById("settings-category-" + NATIVE_CAT[spec.id]);
    if (sec) {
      var anchor = findAnchor(spec, sec);
      if (anchor) {
        origSetAttr.call(row, "data-studio-at", "native");
        if (anchor.nextSibling !== row) anchor.parentNode.insertBefore(row, anchor.nextSibling);
        return;
      }
      var groups = sec.querySelectorAll(".settings-list-group"), g = groups[groups.length - 1];
      if (g) { origSetAttr.call(row, "data-studio-at", "end"); if (row.parentNode !== g) g.appendChild(row); return; }
    }
    if (!q && document.querySelector('[id^="settings-category-"]')) return parkRow(row);   // another category's tab is open
    var fg = harrborGroup(model); if (!fg) return parkRow(row);
    origSetAttr.call(row, "data-studio-at", "fallback");
    if (row.parentNode !== fg) fg.appendChild(row);
  }
  function placePill(spec) {
    var sec = document.getElementById("settings-category-" + NATIVE_CAT[spec.id]);
    var host = sec && findAnchor(spec, sec);
    if (!host) {   // its host row is hidden (search, another tab) or gone: a pill that already exists simply waits
      return !!document.querySelector('[data-studio-pill="' + spec.id + '"]') && !findAnchor(spec, document);
    }
    if (host.querySelector('[data-studio-pill="' + spec.id + '"]')) return true;
    var model = host.querySelector("button.umbrel-button, button"), pill;
    if (model) {
      pill = model.cloneNode(true);
      [].forEach.call(pill.querySelectorAll("svg"), function (x) { x.remove(); });
      ["data-state", "aria-expanded", "aria-haspopup", "aria-controls", "id", "disabled"].forEach(function (a) { pill.removeAttribute(a); });
      origSetAttr.call(pill, "type", "button");
    } else {   // kit 2.23.1: Umbrel draws the row as one big button (just a chevron, no action buttons): a button
      // can't hold another button, so the pill is a span that acts like one, in front of the chevron
      pill = el("span", { role: "button", tabindex: "0", class: "studio-row-pill-span" });
      pill.addEventListener("keydown", function (ev) { if (ev.key === "Enter" || ev.key === " ") { ev.preventDefault(); ev.stopPropagation(); openNative(spec.id); } }, true);
      ["pointerdown", "mousedown"].forEach(function (t) { pill.addEventListener(t, function (ev) { ev.stopPropagation(); }, true); });
    }
    pill.textContent = spec.pill;
    origSetAttr.call(pill, "data-studio-pill", spec.id);
    pill.classList.add("studio-row-pill");
    pill.addEventListener("click", function (ev) { ev.preventDefault(); ev.stopPropagation(); openNative(spec.id); }, true);
    var wrap = model ? host.querySelector(":scope > div.flex") : host.querySelector(":scope > span.ml-auto") || host.lastElementChild;
    if (wrap) wrap.insertBefore(pill, wrap.firstChild);
    else model.parentNode.insertBefore(pill, model);
    var old = document.querySelectorAll('[data-studio-pill="' + spec.id + '"]');
    [].forEach.call(old, function (x) { if (x !== pill) x.remove(); });
    return true;
  }
  var rowTpl = null;
  function rowGroupTpl() { return el("div", { class: "settings-list-group divide-y divide-white/8 rounded-24 bg-white/4 overflow-visible" }); }
  function decorateSettings() {
    var wallRow = findSettingsRow("Wallpaper");
    var plain = document.querySelector(".settings-list-group > button.settings-list-row:not([data-studio-row])");
    // a search can leave no plain Umbrel row to copy: the last one seen is kept as the pattern for new rows
    if (plain) rowTpl = plain.cloneNode(true); else plain = rowTpl;
    if (!plain) return;
    var q = settingsQuery();
    NATIVE_ROWS.forEach(function (spec) {
      // kit 2.23.1: Harrbor backups and Harrbor updates are a button on Umbrel's own Backups and umbrelOS rows (no
      // second row for the same thing); only if that row can't be found do they get a row of their own
      if (spec.pill && placePill(spec)) {
        var stray = document.querySelector('[data-studio-row="' + spec.id + '"]'); if (stray) parkRow(stray);
        return;
      }
      var row = document.querySelector('[data-studio-row="' + spec.id + '"]');
      if (!row) {
        row = plain.cloneNode(true);
        origSetAttr.call(row, "data-studio-row", spec.id);
        row.removeAttribute("data-studio-managed");
        var spans = textSpans(row);
        if (spans[0]) spans[0].textContent = spec.title;
        if (spans[1]) { spans[1].removeAttribute("data-studio-text"); spans[1].textContent = spec.desc; }
        var icon = row.querySelector(".settings-list-icon");
        if (icon) { icon.innerHTML = spec.icon; icon.classList.add("studio-row-mark"); }
        row.addEventListener("click", function (ev) { ev.preventDefault(); ev.stopPropagation(); openNative(spec.id); }, true);
      }
      placeRow(row, spec, q, document.querySelector(".settings-list-group") || rowGroupTpl());
    });
    var g0 = document.querySelector("[data-studio-group]");
    if (g0 && !g0.querySelector("[data-studio-row]")) g0.parentNode && g0.parentNode.removeChild(g0);
    else if (g0 && g0.parentNode && g0.parentNode.lastElementChild !== g0) g0.parentNode.appendChild(g0);   // the Harrbor group stays last
    umbrelTidy();
    var nr = noResultsMsg(), ours = document.querySelector("[data-studio-group] [data-studio-row]");
    if (nr) nr.style.display = ours ? "none" : "";
    if (!wallRow) return;
    var managed = !!wallpaperUrl();
    var desc = textSpans(wallRow)[1];
    var label = rotating() ? "Set in Appearance · rotating · click to change" : "Set in Appearance · click to change";
    if (managed) {
      if (!wallRow.hasAttribute("data-studio-managed")) {
        origSetAttr.call(wallRow, "data-studio-managed", "1");
        if (desc) origSetAttr.call(desc, "data-studio-text", desc.textContent);
      }
      if (desc && desc.textContent !== label) desc.textContent = label;
    } else if (!managed && wallRow.hasAttribute("data-studio-managed")) {
      wallRow.removeAttribute("data-studio-managed");
      if (desc && desc.hasAttribute("data-studio-text")) desc.textContent = desc.getAttribute("data-studio-text");
    }
  }
  // while Studio manages the wallpaper, Umbrel's own Wallpaper row opens Studio instead
  document.addEventListener("click", function (ev) {
    var row = ev.target && ev.target.closest && ev.target.closest(".settings-list-row[data-studio-managed]");
    if (row) { ev.preventDefault(); ev.stopPropagation(); openNative("appearance", "wallpapers"); }
  }, true);

  // ------------------------------------------------------------------ Studio panel
  var panel = null, activeTab = "visuals";
  var TABS = [
    ["visuals", "Visuals"], ["layout", "Layout"], ["optimize", "Optimizations"], ["ai", "Supercharge"], ["updates", "Updates"], ["backup", "Backup"], ["apps", "Apps"]
  ];
  // the parts each tab shows, one under the other; openStudio("icons") opens Customizations at the Icons part
  // kit 2.18: Visuals (wallpaper, transparency, icons, themes) and Layout replace Themes and Customizations;
  // the old names still open the right place
  var PART_TAB = { wallpapers: "visuals", appearance: "visuals", icons: "layout", themes: "visuals", opening: "apps", look: "visuals", custom: "visuals", layout: "layout", dial: "layout",
    restore: "backup", rebuild: "backup", winbg: "visuals", lite: "optimize", app: "optimize", speed: "optimize", trouble: "optimize", connection: "optimize", network: "optimize" };
  function tabOf(name) { return PART_TAB[name] || name; }
  var TAB_HAS_PARTS = { visuals: 1, optimize: 1, backup: 1, layout: 1 };
  var scrollPart = null;
  function stack(body, status, parts) {
    parts.forEach(function (p) {
      var box = el("div", { class: "studio-part", "data-part": p[0] });
      body.appendChild(box);
      p[1](box, status);
    });
  }
  // ---- Search (kit 2.18): finds a setting by name and opens it, with the setting outlined for a moment
  // [label shown, where it is (tab or part), text to find in that place, extra words people may type]
  var SEARCH = [
    ["Wallpaper", "wallpapers", "Wallpaper", "background picture image upload"],
    ["Rotate wallpapers", "wallpapers", "Rotat", "cycle change automatically slideshow"],
    ["Transparency and blur", "appearance", "Transparency and blur", "glass see-through opacity dark"],
    ["Window background", "winbg", "Window background", "blur dark tint windows settings background frosted"],
    ["Dock transparency", "appearance", "Dock", "glass blur"],
    ["App windows transparency", "appearance", "App windows", "glass blur"],
    ["Menus and pop-ups transparency", "appearance", "Menus and pop-ups", "glass blur context search dialogs"],
    ["Round icons", "icons", "Round icons", "circle shape"],
    ["Icon pack", "icons", "Icon pack", "icons style aurora floating"],
    ["Dock button icon", "icons", "Dock", "dial button"],
    ["Restore all icons", "icons", "Restore all icons", "reset default"],
    ["Themes", "themes", "Themes", "look preset"],
    ["Save current look as a theme", "themes", "Save current look", "theme save"],
    ["Day and night themes", "themes", "Day and night themes", "schedule time night mode automatic"],
    ["Layout style: Menu or Dock", "layout", "Style", "dial menu mode home screen"],
    ["Greeting", "layout", "Greeting", "welcome text good morning"],
    ["Logo", "layout", "Logo", "custom logo image umbrel png"],
    ["Home screen icon size", "layout", "Icon size", "app size"],
    ["Home screen spacing", "layout", "Spacing", "gap"],
    ["App names", "layout", "App names", "labels"],
    ["Search button", "layout", "Search button", "spotlight"],
    ["Dock size", "layout", "Dock size", "bar"],
    ["Arrange, hide or reorder apps", "layout", "Arrange", "order move hide show drag dock buttons"],
    ["Dial button size", "layout", "Button size", "dock dial"],
    ["Dial app rings", "layout", "App rings", "rows dial"],
    ["Dial apps per ring", "layout", "Apps per ring", "dial"],
    ["Dial ring spacing", "layout", "Ring spacing", "gap dial"],
    ["Dial names", "layout", "Names", "labels bubble dial"],
    ["Open apps in the dashboard", "speed", "Open apps in the dashboard", "windows tabs new tab"],
    ["Faster animations", "speed", "Faster animations", "snappier speed"],
    ["Opening animation", "opening", "Opening animation", "intro splash loading start animation style play"],
    ["Show notifications on this device", "speed", "Show notifications", "notices cards alerts"],
    ["Clear cache", "trouble", "Clear cache", "out of date old version cloudflare refresh"],
    ["Speed test (Troubleshooting)", "trouble", "Speed test", "benchmark performance slow menus laggy fps engine compare"],
    ["Network diagnostics", "network", "Network diagnostics", "slow connection test ping"],
    ["Supercharge (AI agents and Terminal)", "ai", "Supercharge", "claude assistant pin root mcp terminal ai access console"],
    ["Check for updates", "updates", "Last checked", "update"],
    ["Ubuntu updates", "updates", "Ubuntu and Docker", "packages security restart"],
    ["UmbrelOS update", "updates", "UmbrelOS", "umbrel version"],
    ["App updates", "updates", "Umbrel apps", "nextcloud immich"],
    ["Install kit file", "updates", "Umbrel Studio", "kit zip update studio"],
    ["Update history", "updates", "Update history", "log report"],
    ["Studio backups", "backup", "Studio backups", "download save backup"],
    ["Restore from a backup file", "backup", "Restore from a backup file", "json import"],
    ["Restore points", "restore", "Restore points", "saved versions go back undo rollback"],
    ["Harrbor Setup for Windows", "rebuild", "Harrbor Setup for Windows", "setup exe windows wizard new server install"],
    ["Android signing key", "apps", "Android signing key", "keystore jks download key apk"],
    ["Restore everything to Umbrel", "look", "Restore everything to Umbrel", "reset start over default"],
    ["Export or import your look", "look", "Your look", "backup file json download"],
    ["Build and push update", "apps", "Build", "harrbor build apps"],
    ["Download Harrbor for Windows", "apps", "Harrbor for Windows", "exe installer"],
    ["Download Harrbor for Android", "apps", "Harrbor for Android", "apk phone"],
    ["App appearance: name, icon, colour", "apps", "App appearance", "rename icon background color harrbor logo preset ready-made"],
    ["Storage limit per app", "apps", "Storage limit per app", "space cache"],
    ["Automatic rebuilds", "apps", "Automatic rebuilds", "firefox"],
    ["Engine", "apps", "Engine", "firefox chromium chrome gecko browser engine"],
    ["Speed test", "apps", "Speed test", "benchmark performance fast slow fps"],
    ["App notifications", "apps", "App notifications", "phones devices"],
    ["Android signing key", "apps", "Android signing key", "key"]
  ];
  var TAB_NAME = { visuals: "Visuals", layout: "Layout", optimize: "Optimizations", ai: "Supercharge", updates: "Updates", backup: "Backup", apps: "Apps" };
  function searchGo(item) {
    openStudio(item[1]);
    var tries = 0;
    (function find() {
      var body = panel && panel.querySelector(".studio-body");
      if (!body) return;
      var hit = [].slice.call(body.querySelectorAll(".studio-h, .studio-label, .studio-slider-label, .studio-group-title")).find(function (x) {
        return x.textContent.trim().indexOf(item[2]) === 0 && x.offsetParent !== null;
      });
      if (!hit) { if (++tries < 12) setTimeout(find, 150); return; }
      var row = hit.closest(".studio-row, .studio-look, .studio-slider, .studio-line, .studio-section-head, .studio-upd-tile, .studio-hb-dl") || hit;
      body.scrollTop += row.getBoundingClientRect().top - body.getBoundingClientRect().top - 40;
      row.classList.remove("is-found"); void row.offsetWidth; row.classList.add("is-found");
      setTimeout(function () { row.classList.remove("is-found"); }, 1800);
    })();
  }
  function searchBox() {
    var input = el("input", { type: "search", class: "studio-search", placeholder: "Search settings", "aria-label": "Search settings", autocomplete: "off" });
    var list = el("div", { class: "studio-search-list", role: "listbox" });
    var wrap = el("div", { class: "studio-search-wrap" }, [input, list]), hits = [], pick = 0;
    function norm(t) { return t.toLowerCase().replace(/[^a-z0-9 ]+/g, " "); }
    function paint() {
      var q = norm(input.value).trim();
      list.textContent = ""; hits = [];
      if (!q) { list.classList.remove("is-open"); return; }
      var words = q.split(/\s+/);
      SEARCH.forEach(function (it) {
        var hay = norm(it[0] + " " + it[3] + " " + (TAB_NAME[tabOf(it[1])] || ""));
        if (words.every(function (w) { return hay.indexOf(w) >= 0; })) hits.push(it);
      });
      hits.sort(function (a, b) { return (norm(a[0]).indexOf(q) === 0 ? 0 : 1) - (norm(b[0]).indexOf(q) === 0 ? 0 : 1); });
      hits = hits.slice(0, 8); pick = 0;
      if (!hits.length) list.appendChild(el("div", { class: "studio-search-none", text: "No matching settings" }));
      hits.forEach(function (it, i) {
        list.appendChild(el("button", { type: "button", class: "studio-search-hit" + (i === pick ? " is-pick" : ""), role: "option",
          onmousedown: function (e) { e.preventDefault(); go(it); } }, [el("span", { text: it[0] }), el("span", { class: "studio-search-where", text: TAB_NAME[tabOf(it[1])] || "" })]));
      });
      list.classList.add("is-open");
    }
    function go(it) { input.value = ""; paint(); input.blur(); searchGo(it); }
    input.addEventListener("input", paint);
    // on a phone the box is just the magnifier; tapping it opens it over the version tag, and it folds back
    // when you leave it empty
    function open(on) { var h = wrap.closest(".studio-head"); if (h) h.classList.toggle("is-searching", on); }
    input.addEventListener("focus", function () { open(true); paint(); });
    input.addEventListener("blur", function () { setTimeout(function () { list.classList.remove("is-open"); if (!input.value) open(false); }, 120); });
    input.addEventListener("keydown", function (e) {
      if (e.key === "Escape") { if (input.value) { e.stopPropagation(); input.value = ""; paint(); } return; }
      if (e.key === "ArrowDown" || e.key === "ArrowUp") {
        e.preventDefault(); if (!hits.length) return;
        pick = (pick + (e.key === "ArrowDown" ? 1 : hits.length - 1)) % hits.length;
        [].forEach.call(list.querySelectorAll(".studio-search-hit"), function (b, i) { b.classList.toggle("is-pick", i === pick); });
      }
      if (e.key === "Enter" && hits[pick]) { e.preventDefault(); go(hits[pick]); }
    });
    return wrap;
  }
  var helpFrom = null;

  // ---- kit 2.18.16: every slider's number can be clicked and typed in. Works for any .studio-val that sits next to
  // a range input: the typed value is kept inside the slider's range, snapped to its step, and goes through the
  // slider's own input and change events, so it saves and previews exactly like dragging.
  document.addEventListener("click", function (e) {
    var val = e.target && e.target.closest ? e.target.closest(".studio-val") : null;
    if (!val || val.querySelector("input")) return;
    var range = val.parentNode && val.parentNode.querySelector('input[type="range"]');
    if (!range) return;
    e.preventDefault(); e.stopPropagation();
    var unit = (val.textContent.match(/[^\d.\-]+$/) || [""])[0];
    var box = el("input", { type: "number", class: "studio-val-edit", value: range.value, min: range.min, max: range.max, step: range.step || "1", "aria-label": (range.getAttribute("aria-label") || "Value") + ", type a number" });
    var old = val.textContent, done = false;
    val.textContent = ""; val.appendChild(box); box.focus(); box.select();
    function finish(ok) {
      if (done) return; done = true;
      var x = parseFloat(box.value);
      val.textContent = old;
      if (!ok || isNaN(x)) return;
      var lo = parseFloat(range.min || "0"), hi = parseFloat(range.max || "100"), st = parseFloat(range.step || "1") || 1;
      x = Math.min(hi, Math.max(lo, lo + Math.round((x - lo) / st) * st));
      x = Math.round(x * 1000) / 1000;
      range.value = String(x);
      val.textContent = range.value + unit;
      range.dispatchEvent(new Event("input", { bubbles: true }));
      range.dispatchEvent(new Event("change", { bubbles: true }));
    }
    box.addEventListener("keydown", function (k) {
      if (k.key === "Enter") { k.preventDefault(); finish(true); }
      else if (k.key === "Escape") { k.preventDefault(); k.stopPropagation(); finish(false); }
    });
    box.addEventListener("blur", function () { finish(true); });
    box.addEventListener("click", function (c) { c.stopPropagation(); c.preventDefault(); });
  }, true);

  // ---- kit 2.18.12: the phone's back button. It first leaves a gold-outlined box (the Arrange preview, a list),
  // then closes Studio, then Umbrel's own pages go back as usual; on the home screen one back shows "Press back
  // again to exit" and only a second one within 2 seconds leaves. Phones and touch screens only. The Harrbor
  // Android app does the last step itself, so the page leaves that to it.
  var BACK = { stack: [], skip: 0, armed: false, toastT: null };
  function backOn() { return (window.matchMedia && matchMedia("(pointer: coarse)").matches) || /Android|iPhone|iPad/i.test(navigator.userAgent || ""); }
  function backState(extra) { var s = history.state; return Object.assign({}, s && typeof s === "object" ? s : {}, extra); }
  function backPush(name, close) {
    if (!backOn()) return;
    if (BACK.stack.some(function (b) { return b.name === name; })) return;
    try { history.pushState(backState({ studioBack: name }), ""); BACK.stack.push({ name: name, close: close }); } catch (e) {}
  }
  function backDrop(name) {       // the layer was closed on screen: take its step out of the history too
    for (var i = BACK.stack.length - 1; i >= 0; i--) {
      if (BACK.stack[i].name !== name) continue;
      var n = BACK.stack.length - i;
      BACK.stack.splice(i);
      BACK.skip++; try { history.go(-n); } catch (e) { BACK.skip--; }
      return;
    }
  }
  function backToast(text) {
    var t = document.getElementById("studio-back-toast");
    if (!t) { t = el("div", { id: "studio-back-toast", class: "studio-back-toast", role: "status" }); document.body.appendChild(t); }
    t.textContent = text; t.classList.add("is-on");
    clearTimeout(BACK.toastT); BACK.toastT = setTimeout(function () { t.classList.remove("is-on"); }, 2000);
  }
  function backArm() {
    if (BACK.armed || !backOn() || IN_HARRBOR || location.pathname !== "/" || BACK.stack.length) return;
    try { history.pushState(backState({ studioGuard: 1 }), ""); BACK.armed = true; } catch (e) {}
  }
  window.addEventListener("popstate", function (e) {
    if (BACK.skip > 0) { BACK.skip--; return; }
    if (BACK.stack.length) {
      var top = BACK.stack.pop();
      try { top.close(); } catch (er) {}
      return;
    }
    var st = e.state || {};
    if (BACK.armed && !st.studioGuard && location.pathname === "/") {
      BACK.armed = false;
      backToast("Press back again to exit");
      setTimeout(function () { if (location.pathname === "/") backArm(); }, 2000);   // not pressed again: stay
    }
  });
  document.addEventListener("pointerdown", function () { backArm(); }, true);
  function closeStudio(fromBack) {
    if (panel) { panel.remove(); panel = null; }
    if (fromBack !== true) backDrop("studio");      // closed on screen (×, Esc, outside): its back step goes too
    if (adjustName) { adjustName = null; applyWallCss(null); }  // closing mid-adjust throws the unsaved framing away
  }
  var heightTimer = null;
  // Lists and logs inside the window (saved versions, history, backups, activity, build log...) do not take the
  // mouse wheel or a finger swipe: the window itself keeps scrolling. Click or tap inside one to scroll it alone;
  // it gets a gold outline. Clicking or tapping anywhere else, or Esc, gives scrolling back to the window.
  var SCROLLBOX = ".studio-log:not(.studio-log-short), .studio-ai-log, .studio-upd-log, .studio-hb-log, .studio-dial-list";
  function scrollBoxes(box) {
    var queued = false;
    function mark() {
      queued = false;
      [].forEach.call(box.querySelectorAll(SCROLLBOX), function (b) {
        b.classList.add("studio-scrollbox");
        b.classList.toggle("has-more", b.scrollHeight > b.clientHeight + 4);
      });
    }
    function later() { if (!queued) { queued = true; requestAnimationFrame(mark); } }
    function activate(target) {
      var hit = target && target.closest ? target.closest(".studio-scrollbox") : null;
      [].forEach.call(box.querySelectorAll(".studio-scrollbox.is-active"), function (b) { if (b !== hit) b.classList.remove("is-active"); });
      if (hit && hit.classList.contains("has-more")) {
        if (!hit.classList.contains("is-active")) backPush("box", function () { [].forEach.call(document.querySelectorAll(".studio-scrollbox.is-active, .studio-arrange.is-active"), function (b) { b.classList.remove("is-active"); }); });
        hit.classList.add("is-active");
      } else if (!document.querySelector(".studio-scrollbox.is-active, .studio-arrange.is-active")) backDrop("box");
    }
    try { new MutationObserver(later).observe(box, { childList: true, subtree: true }); } catch (e) {}
    window.addEventListener("resize", later);
    // a click (or a tap: a touch that did not move) chooses; a swipe that starts on a list still scrolls the window
    document.addEventListener("click", function (e) { if (box.isConnected) activate(box.contains(e.target) ? e.target : null); }, true);
    box.addEventListener("focusin", function (e) { activate(e.target); });
    document.addEventListener("keydown", function (e) { if (e.key === "Escape" && box.querySelector(".studio-scrollbox.is-active")) { activate(null); e.stopPropagation(); } }, true);
    later();
  }

  var panelMode = null;   // null = the full Studio window (safe mode); else {title, tabs, row} for one Settings row
  // kit 2.21: full server access (the AI console) lives inside Umbrel's own "AI agents (MCP)" window as one more
  // section, drawn in that window's style; its redraws (openStudio() with nothing) go there while it is shown
  var aiEmbed = null;
  function mcpDialog() {
    var ds = document.querySelectorAll('[role="dialog"]');
    for (var i = ds.length - 1; i >= 0; i--) { var h = ds[i].querySelector("h2"); if (h && firstText(h).indexOf("AI agents") === 0) return ds[i]; }
    return null;
  }
  function embedAI() {
    var d = mcpDialog();
    if (!d) { aiEmbed = null; return; }
    var sec = d.querySelector("[data-studio-mcp]");
    if (!sec) {
      var body = el("div", { class: "studio-body" }), status = el("div", { class: "studio-status", "aria-live": "polite" });
      sec = el("div", { "data-studio-mcp": "1" }, [el("section", { class: "flex flex-col gap-2" }, [
        el("div", { class: "text-12 font-semibold tracking-wide text-white/40 uppercase", text: "Supercharge" }),
        el("div", { class: "studio-panel is-native is-embedded" }, [body, status])
      ])]);
      aiEmbed = { body: body, status: status };
      placeAI(d, sec);
      scrollBoxes(sec);   // kit 2.22.2: the activity list gets "Click to scroll" here too
      renderAI(body, status);
    } else placeAI(d, sec);
  }
  // kit 2.22.2: our section sits inside Umbrel's own section column, right before the "Authorized tokens" section,
  // so it shares Umbrel's side margins. Umbrel redraws that column when MCP state changes and can push our block out
  // of it; this runs again every 1.5 s and on clicks and only moves the block back (no redraw, nothing lost).
  function placeAI(d, sec) {
    var tok = [].filter.call(d.querySelectorAll("div,span,h2,h3,p"), function (x) { return !x.children.length && /^authorized tokens$/i.test(x.textContent.trim()); })[0];
    var section = tok && (tok.closest("section") || tok.parentElement);
    if (section && section.parentElement) {
      if (sec.parentElement !== section.parentElement || sec.nextElementSibling !== section) section.parentElement.insertBefore(sec, section);
      sec.classList.remove("px-5");
      return;
    }
    var scroller = d.querySelector(".umbrel-fade-scroller-y") || d;   // MCP off: no tokens section, so at the end with Umbrel's margin
    if (sec.parentElement !== scroller) scroller.appendChild(sec);
    sec.classList.add("px-5");
  }
  function openStudio(tab, opts) {
    if (tab === undefined && opts === undefined && !(panel && panel.isConnected) && aiEmbed && aiEmbed.body.isConnected) {
      aiEmbed.body.innerHTML = ""; renderAI(aiEmbed.body, aiEmbed.status); return;
    }
    if (opts !== undefined) panelMode = opts && opts.tabs ? opts : null;
    else if (!panel || !panel.isConnected) panelMode = null;    // a plain open (safe mode, older callers): the full window
    if (tab && panelMode && panelMode.tabs.indexOf(tabOf(tab)) < 0) panelMode = null;   // a part outside the row: full window
    if (panel && panel.isConnected && panel.getAttribute("data-mode") !== (panelMode ? panelMode.row : "full")) { panel.remove(); panel = null; }
    if (tab) { activeTab = tabOf(tab); scrollPart = PART_TAB[tab] && TAB_HAS_PARTS[activeTab] && tab !== activeTab && tab !== "custom" ? tab : null; }
    var box, tabs, body, status, oldH = 0;
    var reuse = !!(panel && panel.isConnected);
    if (!reuse) {
      // first open: build the window once; later tab changes only swap what is inside it
      panel = el("div", { class: "studio-overlay", onclick: function (e) { if (e.target === panel) closeStudio(); } });
      backPush("studio", function () { closeStudio(true); });
      box = el("div", { class: "studio-panel" + (panelMode ? " is-native is-" + panelMode.style : ""), role: "dialog", "aria-label": panelMode ? panelMode.title : "Umbrel Studio" });
      if (panelMode) panel.className += " is-native is-" + panelMode.style;
      origSetAttr.call(panel, "data-mode", panelMode ? panelMode.row : "full");
      tabs = el("div", { class: "studio-tabs" + (panelMode && panelMode.tabs.length < 2 ? " is-hidden" : ""), role: "tablist" });
      TABS.filter(function (t) { return !panelMode || panelMode.tabs.indexOf(t[0]) >= 0; }).forEach(function (t) {
        tabs.appendChild(el("button", { class: "studio-tab", type: "button", role: "tab", "data-tab": t[0],
          onclick: function () { if (activeTab !== t[0]) { activeTab = t[0]; openStudio(); } }, text: t[1] }));
      });
      var head = panelMode ? el("div", { class: "studio-head" }, [
        el("div", { class: "studio-title" }, [el("span", { class: "studio-title-text" }, [el("span", { text: panelMode.title })])]),
        el("button", { class: "studio-nx", type: "button", "aria-label": "Close", onclick: closeStudio,
          html: '<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round"><path d="M6 6l12 12M18 6 6 18"/></svg>' })
      ]) : null;
      if (!head) head = el("div", { class: "studio-head" }, [
        el("div", { class: "studio-title" }, panelMode ? [el("span", { class: "studio-title-text" }, [el("span", { text: panelMode.title })])] :
          [el("span", { class: "studio-logo", text: "\u2726" }),
          el("span", { class: "studio-title-text" }, [el("span", { text: "Umbrel Studio" }), el("span", { class: "studio-title-ver", text: "v" + VERSION })])]),
        el("div", { class: "studio-head-btns" }, [
          el("span", { class: "studio-ver", title: "Studio, the server, the app router, the AI console and the kit all carry this version", text: "v" + VERSION }),
          el("button", { class: "studio-x studio-help-btn", type: "button", "aria-label": "Help: what each file is", title: "Help: what each file is",
            text: "?", onclick: function () { activeTab = activeTab === "help" ? (helpFrom || "visuals") : (helpFrom = activeTab, "help"); openStudio(); } }),
          el("button", { class: "studio-x", type: "button", "aria-label": "Close", text: "\u00d7", onclick: closeStudio })
        ])
      ]);
      body = el("div", { class: "studio-body" });
      status = el("div", { class: "studio-status", "aria-live": "polite" });
      if (panelMode && panelMode.side) {
        // big sheets with a side column, like Umbrel's App settings: the icon and name on the left, the content right
        var main = el("div", { class: "studio-main" });
        main.appendChild(head); main.appendChild(tabs); main.appendChild(body); main.appendChild(status);
        box.appendChild(el("div", { class: "studio-side" }, [el("div", { class: "studio-side-icon", html: panelMode.icon || "" }), el("div", { class: "studio-side-name", text: panelMode.title })]));
        box.appendChild(main);
      } else { box.appendChild(head); box.appendChild(tabs); box.appendChild(body); box.appendChild(status); }

      panel.appendChild(box);
      if (panelMode && panelMode.style === "sheet") panel.appendChild(el("button", { class: "studio-sheet-x", type: "button", "aria-label": "Close", onclick: closeStudio,
        html: '<svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round"><path d="M6 6l12 12M18 6 6 18"/></svg>' }));
      document.body.appendChild(panel);
      scrollBoxes(box);
    } else {
      box = panel.querySelector(".studio-panel"); tabs = box.querySelector(".studio-tabs");
      body = box.querySelector(".studio-body"); status = box.querySelector(".studio-status");
      oldH = box.getBoundingClientRect().height;
    }
    var sameTab = box.getAttribute("data-tab") === activeTab, keepScroll = body.scrollTop;
    var helpBtn = box.querySelector(".studio-help-btn");
    if (helpBtn) helpBtn.classList.toggle("is-active", activeTab === "help");
    origSetAttr.call(box, "data-tab", activeTab);
    [].forEach.call(tabs.children, function (b) {
      var on = b.getAttribute("data-tab") === activeTab;
      b.className = "studio-tab" + (on ? " is-active" : ""); b.setAttribute("aria-selected", on ? "true" : "false");
      if (on) { showTab(tabs, b); setTimeout(function () { showTab(tabs, b); }, 150); }
    });
    body.innerHTML = "";
    if (reuse && !sameTab) { say(status, ""); body.classList.remove("is-swapping"); void body.offsetWidth; body.classList.add("is-swapping"); }
    var st = scheduledTheme();
    if (st && activeTab === "visuals") body.appendChild(el("div", { class: "studio-note" }, [
      "The theme schedule is showing \u201c" + st.name + "\u201d right now. Changes here are saved, and show when the schedule is off or switches to your own settings. ",
      el("button", { type: "button", class: "studio-link", text: "Go to Themes", onclick: function () { openStudio("themes"); } })
    ]));
    (RENDER[activeTab] || renderSoon)(body, status);
    body.scrollTop = sameTab ? keepScroll : 0;
    if (scrollPart) {
      var part = body.querySelector('[data-part="' + scrollPart + '"]'), set = -1;
      var goPart = function () {   // again once pictures above it have loaded, unless the user scrolled meanwhile
        if (!part || !part.isConnected || (set >= 0 && body.scrollTop !== set)) return;
        body.scrollTop += part.getBoundingClientRect().top - body.getBoundingClientRect().top - 8;
        set = body.scrollTop;
      };
      goPart(); setTimeout(goPart, 400); setTimeout(goPart, 1200);
    }
    scrollPart = null;
    if (reuse) {
      // the window stays put: its top edge is fixed and only the bottom edge slides to fit the new content
      clearTimeout(heightTimer);
      box.style.height = "";
      var newH = box.getBoundingClientRect().height;
      if (Math.abs(newH - oldH) > 1) {
        box.style.height = oldH + "px";
        void box.offsetHeight;
        box.classList.add("is-resizing");
        box.style.height = newH + "px";
        heightTimer = setTimeout(function () { box.classList.remove("is-resizing"); box.style.height = ""; }, 260);
      }
    }
  }
  function showTab(tabs, b) {   // on narrow screens the tab bar scrolls: keep the open tab in view
    if (!tabs.clientWidth || !b.isConnected) return;
    var tr = tabs.getBoundingClientRect(), br = b.getBoundingClientRect();
    if (br.left < tr.left) tabs.scrollLeft -= tr.left - br.left + 16;
    else if (br.right > tr.right) tabs.scrollLeft += br.right - tr.right + 16;
  }
  function say(status, text, bad) { status.textContent = text || ""; status.className = "studio-status" + (bad ? " is-bad" : ""); }
  document.addEventListener("keydown", function (e) { if (e.key === "Escape" && panel) closeStudio(); });

  function renderSoon(body) {
    body.appendChild(el("div", { class: "studio-empty" }, [
      el("div", { class: "studio-empty-title", text: "Coming in the next update" }),
      el("div", { text: "This part of Studio is still being built. Everything else in Studio works already." })
    ]));
  }

  // ---- Wallpaper (Customizations tab)
  function prepareIcon(file) {
    // icons are shrunk to at most 512 px and kept see-through (WebP), SVG files are kept as they are
    return new Promise(function (resolve) {
      if (file.type === "image/svg+xml" || (file.size <= 300 * 1024 && /^image\/(png|webp)$/.test(file.type))) return resolve({ blob: file, type: file.type });
      var url = URL.createObjectURL(file), im = new Image();
      im.onload = function () {
        var s = Math.min(1, 512 / Math.max(im.naturalWidth, im.naturalHeight));
        var c = document.createElement("canvas");
        c.width = Math.max(1, Math.round(im.naturalWidth * s)); c.height = Math.max(1, Math.round(im.naturalHeight * s));
        c.getContext("2d").drawImage(im, 0, 0, c.width, c.height);
        URL.revokeObjectURL(url);
        c.toBlob(function (b) {
          if (b && b.type === "image/webp") return resolve({ blob: b, type: "image/webp" });
          c.toBlob(function (b2) { resolve(b2 ? { blob: b2, type: "image/png" } : { blob: file, type: file.type }); }, "image/png");
        }, "image/webp", 0.92);
      };
      im.onerror = function () { URL.revokeObjectURL(url); resolve({ blob: file, type: file.type }); };
      srcDesc.set.call(im, url);
    });
  }

  function prepareImage(file) {
    // big photos are shrunk to at most 3840 px on the long side and saved as JPEG, so they load quickly
    return new Promise(function (resolve) {
      var small = file.size <= 6 * 1024 * 1024 && /^image\/(jpeg|webp|png)$/.test(file.type);
      if (small) return resolve({ blob: file, type: file.type });
      var url = URL.createObjectURL(file), im = new Image();
      im.onload = function () {
        var max = 3840, s = Math.min(1, max / Math.max(im.naturalWidth, im.naturalHeight));
        var c = document.createElement("canvas");
        c.width = Math.round(im.naturalWidth * s); c.height = Math.round(im.naturalHeight * s);
        c.getContext("2d").drawImage(im, 0, 0, c.width, c.height);
        URL.revokeObjectURL(url);
        c.toBlob(function (b) { resolve(b ? { blob: b, type: "image/jpeg" } : { blob: file, type: file.type }); }, "image/jpeg", 0.9);
      };
      im.onerror = function () { URL.revokeObjectURL(url); resolve({ blob: file, type: file.type }); };
      srcDesc.set.call(im, url);
    });
  }

  // a small copy (480 px) of a wallpaper, for the spots where Umbrel blurs it anyway
  function makeSmall(url) {
    return new Promise(function (resolve, reject) {
      var im = new Image();
      im.onload = function () {
        var s = Math.min(1, 480 / Math.max(im.naturalWidth, im.naturalHeight));
        var c = document.createElement("canvas");
        c.width = Math.max(1, Math.round(im.naturalWidth * s)); c.height = Math.max(1, Math.round(im.naturalHeight * s));
        c.getContext("2d").drawImage(im, 0, 0, c.width, c.height);
        c.toBlob(function (b) {
          if (!b) return reject(new Error("could not shrink the picture"));
          api("POST", "/images?kind=wallpaper", b, "image/jpeg").then(function (r) { resolve(r.url); }, reject);
        }, "image/jpeg", 0.82);
      };
      im.onerror = function () { reject(new Error("could not load the picture")); };
      srcDesc.set.call(im, url);
    });
  }
  // kit 2.22.2: the pre-blurred copies of 2.22/2.22.1 are gone (windows now sit on a plain dark tint); copies left
  // from those versions are deleted by backfillSmall below.
  // screen-sized copies of a wallpaper (kit 2.15), as WebP where this browser can make it: phones and ordinary
  // screens download a fraction of the original (fitOf picks one); the original stays for 4K screens and editing
  var FIT_SIDES = [1600, 2560];
  function makeFit(url) {
    return new Promise(function (resolve, reject) {
      var im = new Image();
      im.onload = function () {
        var w = im.naturalWidth, h = im.naturalHeight, long = Math.max(w, h), out = { w: w, h: h, v: [] };
        var chain = Promise.resolve();
        FIT_SIDES.filter(function (L) { return L < long * 0.85; }).forEach(function (L) {
          chain = chain.then(function () {
            var s = L / long, c = document.createElement("canvas");
            c.width = Math.max(1, Math.round(w * s)); c.height = Math.max(1, Math.round(h * s));
            var g = c.getContext("2d"); g.imageSmoothingQuality = "high"; g.drawImage(im, 0, 0, c.width, c.height);
            return new Promise(function (ok) { c.toBlob(function (b) { ok(b); }, "image/webp", 0.84); }).then(function (b) {
              if (b && b.type === "image/webp") return b;
              return new Promise(function (ok) { c.toBlob(function (j) { ok(j); }, "image/jpeg", 0.86); });
            }).then(function (b) {
              if (!b) return;
              return api("POST", "/images?kind=wallpaper", b, b.type).then(function (r) { out.v.push([r.url, L]); });
            });
          });
        });
        chain.then(function () { resolve(out); }, reject);
      };
      im.onerror = function () { reject(new Error("could not load the picture")); };
      srcDesc.set.call(im, url);
    });
  }
  // wallpapers uploaded before v1.8.0 get their small copy (and before kit 2.15 their screen-sized copies) once,
  // quietly, in the background
  var backfilling = false;
  function backfillSmall() {
    if (backfilling || !token() || document.visibilityState === "hidden") return;
    var todo = config.wallpaper.images.filter(function (i) { return !i.small || !i.fit || i.blur; });
    if (!todo.length) return;
    backfilling = true;
    var chain = Promise.resolve(), changed = false;
    todo.forEach(function (im) {
      if (!im.small) chain = chain.then(function () { return makeSmall(im.url).then(function (u) { im.small = u; changed = true; }, function () {}); });
      if (!im.fit) chain = chain.then(function () { return makeFit(im.url).then(function (f) { im.fit = f; changed = true; }, function () {}); });
      // kit 2.22.2: no blurred copies any more. The file goes first and the entry after it, so a page closed halfway
      // simply does it again next time (a file already gone is fine).
      if (im.blur) chain = chain.then(function () { return api("DELETE", "/images/" + nameOf(im.blur)).catch(function () {}); })
        .then(function () { delete im.blur; delete im.blurV; changed = true; });
    });
    chain.then(function () { backfilling = false; if (changed) return save(); }).catch(function () { backfilling = false; });
  }
  function nameOf(url) { return String(url || "").split("/").pop(); }

  var adjustName = null;
  function renderAdjust(body, status, im) {
    var DEF = { x: 50, y: 50, z: 1, fit: false };
    var draft = { name: im.name, adjust: { desktop: normAdj(im.adjust && im.adjust.desktop), phone: normAdj(im.adjust && im.adjust.phone) } };
    function leave() { adjustName = null; applyWallCss(null); openStudio("wallpapers"); }
    var live = shownWall === im.url;
    body.appendChild(el("div", { class: "studio-section-head" }, [
      el("div", {}, [
        el("button", { type: "button", class: "studio-link studio-back", text: "\u2190 All wallpapers", onclick: leave }),
        el("div", { class: "studio-h", text: "Adjust " + (im.label || "wallpaper") }),
        el("div", { class: "studio-sub", text: "Drag the picture to choose the visible area. Desktop: landscape screens. Phone: portrait screens." + (live ? " This wallpaper is in use, so the dashboard updates as you drag." : "") })
      ])
    ]));
    var row = el("div", { class: "studio-adjust-row" });
    [["desktop", "Computer", 16 / 10], ["phone", "Phone", 9 / 19.5]].forEach(function (spec) {
      var dev = spec[0], a = draft.adjust[dev];
      var H = 230, W = Math.round(H * spec[2]);
      var bodyEl = document.querySelector(".studio-body");
      var avail = Math.max(200, Math.min(((bodyEl && bodyEl.clientWidth) || 9999) - 48, window.innerWidth - 72));   // phones: the computer frame shrinks to fit
      if (W > avail) { W = avail; H = Math.round(W / spec[2]); }
      var pic = el("img", { alt: "", draggable: "false", class: "studio-adjust-img" });
      srcDesc.set.call(pic, im.url);
      var frame = el("div", { class: "studio-adjust-frame", title: "Drag to move the picture" }, [
        el("div", { class: "studio-adjust-fill" }), pic,
        el("div", { class: "studio-adjust-mock" }, [el("span", { class: "studio-adjust-greet" }), el("span", { class: "studio-adjust-dock" })])
      ]);
      frame.style.width = W + "px"; frame.style.height = H + "px";
      var fillBg = frame.firstChild;
      srcDesc.set.call(pic, im.url);
      fillBg.style.backgroundImage = 'url("' + im.url + '")';
      var zoomVal = el("span", { class: "studio-val", text: Math.round(a.z * 100) + "%" });
      var zoom = el("input", { type: "range", min: "100", max: "300", step: "5", value: String(Math.round(a.z * 100)), class: "studio-range", "aria-label": spec[1] + " zoom" });
      var segFill = el("button", { type: "button", class: "studio-seg-btn", text: "Fill screen" });
      var segFit = el("button", { type: "button", class: "studio-seg-btn", text: "Show whole picture" });
      function paint() {
        pic.style.objectFit = a.fit ? "contain" : "cover";
        pic.style.objectPosition = a.fit ? "50% 50%" : a.x + "% " + a.y + "%";
        pic.style.transform = a.fit ? "none" : "scale(" + a.z + ")";
        pic.style.transformOrigin = a.x + "% " + a.y + "%";
        fillBg.style.display = a.fit ? "block" : "none";
        segFill.className = "studio-seg-btn" + (a.fit ? "" : " is-on");
        segFit.className = "studio-seg-btn" + (a.fit ? " is-on" : "");
        zoom.disabled = a.fit; zoomVal.textContent = Math.round(a.z * 100) + "%";
        zoom.style.setProperty("--fill", ((a.z * 100 - 100) / 200 * 100) + "%");
        frame.classList.toggle("is-fit", a.fit);
        applyWallCss(draft);
      }
      // dragging: work out how far the picture can travel inside the frame, and move in proportion
      var drag = null;
      frame.addEventListener("pointerdown", function (e) {
        if (a.fit) return;
        e.preventDefault();
        frame.setPointerCapture(e.pointerId);
        var nw = pic.naturalWidth || 1600, nh = pic.naturalHeight || 900, cover = Math.max(W / nw, H / nh);
        drag = { x: e.clientX, y: e.clientY, ax: a.x, ay: a.y, ox: Math.max(1, nw * cover * a.z - W), oy: Math.max(1, nh * cover * a.z - H), canX: nw * cover * a.z - W > 1, canY: nh * cover * a.z - H > 1 };
        frame.classList.add("is-dragging");
        if (live && panel) panel.classList.add("is-peeking");
      });
      frame.addEventListener("pointermove", function (e) {
        if (!drag) return;
        if (drag.canX) a.x = Math.round(Math.min(100, Math.max(0, drag.ax - (e.clientX - drag.x) / drag.ox * 100)) * 2) / 2;
        if (drag.canY) a.y = Math.round(Math.min(100, Math.max(0, drag.ay - (e.clientY - drag.y) / drag.oy * 100)) * 2) / 2;
        paint();
      });
      function endDrag() { drag = null; frame.classList.remove("is-dragging"); if (panel) panel.classList.remove("is-peeking"); }
      frame.addEventListener("pointerup", endDrag); frame.addEventListener("pointercancel", endDrag);
      zoom.addEventListener("input", function () { a.z = +zoom.value / 100; paint(); });
      segFill.addEventListener("click", function () { a.fit = false; paint(); });
      segFit.addEventListener("click", function () { a.fit = true; paint(); });
      var reset = el("button", { type: "button", class: "studio-link", text: "Reset", onclick: function () { Object.assign(a, DEF); paint(); } });
      pic.addEventListener("load", paint);
      row.appendChild(el("div", { class: "studio-adjust-col" }, [
        el("div", { class: "studio-adjust-title" }, [el("span", { class: "studio-label", text: spec[1] }), reset]),
        frame,
        el("div", { class: "studio-seg studio-adjust-seg" }, [segFill, segFit]),
        el("label", { class: "studio-slider studio-adjust-zoom" }, [el("span", { class: "studio-slider-label", text: "Zoom" }), zoom, zoomVal])
      ]));
      paint();
    });
    body.appendChild(row);
    body.appendChild(el("div", { class: "studio-sub studio-tip", text: "\u201cShow whole picture\u201d fits a wide wallpaper on a phone (or a tall one on a desktop) without cropping. The empty edges are filled with a blurred copy." }));
    body.appendChild(el("div", { class: "studio-actions" }, [
      el("button", { type: "button", class: "studio-btn studio-btn-gold", text: "Save", onclick: function () {
        var both = draft.adjust;
        if (adjIsDefault(both.desktop) && adjIsDefault(both.phone)) delete im.adjust; else im.adjust = clone(both);
        adjustName = null; applyWallCss(null);
        save().then(function () { openStudio("wallpapers"); say(document.querySelector(".studio-status"), "Framing saved for " + (im.label || "this wallpaper") + "."); })
          .catch(function (err) { say(status, "Could not save: " + err.message, true); });
      } }),
      el("button", { type: "button", class: "studio-btn", text: "Cancel", onclick: leave })
    ]));
  }
  function renderWallpapers(body, status) {
    var w = config.wallpaper;
    if (adjustName) {
      var target = null;
      w.images.forEach(function (i) { if (i.name === adjustName) target = i; });
      if (target) return renderAdjust(body, status, target);
      adjustName = null;
    }
    var managed = !!wallpaperUrl();
    body.appendChild(el("div", { class: "studio-section-head" }, [
      el("div", {}, [
        el("div", { class: "studio-h", text: "Wallpaper" }),
        el("div", { class: "studio-sub", text: managed ? (rotating() ? "Wallpapers rotate automatically. Select one to stop rotating." : "Select a wallpaper to apply it, or upload a new one.") : "Umbrel's wallpaper is in use. Select or upload a wallpaper to replace it." })
      ]),
      el("span", { class: "studio-badge" + (managed ? " is-on" : ""), text: managed ? (rotating() ? "Rotating" : "Managed by Studio") : "Umbrel default" })
    ]));

    var showing = shownImage();
    var rot = el("div", { class: "studio-row" }, [
      el("div", {}, [el("div", { class: "studio-label", text: "Rotate wallpapers" }),
        el("div", { class: "studio-sub", text: w.images.length >= 2 ? "Cycles through uploaded wallpapers. All devices show the same wallpaper." : "Upload at least 2 wallpapers to use rotation." })])
    ]);
    var can = w.images.length >= 2, isOn = rotating();
    function minutesText(m) { return m === 1 ? "1 minute" : m + " minutes"; }
    function applyRotation(on, minutes) {
      if (!on && showing) w.current = showing.name;  // turning off keeps whatever is on screen now
      w.rotateEvery = minutes;
      w.rotate = on ? minutes : 0;
      if (on) w.managed = true;
      say(status, "Saving...");
      save().then(function () { openStudio(); say(document.querySelector(".studio-status"), on ? "Rotating every " + minutesText(minutes) + "." : "Rotation off."); })
        .catch(function (err) { say(status, "Could not save: " + err.message, true); });
    }
    var mins = el("input", { type: "number", min: "1", max: "10080", step: "1", inputmode: "numeric", class: "studio-num",
      value: String(w.rotateEvery), disabled: can ? null : "disabled", "aria-label": "Minutes between wallpapers" });
    function commitMinutes() {
      var m = cleanMinutes(mins.value, 0);
      if (m < 1) { mins.value = String(w.rotateEvery); say(status, "Enter a number of minutes, 1 or more.", true); return; }
      mins.value = String(m);
      if (m !== w.rotateEvery || (isOn && w.rotate !== m)) applyRotation(isOn, m);
    }
    mins.addEventListener("change", commitMinutes);
    mins.addEventListener("keydown", function (e) { if (e.key === "Enter") { e.preventDefault(); mins.blur(); } });
    var sw = el("button", { type: "button", role: "switch", "aria-checked": isOn ? "true" : "false", "aria-label": "Rotate wallpapers",
      class: "studio-switch" + (isOn ? " is-on" : ""), disabled: can ? null : "disabled",
      onclick: function () {
        var m = cleanMinutes(mins.value, 0) || w.rotateEvery;
        applyRotation(!isOn, m);
      } }, [el("span", { class: "studio-switch-knob" })]);
    rot.appendChild(el("div", { class: "studio-rot-ctrl" }, [
      el("span", { class: "studio-sub studio-inline", text: "Every" }), mins,
      el("span", { class: "studio-sub studio-inline", text: "min" }), sw
    ]));
    body.appendChild(rot);

    var grid = el("div", { class: "studio-grid" });
    w.images.forEach(function (img) {
      var isCur = !!showing && showing.name === img.name;
      var thumb = el("img", { alt: img.label || "Wallpaper", loading: "lazy" });
      srcDesc.set.call(thumb, img.url);
      var card = el("div", { class: "studio-card" + (isCur ? " is-current" : ""), title: isCur ? "In use" : "Use this wallpaper" }, [
        thumb,
        isCur ? el("span", { class: "studio-card-tag", text: rotating() ? "Showing now" : "In use" }) : null,
        el("button", { class: "studio-card-del", type: "button", "aria-label": "Delete", text: "×",
          onclick: function (e) {
            e.stopPropagation();
            ask("Delete this wallpaper from Studio?").then(function (ok) { if (!ok) return;
            w.images = w.images.filter(function (i) { return i.name !== img.name; });
            if (w.current === img.name) w.current = null;
            if (!w.images.length || (!w.current && !rotating())) w.managed = false;
            say(status, "Deleting...");
            if (img.small && !mediaInUse(nameOf(img.small))) api("DELETE", "/images/" + nameOf(img.small)).catch(function () {});
            if (img.blur && !mediaInUse(nameOf(img.blur))) api("DELETE", "/images/" + nameOf(img.blur)).catch(function () {});
            (img.fit ? img.fit.v : []).forEach(function (v) { if (!mediaInUse(nameOf(v[0]))) api("DELETE", "/images/" + nameOf(v[0])).catch(function () {}); });
            api("DELETE", "/images/" + img.name).catch(function () {}).then(function () { return save(); })
              .then(function () { openStudio(); }).catch(function (err) { say(status, "Could not save: " + err.message, true); });
    });
  } })
      ]);
      card.addEventListener("click", function () {
        w.current = img.name; w.managed = true; w.rotate = 0;
        say(status, "Saving...");
        save().then(function () { openStudio(); say(document.querySelector(".studio-status"), "Wallpaper changed."); })
          .catch(function (err) { say(status, "Could not save: " + err.message, true); });
      });
      var adjusted = img.adjust && (!adjIsDefault(img.adjust.desktop) || !adjIsDefault(img.adjust.phone));
      grid.appendChild(el("div", { class: "studio-wall-item" }, [card,
        el("button", { type: "button", class: "studio-btn studio-btn-sm studio-adjust-btn" + (adjusted ? " is-on" : ""), text: adjusted ? "Adjust \u2022 framed" : "Adjust",
          onclick: function () { adjustName = img.name; openStudio("wallpapers"); } })
      ]));
    });

    var input = el("input", { type: "file", accept: "image/*", multiple: "multiple", class: "studio-file" });
    var add = el("label", { class: "studio-card studio-add" }, [el("span", { class: "studio-plus", text: "+" }), el("span", { text: "Upload" }), input]);
    input.addEventListener("change", function () {
      var files = [].slice.call(input.files || []);
      if (!files.length) return;
      var n = 0;
      (function next() {
        if (!files.length) {
          save().then(function () { openStudio(); say(document.querySelector(".studio-status"), n + " wallpaper(s) added. Click one to use it."); })
            .catch(function (err) { say(status, "Could not save: " + err.message, true); });
          return;
        }
        var f = files.shift();
        say(status, "Uploading " + f.name + "...");
        prepareImage(f).then(function (p) { return api("POST", "/images?kind=wallpaper", p.blob, p.type); })
          .then(function (res) {
            if (w.images.some(function (i) { return i.name === res.name; })) return;
            var entry = { name: res.name, url: res.url, label: f.name };
            w.images.push(entry);
            return makeSmall(res.url).then(function (u) { entry.small = u; }, function () {})
              .then(function () { return makeFit(res.url).then(function (f) { entry.fit = f; }, function () {}); });
          })
          .then(function () { n++; next(); })
          .catch(function (err) { say(status, f.name + ": " + err.message, true); next(); });
      })();
    });
    grid.appendChild(el("div", { class: "studio-wall-item" }, [add]));
    body.appendChild(grid);

    body.appendChild(el("div", { class: "studio-actions" }, [
      el("button", { class: "studio-btn", type: "button", disabled: managed ? null : "disabled",
        onclick: function () {
          w.managed = false;
          say(status, "Restoring...");
          save().then(function () { openStudio(); say(document.querySelector(".studio-status"), "Umbrel's own wallpaper is back. Your uploads are kept."); })
            .catch(function (err) { say(status, "Could not save: " + err.message, true); });
        }, text: "Restore Umbrel wallpaper" })
    ]));
  }

  // ---- Transparency and blur (Customizations tab)
  function renderAppearance(body, status) {
    var look = config.appearance;
    var anyOn = Object.keys(look).some(function (k) { return look[k].on; });
    var topBadge = el("span", { class: "studio-badge" + (anyOn ? " is-on" : ""), text: anyOn ? "Managed by Studio" : "Umbrel default" });
    var restoreAll = el("button", { class: "studio-btn", type: "button", disabled: anyOn ? null : "disabled", text: "Restore all to Umbrel's look",
      onclick: function () {
        Object.keys(LOOKS).forEach(function (k) { look[k] = { on: false, tint: LOOKS[k].tint, blur: LOOKS[k].blur }; });
        applyLook(); say(status, "Saving...");
        save().then(function () { openStudio(); say(document.querySelector(".studio-status"), "Umbrel's own look is back everywhere."); })
          .catch(function (err) { say(status, "Could not save: " + err.message, true); });
      } });
    body.appendChild(el("div", { class: "studio-section-head" }, [
      el("div", {}, [
        el("div", { class: "studio-h", text: "Transparency and blur" }),
        el("div", { class: "studio-sub", text: "Changes are shown live. At 100% transparency the background is hidden completely." })
      ]),
      topBadge
    ]));
    var timer = null;
    function persist(msg) {
      clearTimeout(timer);
      timer = setTimeout(function () {
        save().then(function () { say(status, msg || "Saved."); })
          .catch(function (err) { say(status, "Could not save: " + err.message, true); });
      }, 250);
    }
    Object.keys(LOOKS).forEach(function (k) {
      if (k === "windows" && config.layout.winbg !== "umbrel") return;   // kit 2.25: Window background decides the windows
      var def = LOOKS[k], g = look[k];
      var badge = el("span", { class: "studio-mini" + (g.on ? " is-on" : ""), text: g.on ? "Changed" : "Umbrel default" });
      var restore = el("button", { type: "button", class: "studio-link", disabled: g.on ? null : "disabled", text: "Restore",
        onclick: function () {
          look[k] = { on: false, tint: def.tint, blur: def.blur };
          applyLook(); say(status, "Saving...");
          save().then(function () { openStudio(); say(document.querySelector(".studio-status"), def.title + ": Umbrel's own look is back."); })
            .catch(function (err) { say(status, "Could not save: " + err.message, true); });
        } });
      function slider(label, key, max, step, unit, inv) {       // inv: shows 100 - value (Transparency over tint)
        var shown = function () { return inv ? max - g[key] : g[key]; };
        var val = el("span", { class: "studio-val", text: shown() + unit });
        var input = el("input", { type: "range", min: "0", max: String(max), step: String(step), value: String(shown()), class: "studio-range", "aria-label": def.title + " " + label });
        function paint() { input.style.setProperty("--fill", (input.value / max * 100) + "%"); }
        paint();
        input.addEventListener("input", function () {
          g[key] = inv ? max - +input.value : +input.value; g.on = true; val.textContent = input.value + unit; paint();
          badge.textContent = "Changed"; badge.className = "studio-mini is-on"; restore.removeAttribute("disabled");
          topBadge.textContent = "Managed by Studio"; topBadge.className = "studio-badge is-on"; restoreAll.removeAttribute("disabled");
          applyLook();
        });
        input.addEventListener("change", function () { persist(def.title + " saved."); });
        // while dragging, clear the dimmed backdrop so the real dashboard shows through
        var peekOn = function () { if (panel) panel.classList.add("is-peeking"); };
        var peekOff = function () { if (panel) panel.classList.remove("is-peeking"); };
        input.addEventListener("pointerdown", peekOn);
        input.addEventListener("pointerup", peekOff); input.addEventListener("pointercancel", peekOff); input.addEventListener("blur", peekOff);
        return el("label", { class: "studio-slider" }, [el("span", { class: "studio-slider-label", text: label }), input, val]);
      }
      body.appendChild(el("div", { class: "studio-look" + (k === "dock" ? " studio-look-dock" : "") }, [
        el("div", { class: "studio-look-head" }, [
          el("div", {}, [el("div", { class: "studio-label", text: def.title }), el("div", { class: "studio-sub", text: def.sub }),
            // kit 2.23: Window background's Dark modes set the windows' look; these sliders count with Umbrel's blur
            null]),
          el("div", { class: "studio-look-actions" }, [badge, restore])
        ]),
        slider("Transparency", "tint", 100, 1, "%", true),
        slider("Blur", "blur", 60, 0.5, "px")
      ]));
    });
    body.appendChild(el("div", { class: "studio-actions" }, [restoreAll]));
  }

  // lighter effects (stored with the layout, so themes and the day/night schedule never switch it)
  function renderLite(body, status) {
    var L = config.layout;
    var LITE = [["off", "Off"], ["phone", "Phones only"], ["all", "Everywhere"]];
    var liteSeg = el("div", { class: "studio-seg" });
    LITE.forEach(function (o) {
      liteSeg.appendChild(el("button", { type: "button", class: "studio-seg-btn" + (L.lite === o[0] ? " is-on" : ""), text: o[1],
        onclick: function () {
          L.lite = o[0]; applyLayout();
          [].forEach.call(liteSeg.children, function (b, i) { b.className = "studio-seg-btn" + (LITE[i][0] === L.lite ? " is-on" : ""); });
          save().then(function () { say(status, o[0] === "off" ? "Full effects everywhere." : o[0] === "phone" ? "Lighter effects on phones and tablets." : "Lighter effects everywhere."); })
            .catch(function (err) { say(status, "Could not save: " + err.message, true); });
        } }));
    });
    body.appendChild(el("div", { class: "studio-row", "data-part": "lite" }, [
      el("div", {}, [el("div", { class: "studio-label", text: "Lighter effects" }),
        el("div", { class: "studio-sub", text: "Replaces live blur with a solid tint and shortens animations. Reduces load on phones and older computers. Overrides the blur settings in Visuals." })]),
      liteSeg
    ]));
  }

  // kit 2.22.2: Window background (stored with the layout, like Lighter effects)
  function renderWinBg(body, status) {
    var L = config.layout;
    var OPTS = [["dark", "Dark, no blur"], ["soft", "Dark + soft blur"], ["umbrel", "Umbrel's blur"]];
    var SUB = { dark: "Dark windows over your sharp wallpaper, no blur. The smoothest and lightest option.",
      soft: "The same dark windows, with your wallpaper softly blurred behind them. Light work: the blur is made once, not redone while you scroll.",
      umbrel: "Umbrel's own frosted glass (three blur layers). The heaviest option: windows can scroll less smoothly." };
    var seg = el("div", { class: "studio-seg" }), sub = el("div", { class: "studio-sub", text: SUB[L.winbg] });
    OPTS.forEach(function (o) {
      seg.appendChild(el("button", { type: "button", class: "studio-seg-btn" + (L.winbg === o[0] ? " is-on" : ""), text: o[1],
        onclick: function () {
          L.winbg = o[0]; applyLayout(); sub.textContent = SUB[o[0]];
          [].forEach.call(seg.children, function (b, i) { b.className = "studio-seg-btn" + (OPTS[i][0] === L.winbg ? " is-on" : ""); });
          save().then(function () { say(status, "Window background: " + o[1] + "."); }).catch(function (err) { say(status, "Could not save: " + err.message, true); });
        } }));
    });
    body.appendChild(el("div", { class: "studio-row", "data-part": "winbg" }, [
      el("div", {}, [el("div", { class: "studio-label", text: "Window background" }), sub]), seg]));
  }

  // ---- Icons tab
  function mediaInUse(name) {
    if (config.layout.logoImg && config.layout.logoImg.name === name) return true;
    if (config.wallpaper.images.some(function (i) { return i.name === name || nameOf(i.small) === name || nameOf(i.blur) === name ||
      (i.fit && i.fit.v.some(function (v) { return nameOf(v[0]) === name; })); })) return true;
    if (Object.keys(config.icons).some(function (k) { return config.icons[k].name === name; })) return true;
    return config.themes.some(function (t) {
      var ic = t.data.icons;
      return Object.keys(ic).some(function (k) { return ic[k].name === name; });
    });
  }
  function dropIcon(key) {
    localEdits++;
    var old = config.icons[key];
    delete config.icons[key];
    if (old && old.name && !mediaInUse(old.name)) api("DELETE", "/images/" + old.name).catch(function () {});
  }
  function findPack(id) { for (var i = 0; i < ICON_PACKS.length; i++) if (ICON_PACKS[i].id === id) return ICON_PACKS[i]; return null; }
  function svgUrl(svg) { return "data:image/svg+xml;charset=utf-8," + encodeURIComponent(svg); }
  function dockOriginal(id) { return "/assets/dock/dock-" + id + ".webp"; }
  // put an uploaded picture on an icon; the old picture is deleted if nothing else uses it
  function setIcon(key, label, res, pack) {
    localEdits++;
    var old = config.icons[key];
    config.icons[key] = { name: res.name, url: res.url, label: label };
    if (pack) config.icons[key].pack = pack;
    if (old && old.name !== res.name && !mediaInUse(old.name)) api("DELETE", "/images/" + old.name).catch(function () {});
  }
  function uploadPackIcon(pack, id) {
    var p = findPack(pack);
    if (!p || !p.icons[id]) return Promise.reject(new Error("that pack has no " + id + " icon"));
    return api("POST", "/images?kind=icon", new Blob([p.icons[id]], { type: "image/svg+xml" }), "image/svg+xml");
  }
  function iconFromFile(key, label, file, status) {
    say(status, "Uploading " + file.name + "...");
    return prepareIcon(file).then(function (pp) { return api("POST", "/images?kind=icon", pp.blob, pp.type); })
      .then(function (res) { setIcon(key, label, res); return save(); })
      .then(function () { openStudio(); say(document.querySelector(".studio-status"), label + " icon changed."); })
      .catch(function (err) { say(status, "Could not change the icon: " + err.message, true); });
  }
  function iconFromPack(key, label, pack, status) {
    say(status, "Saving...");
    return uploadPackIcon(pack, key.slice(5))
      .then(function (res) { setIcon(key, label, res, pack); return save(); })
      .then(function () { openStudio(); say(document.querySelector(".studio-status"), label + ": " + findPack(pack).name + " icon."); })
      .catch(function (err) { say(status, "Could not change the icon: " + err.message, true); });
  }
  function iconToDefault(key, label, status) {
    dropIcon(key); say(status, "Saving...");
    return save().then(function () { openStudio(); say(document.querySelector(".studio-status"), label + ": Umbrel's icon is back."); })
      .catch(function (err) { say(status, "Could not save: " + err.message, true); });
  }
  function applyPack(pack, status) {
    if (pack === "default") {
      DOCK_ITEMS.forEach(function (d) { dropIcon("dock:" + d[0]); });
      config.dial.style = "auto"; dialSync();
      say(status, "Saving...");
      return save().then(function () { openStudio(); say(document.querySelector(".studio-status"), "Umbrel's own dock icons are back."); })
        .catch(function (err) { say(status, "Could not save: " + err.message, true); });
    }
    var p = findPack(pack), chain = Promise.resolve(), done = 0;
    config.dial.style = "auto"; dialSync();          // the dock button follows the pack (kit 2.17)
    DOCK_ITEMS.forEach(function (d) {
      chain = chain.then(function () {
        return uploadPackIcon(pack, d[0]).then(function (res) { setIcon("dock:" + d[0], d[1], res, pack); done++; say(status, "Applying " + p.name + " (" + done + " of " + DOCK_ITEMS.length + ")..."); });
      });
    });
    return chain.then(save)
      .then(function () { openStudio(); say(document.querySelector(".studio-status"), "“" + p.name + "” icons applied to the dock."); })
      .catch(function (err) { save().catch(function () {}); say(status, "Could not apply the pack: " + err.message, true); });
  }
  // which pack the dock shows: a pack id, "default" (Umbrel's own) or "mixed"
  function dockPack() {
    var packs = DOCK_ITEMS.map(function (d) { var c = config.icons["dock:" + d[0]]; return c ? (c.pack || "custom") : "default"; });
    return packs.every(function (p) { return p === packs[0]; }) && packs[0] !== "custom" ? packs[0] : "mixed";
  }

  // a small menu under a button; items: {label, sub, thumbs: [url], checked, onpick} or {divider: "title"}
  var openMenuEl = null;
  function closeMenu() {
    if (!openMenuEl) return;
    openMenuEl.remove(); openMenuEl = null;
    document.removeEventListener("pointerdown", menuOutside, true);
    document.removeEventListener("keydown", menuKey, true);
  }
  function menuOutside(e) { if (openMenuEl && !openMenuEl.contains(e.target)) closeMenu(); }
  function menuKey(e) { if (e.key === "Escape") { e.stopPropagation(); closeMenu(); } }
  function thumbImg(url, cls) {
    var im = el("img", { alt: "", class: cls || "studio-menu-thumb", loading: "lazy" });
    srcDesc.set.call(im, url);
    return im;
  }
  function openMenu(anchor, title, items) {
    closeMenu();
    var menu = el("div", { class: "studio-menu", role: "menu" });
    if (title) menu.appendChild(el("div", { class: "studio-menu-title", text: title }));
    items.forEach(function (it) {
      if (it.divider !== undefined) { menu.appendChild(el("div", { class: "studio-menu-divider", text: it.divider })); return; }
      var thumbs = el("span", { class: "studio-menu-thumbs" });
      (it.thumbs || []).forEach(function (u) { thumbs.appendChild(thumbImg(u)); });
      if (it.glyph) thumbs.appendChild(el("span", { class: "studio-menu-glyph", text: it.glyph }));
      var row = el("button", { type: "button", role: "menuitem", class: "studio-menu-item" + (it.checked ? " is-on" : "") }, [
        thumbs,
        el("span", { class: "studio-menu-text" }, [el("span", { class: "studio-menu-label", text: it.label })].concat(it.sub ? [el("span", { class: "studio-menu-sub", text: it.sub })] : [])),
        el("span", { class: "studio-menu-check", text: it.checked ? "✓" : "" })
      ]);
      row.addEventListener("click", function (e) { e.preventDefault(); e.stopPropagation(); closeMenu(); it.onpick(); });
      menu.appendChild(row);
    });
    document.body.appendChild(menu);
    openMenuEl = menu;
    var r = anchor.getBoundingClientRect(), vw = window.innerWidth, vh = window.innerHeight;
    var w = Math.min(menu.offsetWidth, vw - 16), h = menu.offsetHeight;
    var left = Math.max(8, Math.min(r.left, vw - w - 8));
    var top = r.bottom + 6;
    if (top + h > vh - 8) top = Math.max(8, (r.top - h - 6 > 8) ? r.top - h - 6 : vh - h - 8);
    menu.style.left = left + "px"; menu.style.top = top + "px";
    menu.style.maxHeight = (vh - 16) + "px";
    setTimeout(function () {
      document.addEventListener("pointerdown", menuOutside, true);
      document.addEventListener("keydown", menuKey, true);
      var first = menu.querySelector(".studio-menu-item"); if (first) first.focus();
    }, 0);
  }

  // browse Umbrel's own Files (Home folder) and pick a picture; uses Umbrel's login, all in the browser
  var IMAGE_MIME = /^image\/(png|webp|svg\+xml|jpeg|gif|avif)$/;
  var filesToken = null;
  function umbrelQuery(proc, input) {
    return fetch("/trpc/" + proc + (input ? "?input=" + encodeURIComponent(JSON.stringify(input)) : ""), { headers: { Authorization: "Bearer " + token() }, cache: "no-store" })
      .then(function (r) { return r.json().then(function (j) { if (!r.ok || !j.result) throw new Error((j.error && j.error.message) || ("HTTP " + r.status)); return j.result.data; }); });
  }
  function fileUrl(path) {
    var t = filesToken ? Promise.resolve(filesToken) : umbrelQuery("user.getHttpApiToken").then(function (x) { filesToken = x; setTimeout(function () { filesToken = null; }, 10 * 60000); return x; });
    return t.then(function (x) { return "/api/files/view?path=" + encodeURIComponent(path) + "&token=" + encodeURIComponent(x); });
  }
  function openFilesPicker(onPick) {
    closeMenu();
    var path = "/Home", alive = true;
    var list = el("div", { class: "studio-files-list" });
    var where = el("div", { class: "studio-files-path" });
    var up = el("button", { type: "button", class: "studio-btn studio-btn-sm", text: "↑ Up" });
    var note = el("div", { class: "studio-sub studio-files-note" });
    function close() { alive = false; wrap.remove(); document.removeEventListener("keydown", onKey, true); }
    function onKey(e) { if (e.key === "Escape") { e.stopPropagation(); close(); } }
    var wrap = el("div", { class: "studio-files-overlay" }, [
      el("div", { class: "studio-files-card", role: "dialog", "aria-label": "Choose a picture from Umbrel Files" }, [
        el("div", { class: "studio-files-head" }, [
          el("div", { class: "studio-h", text: "Choose from Umbrel Files" }),
          el("button", { type: "button", class: "studio-files-close", "aria-label": "Close", text: "×", onclick: close })
        ]),
        el("div", { class: "studio-files-bar" }, [up, where]),
        list, note
      ])
    ]);
    wrap.addEventListener("pointerdown", function (e) { if (e.target === wrap) close(); });
    document.addEventListener("keydown", onKey, true);
    up.addEventListener("click", function () { if (path !== "/Home") load(path.slice(0, path.lastIndexOf("/")) || "/Home"); });
    function load(p) {
      path = p;
      where.textContent = p.replace(/^\/Home/, "Home").split("/").join(" › ");
      up.disabled = p === "/Home";
      list.textContent = ""; note.textContent = "Loading...";
      umbrelQuery("files.list", { path: p }).then(function (d) {
        if (!alive || path !== p) return;
        var files = (d && d.files) || [];
        var dirs = files.filter(function (f) { return f.type === "directory"; });
        var pics = files.filter(function (f) { return IMAGE_MIME.test(f.type || ""); });
        var other = files.length - dirs.length - pics.length;
        note.textContent = !dirs.length && !pics.length ? "No folders or pictures here." : (other ? other + " other file(s) hidden (only pictures are shown)." : "");
        dirs.sort(function (a, b) { return a.name.localeCompare(b.name); }).forEach(function (f) {
          list.appendChild(el("button", { type: "button", class: "studio-files-item is-dir", onclick: function () { load(f.path); } }, [
            el("span", { class: "studio-files-thumb studio-files-folder", text: "\ud83d\udcc1" }), el("span", { class: "studio-files-name", text: f.name })]));
        });
        pics.sort(function (a, b) { return a.name.localeCompare(b.name); }).forEach(function (f) {
          var box = el("span", { class: "studio-files-thumb" });
          if (f.size <= 8 * 1024 * 1024) fileUrl(f.path).then(function (u) { if (alive) box.appendChild(thumbImg(u, "studio-files-img")); }).catch(function () {});
          list.appendChild(el("button", { type: "button", class: "studio-files-item", title: f.name, onclick: function () {
            if (f.size > 30 * 1024 * 1024) { note.textContent = "That picture is too big (over 30 MB) for an icon."; return; }
            note.textContent = "Fetching " + f.name + "...";
            fileUrl(f.path).then(function (u) { return fetch(u, { cache: "no-store" }); })
              .then(function (r) { if (!r.ok) throw new Error("HTTP " + r.status); return r.blob(); })
              .then(function (b) { close(); onPick(new File([b], f.name, { type: f.type || b.type })); })
              .catch(function (err) { note.textContent = "Could not fetch that picture: " + err.message; });
          } }, [box, el("span", { class: "studio-files-name", text: f.name })]));
        });
      }).catch(function (err) { if (alive) note.textContent = "Could not open Umbrel Files: " + err.message; });
    }
    document.body.appendChild(wrap);
    load("/Home");
  }

  function renderIcons(body, status) {
    var icons = config.icons, count = Object.keys(icons).length;
    body.appendChild(el("div", { class: "studio-section-head" }, [
      el("div", {}, [
        el("div", { class: "studio-h", text: "Icons" }),
        el("div", { class: "studio-sub", text: "Apply an icon pack, or select an icon to change it." })
      ]),
      el("span", { class: "studio-badge" + (count ? " is-on" : ""), text: count ? count + " changed" : "Umbrel default" })
    ]));

    // the whole-dock pack chooser
    var now = dockPack(), nowPack = findPack(now);
    var packBtn = el("button", { type: "button", class: "studio-pack-btn", "aria-haspopup": "menu" }, [
      el("span", { class: "studio-menu-thumbs" }, DOCK_ITEMS.slice(0, 4).map(function (d) {
        var c = icons["dock:" + d[0]];
        return thumbImg(c ? c.url : dockOriginal(d[0]));
      }).concat([thumbImg(dialIcon())])),
      el("span", { class: "studio-pack-name", text: nowPack ? nowPack.name : now === "default" ? "Umbrel default" : "Mixed" }),
      el("span", { class: "studio-pack-caret", text: "▾" })
    ]);
    packBtn.addEventListener("click", function () {
      var items = [{ label: "Umbrel default", sub: "Umbrel's own dock icons", thumbs: DOCK_ITEMS.slice(0, 4).map(function (d) { return dockOriginal(d[0]); }).concat([svgUrl(DIAL_LINE)]),
        checked: now === "default", onpick: function () { applyPack("default", status); } }, { divider: "Icon packs" }];
      ICON_PACKS.forEach(function (p) {
        items.push({ label: p.name, sub: p.sub, checked: now === p.id, thumbs: DOCK_ITEMS.slice(0, 4).map(function (d) { return svgUrl(p.icons[d[0]]); }).concat(p.icons.dial ? [svgUrl(p.icons.dial)] : []),
          onpick: function () { applyPack(p.id, status); } });
      });
      openMenu(packBtn, "Dock icon pack", items);
    });
    body.appendChild(el("div", { class: "studio-row" }, [
      el("div", {}, [el("div", { class: "studio-label", text: "Round icons" }),
        el("div", { class: "studio-sub", text: "Show icons as circles instead of rounded squares on the home screen, the dock and the dial." })]),
      toggle(config.iconShape === "round", "Round icons", function (on) {
        config.iconShape = on ? "round" : "square"; applyShape(); dialClose();
        save().then(function () { say(status, on ? "Icons are round." : "Icons are rounded squares."); }).catch(function (e) { say(status, "Not saved: " + e.message, true); });
      })
    ]));
    body.appendChild(el("div", { class: "studio-row studio-row-pack" }, [
      el("div", {}, [el("div", { class: "studio-label", text: "Icon pack" }),
        el("div", { class: "studio-sub", text: "Changes all dock icons and the dock button at once." })]),
      packBtn
    ]));

    var input = el("input", { type: "file", accept: "image/png,image/webp,image/svg+xml,image/jpeg,image/avif,image/gif", class: "studio-file" });
    var pending = null;
    input.addEventListener("change", function () {
      var f = input.files && input.files[0], p = pending; input.value = ""; pending = null;
      if (f && p) iconFromFile(p.key, p.label, f, status);
    });
    body.appendChild(input);

    function tile(key, label, original) {
      var custom = icons[key], dockId = key.indexOf("dock:") === 0 ? key.slice(5) : null;
      var pic = thumbImg(custom ? custom.url : original, "studio-icon-img");
      var badge = custom && custom.pack && findPack(custom.pack) ? findPack(custom.pack).name : custom ? "Your picture" : "";
      var kids = [el("span", { class: "studio-icon-box" }, [pic]), el("span", { class: "studio-icon-name", text: label })];
      if (badge) kids.push(el("span", { class: "studio-icon-tag", text: badge }));
      var t = el("button", { type: "button", class: "studio-icon" + (custom ? " is-custom" : ""), "aria-haspopup": "menu", title: "Change the " + label + " icon" }, kids);
      t.addEventListener("click", function () {
        var items = [{ label: "Umbrel default", sub: "Umbrel's own icon", thumbs: [original], checked: !custom, onpick: function () { if (custom) iconToDefault(key, label, status); } }];
        if (dockId) {
          items.push({ divider: "From a pack" });
          ICON_PACKS.forEach(function (p) {
            if (!p.icons[dockId]) return;
            items.push({ label: p.name, thumbs: [svgUrl(p.icons[dockId])], checked: !!(custom && custom.pack === p.id), onpick: function () { iconFromPack(key, label, p.id, status); } });
          });
        }
        items.push({ divider: "Your own picture" });
        items.push({ label: "From this computer...", sub: "PNG, WebP, SVG or JPEG", glyph: "\ud83d\udcbb", onpick: function () { pending = { key: key, label: label }; input.click(); } });
        items.push({ label: "From Umbrel Files...", sub: "Pick a picture saved on your Umbrel", glyph: "\ud83d\uddc2", onpick: function () { openFilesPicker(function (file) { iconFromFile(key, label, file, status); }); } });
        openMenu(t, label + " icon", items);
      });
      return t;
    }
    body.appendChild(el("div", { class: "studio-label studio-group-title", text: "Dock" }));
    var dock = el("div", { class: "studio-icons" });
    DOCK_ITEMS.forEach(function (d) { dock.appendChild(tile("dock:" + d[0], d[1], dockOriginal(d[0]))); });
    // the app dial's button (kit 2.16): its icon follows the dock's pack, or one chosen here
    (function () {
      var st = config.dial.style, p = findPack(st);
      var name = st === "auto" ? "Matches the dock" : st === "line" ? "Umbrel lines" : p ? p.name : "";
      var t = el("button", { type: "button", class: "studio-icon" + (st !== "auto" ? " is-custom" : ""), "aria-haspopup": "menu", title: "Change the dock button icon" },
        [el("span", { class: "studio-icon-box" }, [thumbImg(dialIcon(), "studio-icon-img")]), el("span", { class: "studio-icon-name", text: "Dock button" }),
         el("span", { class: "studio-icon-tag", text: name })]);
      t.addEventListener("click", function () {
        function pick(v, label) { return function () { config.dial.style = v; dialSync(); save().then(function () { openStudio("icons"); say(document.querySelector(".studio-status"), "App dial button: " + label + "."); }); }; }
        var items = [{ label: "Match the dock", sub: "Follows the dock icon pack", thumbs: [dialIcon("auto")], checked: st === "auto", onpick: pick("auto", "matches the dock") },
          { label: "Umbrel lines", sub: "White lines, like Umbrel's dock", thumbs: [dialIcon("line")], checked: st === "line", onpick: pick("line", "Umbrel lines") }, { divider: "From a pack" }];
        ICON_PACKS.forEach(function (pk) { items.push({ label: pk.name, thumbs: [dialIcon(pk.id)], checked: st === pk.id, onpick: pick(pk.id, pk.name) }); });
        openMenu(t, "App dial button", items);
      });
      dock.appendChild(t);
    })();
    body.appendChild(dock);

    var apps = {};
    Object.keys(seenApps).forEach(function (id) { apps[id] = seenApps[id]; });
    Object.keys(icons).forEach(function (k) { if (k.indexOf("app:") === 0 && !apps[k.slice(4)]) apps[k.slice(4)] = icons[k].label || k.slice(4); });
    var ids = Object.keys(apps).sort(function (a, b) { return apps[a].localeCompare(apps[b]); });
    body.appendChild(el("div", { class: "studio-label studio-group-title", text: "Apps" }));
    if (!ids.length) body.appendChild(el("div", { class: "studio-sub", text: "Open the home screen once to load the app list." }));
    else {
      var grid = el("div", { class: "studio-icons" });
      ids.forEach(function (id) { grid.appendChild(tile("app:" + id, apps[id], ownIcon(id))); });
      body.appendChild(grid);
    }
    body.appendChild(el("div", { class: "studio-actions" }, [
      el("button", { class: "studio-btn", type: "button", disabled: count ? null : "disabled", text: "Restore all icons",
        onclick: function () {
          Object.keys(icons).forEach(dropIcon);
          say(status, "Saving...");
          save().then(function () { openStudio(); say(document.querySelector(".studio-status"), "Umbrel's own icons are back."); })
            .catch(function (err) { say(status, "Could not save: " + err.message, true); });
        } })
    ]));
  }

  // ---- Themes tab
  function snapshot() {
    return { wallpaper: normWall(config.wallpaper), appearance: clone(config.appearance), icons: clone(config.icons) };
  }
  function newId() { return "t" + Date.now().toString(36) + Math.random().toString(36).slice(2, 6); }
  function themePreview(t) {
    var dt = t.data, box = el("div", { class: "studio-theme-pic" });
    var w = dt.wallpaper, img = null;
    if (w && w.managed) {
      var list = config.wallpaper.images, pick = null;
      for (var i = 0; i < list.length; i++) if (list[i].name === w.current) pick = list[i];
      if (!pick && w.rotate > 0 && list.length) pick = list[0];
      if (pick) { img = el("img", { alt: "", loading: "lazy" }); srcDesc.set.call(img, pick.url); }
    }
    if (img) box.appendChild(img);
    else box.appendChild(el("span", { class: "studio-theme-pic-label", text: w ? "Umbrel wallpaper" : "Your wallpaper" }));
    var a = dt.appearance;
    if (a) {
      // three little glass strips showing how dark each part is
      var strips = el("div", { class: "studio-theme-strips" });
      ["menus", "windows", "dock"].forEach(function (k) {
        var g = a[k].on ? a[k] : LOOKS[k];
        var sEl = el("span", { class: "studio-theme-strip" });
        sEl.style.background = "rgba(0,0,0," + Math.max(0.08, g.tint / 100) + ")";
        sEl.style.backdropFilter = sEl.style.webkitBackdropFilter = "blur(" + Math.min(g.blur, 12) + "px)";
        strips.appendChild(sEl);
      });
      box.appendChild(strips);
    }
    return box;
  }
  function applyTheme(t, status) {
    var dt = t.data;
    if (dt.wallpaper) Object.assign(config.wallpaper, normWall(dt.wallpaper));
    if (dt.appearance) config.appearance = clone(dt.appearance);
    if (dt.icons) config.icons = clone(dt.icons);
    if (t.winbg) { config.layout.winbg = t.winbg; applyLayout(); }   // kit 2.25: a ready-made look sets Window background too
    var wasScheduled = config.schedule.on;
    config.schedule.on = false;
    say(status, "Applying...");
    save().then(function () { openStudio(); say(document.querySelector(".studio-status"), "\u201c" + t.name + "\u201d applied." + (wasScheduled ? " The theme schedule was turned off." : "")); })
      .catch(function (err) { say(status, "Could not save: " + err.message, true); });
  }
  // kit 2.23: in the Appearance window a theme is chosen by clicking its picture (Umbrel's widget-picker pattern);
  // the Apply buttons stay for Harrbor classic
  function themePick(pic, apply) {
    pic.classList.add("studio-theme-pick");
    origSetAttr.call(pic, "role", "button"); origSetAttr.call(pic, "tabindex", "0"); origSetAttr.call(pic, "aria-label", "Use this theme");
    pic.addEventListener("click", apply);
    pic.addEventListener("keydown", function (e) { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); apply(); } });
    return pic;
  }
  function renderThemes(body, status) {
    var themes = config.themes, sc = config.schedule, showing = scheduledTheme();
    // kit 2.18: each theme card says whether it is the day or the night theme; the times are set below the themes
    function whenChips(t) {
      function chip(kind, label) {
        var key = kind + "Theme", on = sc[key] === t.id;
        return el("button", { type: "button", class: "studio-chip-btn" + (on ? " is-on" : ""), "aria-pressed": on ? "true" : "false", text: label,
          title: on ? "Stop using this theme at " + kind : "Use this theme at " + kind,
          onclick: function () {
            var next = Object.assign({}, sc);
            next[key] = on ? "" : t.id;
            if (!on && next[kind === "day" ? "nightTheme" : "dayTheme"] === t.id) next[kind === "day" ? "nightTheme" : "dayTheme"] = "";
            next.on = !!(next.dayTheme && next.nightTheme);
            config.schedule = next;
            save().then(function () {
              openStudio();
              var now = scheduledTheme();
              say(document.querySelector(".studio-status"), next.on ? "Day and night themes on. Showing \u201c" + (now ? now.name : "") + "\u201d now." :
                (next.dayTheme || next.nightTheme ? "Choose a " + (next.dayTheme ? "night" : "day") + " theme to start switching." : "Day and night switching off."));
            }).catch(function (err) { say(status, "Could not save: " + err.message, true); });
          } });
      }
      return el("div", { class: "studio-theme-when" }, [chip("day", "Day"), chip("night", "Night")]);
    }
    body.appendChild(el("div", { class: "studio-section-head" }, [
      el("div", {}, [
        el("div", { class: "studio-h", text: "Themes" }),
        el("div", { class: "studio-sub", text: "A theme saves the wallpaper, transparency and icons together, so the whole look can be switched at once." })
      ]),
      el("span", { class: "studio-badge" + (showing ? " is-on" : ""), text: showing ? "Showing: " + showing.name : themes.length + " saved" })
    ]));

    // save current look
    var nameIn = el("input", { type: "text", maxlength: "40", placeholder: "Name, e.g. Work or Night", class: "studio-text", "aria-label": "Theme name" });
    function saveNew() {
      var nm = nameIn.value.trim();
      if (!nm) { nameIn.focus(); say(status, "Give the theme a name first.", true); return; }
      if (themes.length >= 50) { say(status, "You can keep up to 50 themes. Delete one first.", true); return; }
      themes.push({ id: newId(), name: nm.slice(0, 40), saved: Date.now(), data: snapshot() });
      say(status, "Saving...");
      save().then(function () { openStudio(); say(document.querySelector(".studio-status"), "\u201c" + nm + "\u201d saved."); })
        .catch(function (err) { say(status, "Could not save: " + err.message, true); });
    }
    nameIn.addEventListener("keydown", function (e) { if (e.key === "Enter") { e.preventDefault(); saveNew(); } });
    body.appendChild(el("div", { class: "studio-row" }, [
      el("div", {}, [el("div", { class: "studio-label", text: "Save current look" }), el("div", { class: "studio-sub", text: "Saves the current wallpaper (or rotation), transparency and icons as a theme." })]),
      el("div", { class: "studio-rot-ctrl" }, [nameIn, el("button", { type: "button", class: "studio-btn studio-btn-gold", text: "Save theme", onclick: saveNew })])
    ]));

    // your themes
    body.appendChild(el("div", { class: "studio-label studio-group-title", text: "Your themes" }));
    if (!themes.length) body.appendChild(el("div", { class: "studio-sub studio-gap", text: "No saved themes." }));
    else {
      var grid = el("div", { class: "studio-themes" });
      themes.forEach(function (t) {
        var isLive = showing && showing.id === t.id;
        grid.appendChild(el("div", { class: "studio-theme" + (isLive ? " is-live" : "") }, [
          themePick(themePreview(t), function () { applyTheme(t, status); }),
          el("div", { class: "studio-theme-name", text: t.name }),
          whenChips(t),
          el("div", { class: "studio-theme-actions" }, [
            el("button", { type: "button", class: "studio-btn studio-btn-sm studio-btn-gold studio-theme-apply", text: "Apply", onclick: function () { applyTheme(t, status); } }),
            el("button", { type: "button", class: "studio-link", text: "Update", title: "Replace this theme with your current look",
              onclick: function () {
                ask("Replace \u201c" + t.name + "\u201d with your current look?").then(function (ok) { if (!ok) return;
                t.data = snapshot(); t.saved = Date.now();
                save().then(function () { openStudio(); say(document.querySelector(".studio-status"), "\u201c" + t.name + "\u201d updated."); })
                  .catch(function (err) { say(status, "Could not save: " + err.message, true); });
    });
  } }),
            el("button", { type: "button", class: "studio-link", text: "Rename",
              onclick: function () {
                askText("New name for this theme:", t.name).then(function (nm) {
                  if (nm === null || !nm.trim()) return;
                  t.name = nm.trim().slice(0, 40);
                  save().then(function () { openStudio(); }).catch(function (err) { say(status, "Could not save: " + err.message, true); });
                });
              } }),
            el("button", { type: "button", class: "studio-link studio-link-bad", text: "Delete",
              onclick: function () {
                ask("Delete the theme \u201c" + t.name + "\u201d? Your wallpapers and icons stay in Studio.").then(function (ok) { if (!ok) return;
                var gone = Object.keys(t.data.icons).map(function (k) { return t.data.icons[k].name; });
                config.themes = themes.filter(function (x) { return x.id !== t.id; });
                if (sc.dayTheme === t.id) sc.dayTheme = "";
                if (sc.nightTheme === t.id) sc.nightTheme = "";
                if (sc.on && (!findTheme(sc.dayTheme) || !findTheme(sc.nightTheme))) sc.on = false;
                gone.forEach(function (nm) { if (nm && !mediaInUse(nm)) api("DELETE", "/images/" + nm).catch(function () {}); });
                save().then(function () { openStudio(); say(document.querySelector(".studio-status"), "Theme deleted."); })
                  .catch(function (err) { say(status, "Could not save: " + err.message, true); });
    });
  } })
          ])
        ]));
      });
      body.appendChild(grid);
    }

    // ready-made
    body.appendChild(el("div", { class: "studio-label studio-group-title", text: "Ready-made looks" }));
    var pg = el("div", { class: "studio-themes" });
    PRESETS.forEach(function (t) {
      var applyPreset = function () {
        askIf(t.full, "Go back to Umbrel's own wallpaper, icons and glass? Your uploads and saved themes are kept.").then(function (ok) { if (ok) applyTheme(t, status); });
      };
      pg.appendChild(el("div", { class: "studio-theme" + (showing && showing.id === t.id ? " is-live" : "") }, [
        themePick(themePreview(t), applyPreset),
        el("div", { class: "studio-theme-name", text: t.name }),
        el("div", { class: "studio-sub studio-theme-sub", text: t.sub }),
        whenChips(t),
        el("div", { class: "studio-theme-actions" }, [
          el("button", { type: "button", class: "studio-btn studio-btn-sm studio-theme-apply", text: "Apply", onclick: function () {
            askIf(t.full, "Go back to Umbrel's own wallpaper, icons and glass? Your uploads and saved themes are kept.").then(function (ok) { if (!ok) return;
            applyTheme(t, status);
    });
  } })
        ])
      ]));
    });
    body.appendChild(pg);

    // day and night: which theme is chosen on the cards above; the switch times here
    var dayAt = el("input", { type: "time", class: "studio-num studio-time", value: sc.dayAt, "aria-label": "Day starts at" });
    var nightAt = el("input", { type: "time", class: "studio-num studio-time", value: sc.nightAt, "aria-label": "Night starts at" });
    var dT = findTheme(sc.dayTheme), nT = findTheme(sc.nightTheme);
    function commitTimes() {
      config.schedule = Object.assign({}, sc, { dayAt: cleanTime(dayAt.value, sc.dayAt), nightAt: cleanTime(nightAt.value, sc.nightAt) });
      save().then(function () { openStudio(); say(document.querySelector(".studio-status"), "Times saved."); })
        .catch(function (err) { say(status, "Could not save: " + err.message, true); });
    }
    dayAt.addEventListener("change", commitTimes); nightAt.addEventListener("change", commitTimes);
    var sw = toggle(sc.on, "Day and night themes", function (on) {
      if (on && (!dT || !nT)) { say(status, "Mark one theme as Day and one as Night first.", true); openStudio(); return; }
      config.schedule = Object.assign({}, sc, { on: on });
      save().then(function () { openStudio(); say(document.querySelector(".studio-status"), on ? "Day and night themes on." : "Day and night themes off."); })
        .catch(function (err) { say(status, "Could not save: " + err.message, true); });
    });
    body.appendChild(el("div", { class: "studio-look studio-gap" }, [
      el("div", { class: "studio-look-head" }, [
        el("div", {}, [el("div", { class: "studio-label", text: "Day and night themes" }),
          el("div", { class: "studio-sub", text: "Mark one theme as Day and one as Night on the cards above. Each device switches at these times using its own clock." +
            (dT || nT ? " Day: " + (dT ? dT.name : "not set") + " \u00b7 Night: " + (nT ? nT.name : "not set") + "." : "") })]),
        sw
      ]),
      el("div", { class: "studio-sched" }, [el("span", { class: "studio-slider-label", text: "Day from" }), dayAt]),
      el("div", { class: "studio-sched" }, [el("span", { class: "studio-slider-label", text: "Night from" }), nightAt])
    ]));
  }

  // ---- Layout tab
  var layoutDevice = null;
  function toggle(on, label, onchange) {
    var b = el("button", { type: "button", role: "switch", "aria-checked": on ? "true" : "false", "aria-label": label, class: "studio-switch" + (on ? " is-on" : "") }, [el("span", { class: "studio-switch-knob" })]);
    b.addEventListener("click", function () {
      on = !on; b.className = "studio-switch" + (on ? " is-on" : ""); b.setAttribute("aria-checked", on ? "true" : "false"); onchange(on);
    });
    return b;
  }
  // ---- Layout (kit 2.17): Desktop / Phone, then one style at a time: Menu (home screen and Umbrel's dock) or
  // Dock (one button that opens the app dial). Only the chosen style's settings are shown.
  function renderLayout(body, status) {
    var L = config.layout, c = config.dial = normDial(config.dial);
    if (!layoutDevice) layoutDevice = window.innerWidth <= PHONE_MAX ? "phone" : "computer";
    var dk = layoutDevice, dv = DEVICES[dk], v = L[dk], mode = c.on ? "dock" : "menu";
    var timer = null;
    function persist(msg) {
      clearTimeout(timer);
      timer = setTimeout(function () {
        save().then(function () { say(status, msg || "Saved."); }).catch(function (err) { say(status, "Could not save: " + err.message, true); });
      }, 300);
    }
    function changed() { v.on = true; applyLayout(); markOn(); }
    function dialChanged() { dialClose(); dialApps = null; applyLayout(); dialSync(); markOn(); }
    var anyOn = L.computer.on || L.phone.on || L.hiddenApps.length || L.hiddenDock.length || c.on;
    var topBadge = el("span", { class: "studio-badge" + (anyOn ? " is-on" : ""), text: anyOn ? "Managed by Studio" : "Umbrel default" });
    function markOn() { topBadge.textContent = "Managed by Studio"; topBadge.className = "studio-badge is-on"; restoreDev.removeAttribute("disabled"); }
    body.appendChild(el("div", { class: "studio-section-head" }, [
      el("div", {}, [el("div", { class: "studio-h", text: "Layout" }),
        el("div", { class: "studio-sub", text: "Home screen, dock and greeting. Desktop and phone screens are set separately." })]),
      topBadge
    ]));
    var seg = el("div", { class: "studio-seg-row" });
    Object.keys(DEVICES).forEach(function (k) {
      seg.appendChild(el("button", { type: "button", class: "studio-tab" + (k === dk ? " is-active" : ""), text: DEVICES[k].title + (L[k].on ? " •" : ""),
        onclick: function () { layoutDevice = k; openStudio("layout"); } }));
    });
    body.appendChild(seg);
    var here = window.innerWidth <= PHONE_MAX ? "phone" : "computer";
    if (here !== dk) body.appendChild(el("div", { class: "studio-sub studio-gap", text: dv.title + " settings apply to screens " + (dk === "phone" ? "narrower than 640 px" : "640 px and wider") + ", so they are not visible on this screen." }));

    function rangeRow(label, get, set, min, max, step, unit, onchange) {
      var val = el("span", { class: "studio-val", text: get() + unit });
      var input = el("input", { type: "range", min: String(min), max: String(max), step: String(step), value: String(get()), class: "studio-range", "aria-label": label });
      function paint() { input.style.setProperty("--fill", ((input.value - min) / (max - min) * 100) + "%"); }
      paint();
      input.addEventListener("input", function () { set(+input.value); val.textContent = input.value + unit; paint(); if (onchange.live) onchange.live(); });
      input.addEventListener("change", function () { onchange(); });
      return el("label", { class: "studio-slider" }, [el("span", { class: "studio-slider-label", text: label }), input, val]);
    }
    function devSlider(label, key, min, max, step, unit) {
      var done = function () { persist(dv.title + " layout saved."); };
      done.live = function () { changed(); paintArrange(); };
      return rangeRow(label, function () { return v[key]; }, function (x) { v[key] = x; }, min, max, step, unit, done);
    }
    function dialSlider(label, key, min, max, step, unit) {
      var done = function () { dialChanged(); persist("Dock settings saved."); paintArrange(); };
      done.live = paintArrange;          // the preview follows the slider as it moves
      return rangeRow(label, function () { return c[key]; }, function (x) { c[key] = x; }, min, max, step, unit, done);
    }
    function line(label, ctrl) { return el("div", { class: "studio-line" }, [el("span", { class: "studio-slider-label", text: label }), ctrl]); }
    function card(title, sub, kids) {
      return el("div", { class: "studio-look" }, [el("div", { class: "studio-look-head" }, [el("div", {}, [el("div", { class: "studio-label", text: title })].concat(sub ? [el("div", { class: "studio-sub", text: sub })] : []))])].concat(kids));
    }
    function dialSelect(label, key, opts) {
      var s = el("select", { class: "studio-select", "aria-label": label }, opts.map(function (o) { return el("option", { value: o[0], text: o[1] }); }));
      s.value = c[key];
      s.addEventListener("change", function () { c[key] = s.value; dialChanged(); persist("Dock settings saved."); paintArrange(); });
      return line(label, s);
    }

    // greeting and logo: the same for both styles
    var gSel = el("select", { class: "studio-select", "aria-label": "Greeting" }, [
      el("option", { value: "umbrel", text: "Umbrel greeting" }), el("option", { value: "custom", text: "Custom text" }), el("option", { value: "hidden", text: "None" })]);
    gSel.value = v.greeting;
    var gText = el("input", { type: "text", maxlength: "60", class: "studio-text", placeholder: "Welcome home", value: v.greetingText, "aria-label": "Greeting text" });
    var gRow = line("Text", gText);
    gRow.style.display = v.greeting === "custom" ? "" : "none";
    gSel.addEventListener("change", function () { v.greeting = gSel.value; gRow.style.display = v.greeting === "custom" ? "" : "none"; changed(); persist("Saved."); paintArrange(); });
    gText.addEventListener("input", function () { v.greetingText = gText.value; changed(); paintArrange(); });
    gText.addEventListener("change", function () { persist("Greeting saved."); });
    var lSel = el("select", { class: "studio-select", "aria-label": "Logo" }, [
      el("option", { value: "umbrel", text: "Umbrel logo" }), el("option", { value: "custom", text: "Custom image" }), el("option", { value: "hidden", text: "None" })]);
    lSel.value = v.logoMode;
    var lFile = el("input", { type: "file", accept: "image/png,image/webp,image/svg+xml", class: "studio-file" });
    var lPrev = el("span", { class: "studio-logo-prev" });
    function paintLogoPrev() {
      lPrev.textContent = "";
      if (L.logoImg) { var im = el("img", { alt: "" }); srcDesc.set.call(im, L.logoImg.url); lPrev.appendChild(im); }
      else lPrev.appendChild(el("span", { class: "studio-sub", text: "No image yet" }));
    }
    paintLogoPrev();
    var lRow = line("Image", el("div", { class: "studio-logo-row" }, [lPrev,
      el("button", { type: "button", class: "studio-btn studio-btn-sm", text: "Upload PNG", onclick: function () { lFile.click(); } }), lFile]));
    lRow.style.display = v.logoMode === "custom" ? "" : "none";
    lSel.addEventListener("change", function () { v.logoMode = lSel.value; v.logo = v.logoMode !== "hidden"; lRow.style.display = v.logoMode === "custom" ? "" : "none"; changed(); persist("Saved."); paintArrange(); if (v.logoMode === "custom" && !L.logoImg) lFile.click(); });
    lFile.addEventListener("change", function () {
      var f = lFile.files && lFile.files[0]; lFile.value = "";
      if (!f) return;
      if (f.size > 2 * 1024 * 1024) return say(status, "The logo must be smaller than 2 MB.", true);
      say(status, "Uploading the logo...");
      api("POST", "/images?kind=logo", f, f.type || "image/png").then(function (res) {
        var old = L.logoImg; L.logoImg = { url: res.url, name: res.name };
        if (old && old.name !== res.name && !mediaInUse(old.name)) api("DELETE", "/images/" + old.name).catch(function () {});
        v.logoMode = "custom"; v.logo = true; changed(); paintLogoPrev(); paintArrange();
        return save();
      }).then(function () { say(status, "Logo saved."); }).catch(function (err) { say(status, "Could not upload the logo: " + err.message, true); });
    });
    body.appendChild(card("Greeting and logo", "Shown on the home screen in both styles. Their position is set under each style below.", [line("Greeting", gSel), gRow, line("Logo", lSel), lRow]));

    // the style
    body.appendChild(el("div", { class: "studio-label studio-group-title", text: "Style" }));
    var STYLES = [["menu", "Menu", "Apps on the home screen and Umbrel's dock."], ["dock", "Dock", "One dock button that opens all apps on a dial."]];
    var mseg = el("div", { class: "studio-style-row" });
    STYLES.forEach(function (o) {
      mseg.appendChild(el("button", { type: "button", class: "studio-style" + (mode === o[0] ? " is-on" : ""), "aria-pressed": mode === o[0] ? "true" : "false",
        onclick: function () {
          if (mode === o[0]) return;
          c.on = o[0] === "dock"; dialChanged();
          save().then(function () { openStudio("layout"); say(document.querySelector(".studio-status"), (c.on ? "Dock" : "Menu") + " style applied."); })
            .catch(function (err) { say(status, "Could not save: " + err.message, true); });
        } }, [el("span", { class: "studio-style-pic is-" + o[0] }), el("span", { class: "studio-style-name", text: o[1] }), el("span", { class: "studio-style-sub", text: o[2] })]));
    });
    body.appendChild(mseg);

    // kit 2.18.12: where the greeting and logo sit, and how big, for this device in this style
    function greetCard() {
      var gp = greetPos(v, dk, mode), yk = mode === "dock" ? "gyDock" : "gyMenu", sk = mode === "dock" ? "gsDock" : "gsMenu";
      var cur = { y: gp.y, s: gp.s };
      var done = function () { persist("Greeting saved."); };
      done.live = function () { changed(); paintArrange(); };
      var reset = el("button", { type: "button", class: "studio-btn studio-btn-sm", text: "Reset", onclick: function () {
        v[yk] = mode === "dock" ? null : 0; v[sk] = 100; changed(); persist("Greeting back to its usual place."); openStudio("layout");
      } });
      return card("Greeting and logo position", dv.title + ", " + (mode === "dock" ? "Dock" : "Menu") + " style. 0% is the top of the screen, 50% the middle.", [
        rangeRow("Height", function () { return cur.y; }, function (x) { cur.y = x; v[yk] = x; }, 0, 100, 1, "%", done),
        rangeRow("Size", function () { return cur.s; }, function (x) { cur.s = x; v[sk] = x; }, 60, 160, 5, "%", done),
        el("div", { class: "studio-btn-row-end" }, [reset])
      ]);
    }
    var arrange = el("div", { class: "studio-arrange" });
    if (mode === "menu") {
      body.appendChild(card("Home screen", null, [
        devSlider("Icon size", "icon", 60, 130, 5, "%"),
        devSlider("Spacing", "spacing", 40, 200, 5, "%"),
        line("App names", toggle(v.labels, "App names", function (on) { v.labels = on; changed(); persist("Saved."); paintArrange(); })),
        line("Search button", toggle(v.search, "Search button", function (on) { v.search = on; changed(); persist(on ? "Search button shown." : "Search button hidden. Ctrl+K still opens search."); }))
      ]));
      body.appendChild(card("Dock", null, [devSlider("Dock size", "dock", 60, 140, 5, "%")]));
      body.appendChild(greetCard());
      body.appendChild(card("Arrange", "Drag dock buttons to reorder them. Click an icon to hide or show it. Apps are reordered by dragging them on the home screen.", [arrange]));
    } else {
      body.appendChild(card("Dial", "Dock settings apply to desktop and phone. Icon size 100% matches the home screen icon size.", [
        dialSlider("Button size", "button", 70, 150, 5, "%"),
        dialSlider("Icon size", "icon", 50, 150, 5, "%"),
        dialSlider("App rings", "rows", 1, 3, 1, ""),
        dialSlider("Apps per ring", "perRing", 2, 16, 1, ""),
        el("details", { class: "studio-fine" }, [el("summary", { text: "Fine-tune" }),   // kit 2.25: set once, so folded
          dialSlider("Ring spacing", "gap", 70, 160, 5, "%"),
          dialSlider("Button spacing", "inner", 60, 250, 5, "%"),
          dialSlider("Button left / right", "bx", -45, 45, 1, "%"),
          dialSlider("Button height", "by", 0, 60, 1, "%")]),
        dialSelect("Names", "labels", [["center", "Name bubble"], ["all", "Under every icon"], ["none", "None"]]),
        dialSelect("Home screen apps", "home", [["hide", "Hidden"], ["show", "Shown"]]),
        line("Search button", toggle(c.search, "Search button", function (on) { c.search = on; dialChanged(); persist(on ? "Search button shown." : "Search button hidden. Ctrl+K still opens search."); })),
        line("Vibrate when turning", toggle(c.haptics, "Vibrate when turning (phones)", function (on) { c.haptics = on; persist("Saved."); }))
      ]));
      body.appendChild(greetCard());
      var sortSel = el("select", { class: "studio-select", "aria-label": "Order" }, [el("option", { value: "mine", text: "Custom" }), el("option", { value: "az", text: "A to Z" })]);
      sortSel.value = c.sort;
      sortSel.addEventListener("change", function () { c.sort = sortSel.value; dialChanged(); persist("Order saved."); paintArrange(); });
      body.appendChild(card("Arrange", "Drag icons to reorder them. Click an icon to hide or show it. The inner ring holds the dock buttons; apps fill the rings around it.", [line("Order", sortSel), arrange]));
    }
    var arrApps = null;
    function paintArrange() {
      var go = function (apps) { arrApps = apps; arrangeEditor(arrange, mode, apps, function (msg) { dialChanged(); dialApps = apps; dialAppsAt = Date.now(); persist(msg); paintArrange(); }); };
      if (arrApps) go(arrApps); else dialLoadApps().then(go);       // apps once; afterwards the preview updates in place
    }
    paintArrange();

    var restoreDev = el("button", { type: "button", class: "studio-btn", disabled: v.on ? null : "disabled", text: "Restore " + dv.title.toLowerCase() + " layout",
      onclick: function () {
        L[dk] = normDevice({}); applyLayout(); say(status, "Saving...");
        save().then(function () { openStudio("layout"); say(document.querySelector(".studio-status"), dv.title + " layout restored to Umbrel's default."); })
          .catch(function (err) { say(status, "Could not save: " + err.message, true); });
      } });
    var restoreAll = el("button", { type: "button", class: "studio-btn", disabled: anyOn ? null : "disabled", text: "Restore all layout settings",
      onclick: function () {
        var keepSnappy = L.snappy, keepLite = L.lite, keepLogo = L.logoImg;
        config.layout = normLayout({ snappy: keepSnappy, lite: keepLite, logoImg: keepLogo }); config.dial = normDial({ style: c.style });
        dialChanged(); say(status, "Saving...");
        save().then(function () { openStudio("layout"); say(document.querySelector(".studio-status"), "Layout restored to Umbrel's default."); })
          .catch(function (err) { say(status, "Could not save: " + err.message, true); });
      } });
    body.appendChild(el("div", { class: "studio-actions studio-gap" }, [restoreDev, restoreAll]));
    // icons (kit 2.18.3): under the preview, in Layout
    var ic = el("div", { class: "studio-part studio-part-head", "data-part": "icons" });
    body.appendChild(ic);
    renderIcons(ic, status);
  }

  // the Arrange preview (kit 2.18.2): a scaled copy of the real screen: the wallpaper, then the dial (Dock style)
  // or the home screen and Umbrel's dock (Menu style), drawn with the same sizes and the dial's own parts. Icons
  // move smoothly when something changes. Drag an icon onto another to move it there; click to hide or show it
  // (Settings always shows). Hidden icons, and apps further round a turning outer ring, sit underneath.
  function arrangeEditor(box, mode, apps, done) {
    var L = config.layout, c = config.dial, dk = layoutDevice || "computer", v = L[dk];
    var all = dialEverything(apps), st = box._st;
    if (!st || st.mode !== mode || st.dk !== dk) {
      box.textContent = "";
      st = box._st = { mode: mode, dk: dk, nodes: {} };
      st.screen = el("div", { class: "studio-arr-screen" });
      st.real = el("div", { class: "studio-arr-real" });
      st.wall = el("img", { class: "studio-arr-wall", alt: "", draggable: "false" });
      st.real.appendChild(st.wall);
      st.screen.appendChild(st.real);
      st.more = el("div");
      st.tray = el("div", { class: "studio-arr-tray" });
      box.appendChild(st.screen); box.appendChild(st.tray);
    }
    // kit 2.18.12: the preview only takes taps and drags after a tap inside it (gold outline), so swiping over it
    // still scrolls the window. A tap outside, Esc or the phone's back button gives it up again.
    if (!box._gated) {
      box._gated = true;
      box.classList.add("studio-arrange");
      var on = function () { return box.classList.contains("is-active"); };
      var off = function () { if (!on()) return; box.classList.remove("is-active"); if (!document.querySelector(".studio-scrollbox.is-active")) backDrop("box"); };
      box.addEventListener("pointerdown", function (e) { if (!on()) e.stopPropagation(); }, true);
      box.addEventListener("click", function (e) {
        if (on()) return;
        e.stopPropagation(); e.preventDefault();
        box.classList.add("is-active");
        backPush("box", function () { [].forEach.call(document.querySelectorAll(".studio-scrollbox.is-active, .studio-arrange.is-active"), function (b) { b.classList.remove("is-active"); }); });
      }, true);
      box._off = off;
      if (!arrangeEditor.docHooks) {        // one pair of page listeners for whichever preview is showing
        arrangeEditor.docHooks = true;
        document.addEventListener("click", function (e) { var b = document.querySelector(".studio-arrange.is-active"); if (b && b._off && !b.contains(e.target)) b._off(); }, true);
        document.addEventListener("keydown", function (e) { var b = document.querySelector(".studio-arrange.is-active"); if (e.key === "Escape" && b && b._off) { b._off(); e.stopPropagation(); } }, true);
      }
    }
    st.done = done;
    var here = (innerWidth <= PHONE_MAX ? "phone" : "computer") === dk;
    var VW = here ? innerWidth : (dk === "phone" ? 390 : 1440), VH = here ? innerHeight : (dk === "phone" ? 844 : 900);
    var big = VW >= 768, iconPx = (big ? 64 : 48) * (v.on ? v.icon / 100 : 1);
    var wi = [].slice.call(document.querySelectorAll("img.fixed.inset-0.pointer-events-none")).filter(function (x) { return x.classList.contains("opacity-100") && x.currentSrc; }).pop();
    if (wi && st.wall.getAttribute("data-src") !== wi.currentSrc) { srcDesc.set.call(st.wall, wi.currentSrc); st.wall.setAttribute("data-src", wi.currentSrc); }
    var real = st.real, seen = {}, x0 = 0, y0 = 0, Wr = VW, Hr = VH, k;
    var round = config.iconShape === "round";
    st.screen.classList.toggle("is-round", round);

    function item(it, parent) {
      var n = st.nodes[it.key];
      if (!n) {
        n = el("button", { type: "button", class: "studio-dial-app studio-arr-item" + (it.base ? " is-base" : ""), "data-key": it.key, "aria-label": it.name });
        var im = el("img", { alt: "", draggable: "false" }); origSetAttr.call(im, "src", dialIconOf(it)); n.appendChild(im);
        n.appendChild(el("span", { class: "studio-arr-label" }));
        n._it = it; drag(n);
        st.nodes[it.key] = n;
      }
      n._it = it;
      n.classList.toggle("is-off", !!it.hidden);
      n.setAttribute("data-studio-tip", it.name + (it.hidden ? " (hidden): click to show" : it.base && it.id === "settings" ? "" : ": click to hide, drag to move"));
      n.querySelector(".studio-arr-label").textContent = it.name;
      if (n.parentNode !== parent) parent.appendChild(n);
      seen[it.key] = 1;
      return n;
    }
    function place(n, x, y, size, label) {
      n.style.left = Math.round(x) + "px"; n.style.top = Math.round(y) + "px";
      n.style.width = n.style.height = Math.round(size) + "px";
      n.classList.toggle("has-label", !!label);
    }
    function small(n) { n.style.left = n.style.top = ""; n.style.width = n.style.height = ""; n.classList.remove("has-label"); }

    var vis = all.filter(function (it) { return !it.hidden; });
    var extra = [];
    if (mode === "dock") {
      var nb = vis.filter(function (it) { return it.base; }), na = vis.filter(function (it) { return !it.base; });
      var btn = Math.round(62 * c.button / 100), cy = VH - (big ? 12 : 10) - btn / 2, cx = VW / 2;
      var g = dialRings(c, iconPx * c.icon / 100, nb.length, na.length, Math.min(VW / 2 - 8, cy - 16), btn);
      var R = g.R, s = Math.round(g.s), ext = VH - cy;
      Wr = Math.min(VW, 2 * R + 160); Hr = Math.min(VH, R + ext + 36); x0 = cx - Wr / 2; y0 = VH - Hr;
      if (!st.root) {
        st.root = el("div", { class: "studio-arr-root" });
        st.disc = el("div", { class: "studio-dial-disc" }); dialGlass(st.disc); st.root.appendChild(st.disc);
        st.seps = el("div", { class: "studio-arr-seps" }); st.root.appendChild(st.seps);
        st.pill = el("div", { class: "studio-dial-name is-pill studio-arr-pill2" }); st.root.appendChild(st.pill);
        st.btn = el("div", { class: "studio-arr-dockbtn" }); dialGlass(st.btn);
        st.btnImg = el("img", { alt: "", class: "studio-dial-btn-icon" }); st.btn.appendChild(st.btnImg);
        real.appendChild(st.root); real.appendChild(st.btn);
      }
      var rs = st.root.style;
      rs.left = Math.round(cx - R - x0) + "px"; rs.top = Math.round(cy - R - y0) + "px"; rs.width = 2 * R + "px"; rs.height = Math.round(R + ext) + "px";
      var h = Math.round(g.hole);
      st.disc.style.webkitMask = st.disc.style.mask = "radial-gradient(circle at 50% " + R + "px, transparent " + h + "px, #000 " + (h + 1) + "px, #000 " + (R - 1) + "px, transparent " + R + "px)";
      st.seps.textContent = "";
      g.rings.slice(0, -1).map(function (ring) { return Math.round(ring.r + g.band / 2); }).concat([R - 1]).forEach(function (rr, i, arr) {
        st.seps.appendChild(el("div", { class: "studio-dial-sep" + (i === arr.length - 1 ? " is-outer" : ""), style: "width:" + 2 * rr + "px;height:" + 2 * rr + "px;left:" + (R - rr) + "px;top:" + (R - rr) + "px" }));
      });
      var at = 0, centre = null, best = 9;
      g.rings.forEach(function (ring) {
        var list = ring.base ? nb : na.slice(at, at + ring.m);
        if (!ring.base) at += ring.m;
        var m = list.length, nl = Math.ceil(m / 2), step = ring.step;
        list.forEach(function (it, i) {
          if (ring.scroll && i >= ring.n) { extra.push(it); return; }
          var th = ring.scroll ? (i + 0.5) * step
            : ring.gap ? (i < nl ? Math.PI / 2 - ring.gap - (nl - 1 - i + 0.5) * step : Math.PI / 2 + ring.gap + (i - nl + 0.5) * step)
            : Math.PI / 2 - ((m - 1) / 2 - i) * step;
          if (!it.base && Math.abs(th - Math.PI / 2) < best) { best = Math.abs(th - Math.PI / 2); centre = it; }
          place(item(it, st.root), R - ring.r * Math.cos(th) - s / 2, R - ring.r * Math.sin(th) - s / 2, s, c.labels === "all");
        });
      });
      if (g.pill && g.rings[0] && g.rings[0].base) {
        var ps = st.pill.style;
        st.pill.hidden = false; st.pill.textContent = centre ? centre.name : "";
        ps.width = g.pill.w + "px"; ps.height = g.pill.h + "px"; ps.lineHeight = g.pill.h + "px"; ps.maxWidth = "none";
        ps.bottom = Math.round(ext + g.rings[0].r - g.pill.h / 2) + "px";
      } else st.pill.hidden = true;
      var bs = st.btn.style;
      bs.left = Math.round(cx - btn / 2 - x0) + "px"; bs.top = Math.round(cy - btn / 2 - y0) + "px"; bs.width = bs.height = btn + "px";
      if (st.btnImg.getAttribute("data-src") !== dialIcon()) { srcDesc.set.call(st.btnImg, dialIcon()); st.btnImg.setAttribute("data-src", dialIcon()); }
    } else {
      // Menu: the home screen as Umbrel lays it out, and its dock
      if (!st.home) {
        st.home = el("div", { class: "studio-arr-home" });
        st.greet = el("div", { class: "studio-arr-greet" });
        st.dockBar = el("div", { class: "studio-arr-dockbar" }); dialGlass(st.dockBar);
        real.appendChild(st.home); real.appendChild(st.greet); real.appendChild(st.dockBar);
      }
      var sp = v.on ? v.spacing / 100 : 1, labels = !v.on || v.labels !== false;
      var tileW = big ? 112 * Math.max(0.6, (iconPx / 64)) * (0.55 + 0.45 * sp) : 88 * (0.6 + 0.4 * sp), tileH = iconPx + (labels ? (big ? 46 : 38) : 24) * (0.7 + 0.3 * sp);
      var appsV = all.filter(function (it) { return !it.base && !it.hidden; });
      var cols = Math.max(1, Math.min(appsV.length || 1, Math.floor((VW * (big ? 0.78 : 0.92)) / tileW), big ? 8 : 4));
      var gw = cols * tileW, gx = (VW - gw) / 2, gy = VH * (big ? 0.34 : 0.3);
      appsV.forEach(function (it, i) {
        var r = Math.floor(i / cols), col = i % cols;
        place(item(it, st.home), gx + col * tileW + (tileW - iconPx) / 2, gy + r * tileH, iconPx, labels);
      });
      // greeting and logo
      st.greet.textContent = "";
      var logoMode = v.on ? v.logoMode : "umbrel", gt = v.on ? v.greeting : "umbrel";
      if (logoMode === "custom" && L.logoImg) { var li = el("img", { alt: "", class: "studio-arr-logo" }); srcDesc.set.call(li, L.logoImg.url); st.greet.appendChild(li); }
      else if (logoMode !== "hidden") {
        var svg = document.querySelector("div:has(> h1.text-19) > svg");
        st.greet.appendChild(svg ? svg.cloneNode(true) : el("span", { class: "studio-arr-logo-ph" }));
      }
      var h1 = document.querySelector("h1.text-19");
      if (gt !== "hidden") st.greet.appendChild(el("div", { class: "studio-arr-hello", text: gt === "custom" ? v.greetingText || "" : (h1 && h1.textContent) || "Good evening." }));
      var gpp = greetPos(v, dk, "menu");
      st.greet.style.top = Math.round(VH * (big ? 0.06 : 0.07) + Math.max(0, VH - (dk === "phone" ? 200 : 240)) * gpp.y / 100) + "px";
      st.greet.style.scale = String(gpp.s / 100);
      st.greet.classList.toggle("is-big", big);
      // the dock
      var dz = 50 * (v.on ? v.dock / 100 : 1), gap = 12 * (v.on ? v.dock / 100 : 1), pad = 12 * (v.on ? v.dock / 100 : 1);
      var dockItems = vis.filter(function (it) { return it.base; });
      var dw = dockItems.length * dz + Math.max(0, dockItems.length - 1) * gap + 2 * pad, dh = dz + 2 * pad;
      var dxx = (VW - dw) / 2, dyy = VH - dh - (big ? 10 : 8);
      var db = st.dockBar.style;
      db.left = Math.round(dxx) + "px"; db.top = Math.round(dyy) + "px"; db.width = Math.round(dw) + "px"; db.height = Math.round(dh) + "px";
      db.borderRadius = Math.round(dh * 0.36) + "px";
      dockItems.forEach(function (it, i) { place(item(it, real), dxx + pad + i * (dz + gap), dyy + pad, dz, false); });
    }
    // one line under the preview: hidden icons (faded), then apps further round a turning outer ring. Drag them up
    // to show them; drag an icon down here to hide it.
    st.more.hidden = true;
    var hidden = all.filter(function (it) { return it.hidden; });
    if (!st.trayLabel) { st.trayLabel = el("span", { class: "studio-sub studio-arr-tray-label", text: "Not shown" }); }
    if (st.trayLabel.parentNode !== st.tray) st.tray.insertBefore(st.trayLabel, st.tray.firstChild);
    var trayList = hidden.concat(extra);
    trayList.forEach(function (it) { var n = item(it, st.tray); small(n); st.tray.appendChild(n); n.classList.toggle("is-further", !it.hidden); });
    st.tray.classList.toggle("is-empty", !trayList.length);
    st.trayLabel.textContent = trayList.length ? "Not shown" : "Not shown \u2014 drag an icon here to hide it";
    Object.keys(st.nodes).forEach(function (key) { if (!seen[key]) { var n = st.nodes[key]; if (n.parentNode) n.remove(); } });
    k = Math.min(1, ((box.clientWidth || 560) - 2) / Wr);
    // kit 2.18.12: drawn before the window had its width (or the width changed): draw again at the right scale
    if (!box._ro && window.ResizeObserver) {
      box._ro = new ResizeObserver(function () { var w = box.clientWidth; if (w && w !== box._w && box.isConnected && box._st) { box._w = w; arrangeEditor(box, box._args[0], box._args[1], box._st.done); } });
      box._ro.observe(box);
    }
    box._w = box.clientWidth; box._args = [mode, apps];
    st.k = k;
    real.style.width = Wr + "px"; real.style.height = Hr + "px"; real.style.transform = "scale(" + k + ")";
    st.screen.style.width = Math.round(Wr * k) + "px"; st.screen.style.height = Math.round(Hr * k) + "px";
    var ws = st.wall.style;
    ws.left = Math.round(-x0) + "px"; ws.top = Math.round(-y0) + "px"; ws.width = VW + "px"; ws.height = VH + "px";

    function setHidden(it, on) {
      if (on && it.base && it.id === "settings") return false;
      var arr = it.base ? L.hiddenDock : L.hiddenApps, j = arr.indexOf(it.id);
      if (on && j < 0) arr.push(it.id);
      if (!on && j >= 0) arr.splice(j, 1);
      return true;
    }
    function toggleHide(it) {
      if (!setHidden(it, !it.hidden)) return;
      st.done(it.name + (it.hidden ? " shown." : " hidden."));
    }
    function order(it, target) {
      var cur = dialEverything(apps), from = -1, to = -1;
      cur.forEach(function (x, i) { if (x.key === it.key) from = i; if (x.key === target.key) to = i; });
      if (from < 0 || to < 0) return;
      var o = cur.slice(), moved = o.splice(from, 1)[0];
      o.splice(o.indexOf(cur[to]) + (from < to ? 1 : 0), 0, moved);
      dialSetOrder(o);
    }
    function drop(it, target, x, y) {
      var inside = function (elx) { if (!elx) return false; var r = elx.getBoundingClientRect(); return x >= r.left && x <= r.right && y >= r.top && y <= r.bottom; };
      var toTray = inside(st.tray), toScreen = inside(st.screen);
      if (target && !target._it.hidden && !target.closest(".studio-arr-tray")) {        // onto a shown icon: show it there
        if (it.hidden) setHidden(it, false);
        order(it, target._it); st.done(it.hidden ? it.name + " shown." : "Order saved."); return;
      }
      if (toTray && !it.hidden) {
        if (!setHidden(it, true)) { say(document.querySelector(".studio-status"), "Settings is always shown.", true); return; }
        st.done(it.name + " hidden."); return;
      }
      if (toScreen && it.hidden) { setHidden(it, false); st.done(it.name + " shown."); return; }
      if (target) { order(it, target._it); st.done("Order saved."); }
    }
    function drag(n) {
      n.addEventListener("pointerdown", function (e) {
        if (e.button !== 0) return;
        var it = n._it, sx = e.clientX, sy = e.clientY, moving = false, target = null, sc = n.closest(".studio-arr-real") ? st.k : 1;
        try { n.setPointerCapture(e.pointerId); } catch (er) {}
        var lastX = sx, lastY = sy;
        function mv(ev) {
          var dx = ev.clientX - sx, dy = ev.clientY - sy;
          lastX = ev.clientX; lastY = ev.clientY;
          if (!moving && Math.abs(dx) + Math.abs(dy) < 6) return;
          moving = true; n.classList.add("is-dragging");
          st.tray.classList.toggle("is-drop", !it.hidden && (function () { var r = st.tray.getBoundingClientRect(); return ev.clientX >= r.left && ev.clientX <= r.right && ev.clientY >= r.top && ev.clientY <= r.bottom; })());
          n.style.translate = (dx / sc) + "px " + (dy / sc) + "px";
          var bestN = null, bd = 1e9;
          box.querySelectorAll(".studio-arr-item").forEach(function (m) {
            if (m === n || m._it.base !== it.base || m.closest(".studio-arr-tray")) return;
            var r = m.getBoundingClientRect(), d = Math.hypot(r.left + r.width / 2 - ev.clientX, r.top + r.height / 2 - ev.clientY);
            if (d < bd && d < Math.max(24, r.width * 0.9)) { bd = d; bestN = m; }
          });
          if (target !== bestN) { if (target) target.classList.remove("is-target"); target = bestN; if (target) target.classList.add("is-target"); }
        }
        function up() {
          n.removeEventListener("pointermove", mv); n.removeEventListener("pointerup", up); n.removeEventListener("pointercancel", up);
          if (!moving) return toggleHide(n._it);
          n.classList.remove("is-dragging"); n.style.translate = ""; st.tray.classList.remove("is-drop");
          if (target) target.classList.remove("is-target");
          drop(n._it, target, lastX, lastY);
        }
        n.addEventListener("pointermove", mv); n.addEventListener("pointerup", up); n.addEventListener("pointercancel", up);
      });
    }
  }

  // ---- Backup tab
  var MEDIA_TYPES = { ".jpg": "image/jpeg", ".jpeg": "image/jpeg", ".png": "image/png", ".webp": "image/webp", ".gif": "image/gif", ".avif": "image/avif", ".svg": "image/svg+xml" };
  var UNDO_KEY = "umbrel-studio-undo";
  function usedMedia(c) {
    // every picture the settings point to: wallpapers, icons, and icons inside saved themes
    var names = {};
    c.wallpaper.images.forEach(function (i) { names[i.name] = 1; if (i.small) names[nameOf(i.small)] = 1; if (i.blur) names[nameOf(i.blur)] = 1;
      (i.fit ? i.fit.v : []).forEach(function (v) { names[nameOf(v[0])] = 1; }); });
    Object.keys(c.icons).forEach(function (k) { names[c.icons[k].name] = 1; });
    c.themes.forEach(function (t) { Object.keys(t.data.icons).forEach(function (k) { names[t.data.icons[k].name] = 1; }); });
    if (c.layout && c.layout.logoImg) names[c.layout.logoImg.name] = 1;
    return Object.keys(names).filter(function (n) { return /^[a-f0-9]{20}\.[a-z]{3,4}$/.test(n); });
  }
  function toBase64(blob) {
    return new Promise(function (resolve, reject) {
      var r = new FileReader();
      r.onload = function () { resolve(String(r.result).split(",")[1] || ""); };
      r.onerror = function () { reject(new Error("could not read a picture")); };
      r.readAsDataURL(blob);
    });
  }
  function fromBase64(b64, type) {
    var bin = atob(b64), bytes = new Uint8Array(bin.length);
    for (var i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
    return new Blob([bytes], { type: type });
  }
  function fmtSize(n) { return n > 1048576 ? (n / 1048576).toFixed(1) + " MB" : Math.max(1, Math.round(n / 1024)) + " KB"; }
  function stamp(d) { function z(x) { return (x < 10 ? "0" : "") + x; } return d.getFullYear() + "-" + z(d.getMonth() + 1) + "-" + z(d.getDate()) + "-" + z(d.getHours()) + z(d.getMinutes()); }
  function readBackup(file) {
    return new Promise(function (resolve, reject) {
      if (file.size > 400 * 1024 * 1024) return reject(new Error("that file is too big to be a Studio backup"));
      var r = new FileReader();
      r.onload = function () {
        var j;
        try { j = JSON.parse(r.result); } catch (e) { return reject(new Error("that file is not a Studio backup")); }
        if (!j || j.kind !== "umbrel-studio-backup" || !j.config || typeof j.config !== "object") return reject(new Error("that file is not a Studio backup"));
        j.config = normalize(j.config);
        j.media = (j.media && typeof j.media === "object") ? j.media : {};
        resolve(j);
      };
      r.onerror = function () { reject(new Error("could not read the file")); };
      r.readAsText(file);
    });
  }
  function loadBackup(b, status) {
    var names = Object.keys(b.media).filter(function (n) { return /^[a-f0-9]{20}\.[a-z]{3,4}$/.test(n) && MEDIA_TYPES[n.slice(n.lastIndexOf("."))]; });
    var renamed = {}, done = 0, chain = Promise.resolve();
    // keep a copy of the current settings in this browser, so "Undo" can bring them back
    try { localStorage.setItem(UNDO_KEY, JSON.stringify({ at: Date.now(), config: config })); } catch (e) {}
    say(status, "Uploading " + names.length + " picture(s)...");
    names.forEach(function (n) {
      chain = chain.then(function () {
        var type = MEDIA_TYPES[n.slice(n.lastIndexOf("."))];
        return api("POST", "/images?kind=restore", fromBase64(b.media[n], type), type).then(function (res) {
          if (res.name !== n) renamed[n] = res;  // same picture always gets the same name, but be safe
          done++; say(status, "Uploaded " + done + " of " + names.length + " picture(s)...");
        });
      });
    });
    return chain.then(function () {
      var c = b.config;
      if (Object.keys(renamed).length) {
        var fix = function (o) { if (o && renamed[o.name]) { o.url = renamed[o.name].url; o.name = renamed[o.name].name; } };
        c.wallpaper.images.forEach(fix);
        if (renamed[c.wallpaper.current]) c.wallpaper.current = renamed[c.wallpaper.current].name;
        Object.keys(c.icons).forEach(function (k) { fix(c.icons[k]); });
        c.themes.forEach(function (t) { Object.keys(t.data.icons).forEach(function (k) { fix(t.data.icons[k]); }); if (renamed[t.data.wallpaper.current]) t.data.wallpaper.current = renamed[t.data.wallpaper.current].name; });
      }
      config = normalize(c);
      return save();
    });
  }
  function resetEverything() {
    // back to Umbrel's own look everywhere; uploads and saved themes stay, so nothing is lost
    try { localStorage.setItem(UNDO_KEY, JSON.stringify({ at: Date.now(), config: config })); } catch (e) {}
    config.wallpaper.managed = false; config.wallpaper.rotate = 0;
    config.appearance = normLook({});
    config.icons = {};
    config.layout = normLayout({});
    config.schedule.on = false;
    return save();
  }
  // kit 2.23: the "Harrbor backups" window, in Umbrel's Storage Manager pattern: a mode-style choice at the top
  // (Studio backups / Restore points / New server, the chosen card in teal), a donut of the server's disk with the
  // space the backups take, and below it the chosen part. The parts are the same ones as in Harrbor classic.
  // kit 2.25: the Harrbor backups window is one thing: the off-site backup, then what's needed to rebuild on a new
  // server. Restore points live in All updates (Saved versions); your look's file, Undo and Restore everything in
  // Appearance > Your look. Harrbor classic still shows every part.
  var bkMode = "offsite";
  function pickZones(src, dest, zones) {
    [].slice.call(src.querySelectorAll("[data-zone]")).forEach(function (n) {
      if (zones.indexOf(n.getAttribute("data-zone")) >= 0 && !n.parentNode.closest("[data-zone]")) dest.appendChild(n);
    });
  }
  function renderBackup(body, status) {
    if (!(panelMode && panelMode.row === "offsite")) return renderBackupAll(body, status);
    var op = el("div", { class: "studio-bk-part" });
    body.appendChild(op);
    renderOffsite(op, status);
    var all = el("div", {});
    renderBackupAll(all, status);
    var rb = el("div", { class: "studio-bk-rebuild" });
    pickZones(all, rb, ["rebuild"]);
    body.appendChild(rb);
  }
  // Appearance > Your look: the whole look as one file (export / import), Undo, Restore everything
  function renderLookFile(body, status) {
    body.appendChild(el("div", { class: "studio-section-head" }, [el("div", {}, [el("div", { class: "studio-h", text: "Your look" }),
      el("div", { class: "studio-sub", text: "Your whole look in one file: settings, themes, wallpapers and icons. Use it to move the look to another server. The server also keeps a copy every day." })])]));
    var all = el("div", {});
    renderBackupAll(all, status);
    pickZones(all, body, ["export", "import", "preview", "undo", "reset"]);
    var ex = body.querySelector('[data-zone="export"]'), im = body.querySelector('[data-zone="import"]');
    if (ex) {
      var lb = ex.querySelector(".studio-label"); if (lb) lb.textContent = "Export look";
      var sb = ex.querySelector(".studio-sub"); if (sb) sb.textContent = sb.textContent.replace(/ A backup is also created daily when settings change\./, "");
      [].forEach.call(ex.querySelectorAll("button"), function (b) {
        if (b.textContent === "Save to server") b.remove(); else if (b.textContent === "Download backup") b.textContent = "Export";
      });
    }
    if (im) {
      var lb2 = im.querySelector(".studio-label"); if (lb2) lb2.textContent = "Import look";
      var sb2 = im.querySelector(".studio-sub"); if (sb2) sb2.textContent = "A look file (.json) from this server or another one. Its contents are shown before anything changes, and your current look is saved first.";
      var pk = im.querySelector("label.studio-btn"); if (pk && pk.firstChild && pk.firstChild.nodeType === 3) pk.firstChild.textContent = "Choose file";
    }
  }
  // kit 2.24: Off-site, the whole server to Hetzner Object Storage (lib/offsite.py with restic). Connect once (the keys
  // and the backup password go to the server only), then a version every night; versions restore into Files.
  var osState = menuCacheGet("offsite", null), osAt = 0, osPoll = 0, osView = "", osExpect = 0;
  function fmtBytes(n) { n = n || 0; return n >= 1e9 ? (n / 1073741824).toFixed(1) + " GB" : n >= 1048576 ? (n / 1048576).toFixed(1) + " MB" : Math.max(0, Math.round(n / 1024)) + " KB"; }
  function osLoad() {
    return api("GET", "/offsite").then(function (j) {
      osState = j; osAt = Date.now(); menuCacheSet("offsite", j); return j;
    });
  }
  function osRepaint() { if (panel && panelMode && panelMode.row === "offsite") openStudio(); }
  function openBackups(mode, view) { osView = view || ""; openNative("offsite"); }
  function renderOffsite(body, status) {
    var offN = offlineNoteEl(); if (offN) body.appendChild(offN);
    if (!osState) {
      osLoad().then(osRepaint, function (e) { osState = { error: e.message || "could not load" }; osRepaint(); });
      body.appendChild(el("div", { class: "studio-sub", text: "Loading..." })); return;
    }
    if (studioOnline && Date.now() - osAt > 3000) {   // shown from what's known, refreshed behind (drawn again only if it changed)
      var was = JSON.stringify(osState);
      osLoad().then(function (j) { if (JSON.stringify(j) !== was) osRepaint(); }, function () {});
    }
    var S = osState, WH = S.kind === "storagebox" ? "Storage Box" : "bucket";
    if (S.error && S.connected === undefined) {
      body.appendChild(el("div", { class: "studio-grp" }, [grpRow("Could not load off-site backups", S.error, umPill("Try again", function () { osState = null; osRepaint(); }))]));
      return;
    }
    if (!S.connected) return osSetupForm(body, status);
    var running = S.running, pr = S.progress || {}, failed = S.error && (!S.last_ok || (S.last_fail || "") > S.last_ok);
    var line = running ? (pr.step === "databases" ? "Saving the databases..." : pr.step === "tidy" ? "Tidying old versions..." : "Uploading... " + (pr.percent || 0) + "%") :
      failed ? "Last backup failed" : S.last_ok ? "Last backup " + fmtWhen(S.last_ok) + (S.last_added != null ? " · " + fmtBytes(S.last_added) + " new" : "") : "No backup yet";
    body.appendChild(el("div", { class: "studio-grp studio-upd-top" }, [el("div", { class: "studio-grow" }, [
      el("span", { class: "studio-upd-top-icon", html: '<svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M7 18a5 5 0 0 1-.5-9.97A7 7 0 0 1 20 10a4 4 0 0 1-1 7.87"/><path d="M12 12v9"/><path d="m8.5 15.5 3.5-3.5 3.5 3.5"/></svg>' }),
      el("div", { class: "studio-grow-text" }, [el("div", { class: "studio-upd-top-title", text: S.kind === "storagebox" ? "Hetzner Storage Box · " + S.host : S.local ? "Off-site backup (test folder)" : "Hetzner · " + S.bucket }),
        el("div", { class: "studio-grow-sub" }, [updDot(running ? "busy" : failed ? "bad" : S.last_ok ? "ok" : "unknown"), " " + line])]),
      el("button", { type: "button", class: "studio-btn studio-btn-sm", text: running ? "Backing up..." : "Back up now", disabled: running ? "disabled" : null,
        onclick: function () { api("POST", "/offsite/run", "{}", "application/json").then(function () { osExpect = Date.now() + 20000; say(status, "Backup started. It runs on the server; you can close this window."); setTimeout(function () { osLoad().then(osRepaint); }, 1500); },
          function (e) { say(status, e.message, true); }); } })])]));
    if (running && pr.step === "upload") body.appendChild(el("div", { class: "studio-osbar" }, [el("span", { style: "width:" + Math.max(2, pr.percent || 0) + "%" })]));
    if (failed) body.appendChild(el("div", { class: "studio-sub studio-os-err", text: S.error + " Your older versions are safe." }));
    body.appendChild(el("div", { class: "studio-sub studio-upd-every", text: "A new version every night at 03:17 (server time). Only changes are uploaded, encrypted with your backup password before they leave the server." }));
    clearTimeout(osPoll);
    if (running || Date.now() < osExpect) osPoll = setTimeout(function () { osLoad().then(osRepaint); }, running ? 4000 : 2000);
    // versions: a timeline
    var vs = S.versions || [];
    body.appendChild(el("div", { class: "studio-label studio-grp-label", text: "Versions" }));
    body.appendChild(el("div", { class: "studio-grp studio-os-versions" }, vs.length ? vs.slice(0, 40).map(function (v, i) {
      return grpRow(osDay(v.time), (v.files != null ? v.files.toLocaleString() + " files" : "") + (v.added != null ? " · " + fmtBytes(v.added) + " new" : "") + (i === 0 ? " · newest" : ""),
        el("span", { class: "studio-grow-val", text: "Restore" }), function () { osRestoreWin(v, status); });
    }) : [grpRow("No versions yet", "The first one is made tonight, or now with Back up now.")]));
    // the details
    body.appendChild(el("div", { class: "studio-label studio-grp-label", text: "Details" }));
    body.appendChild(el("div", { class: "studio-grp" }, [
      grpRow("Saved", (S.parts || []).join(", ") + ". Databases are saved consistently first."),
      grpRow("Kept", S.keep || "7 daily, 4 weekly, 6 monthly"),
      grpRow("In the " + WH, fmtBytes(S.size || 0), null),
      grpRow("Checked", S.checked ? (S.check_ok ? "Read back and verified " : "Check FAILED ") + fmtWhen(S.checked) : "Once a month, part of the data is read back to prove it can be restored."),
      grpRow("Last run", el("span", { text: S.last_secs ? "took " + Math.round(S.last_secs / 60) + " min" : "–" }), null, S.log ? function () { smallWindow("Last backup", "What the last run did.", el("pre", { class: "studio-oslog", text: S.log })); } : null),
      grpRow("Disconnect", "The " + WH + " and its versions stay. Connect again with the same password, here or on a new server.", null, function () {
        if (!confirm("Disconnect the off-site backup? Nightly backups stop; the versions stay in your " + WH + ".")) return;
        api("POST", "/offsite/forget", "{}", "application/json").then(function () { osState = null; say(status, "Disconnected. Your versions are still in the " + WH + "."); osRepaint(); }, function (e) { say(status, e.message, true); });
      })]));
    if (osView === "restore" && vs.length) { osView = ""; setTimeout(function () { body.querySelector(".studio-os-versions .studio-grow.is-link") && body.querySelector(".studio-os-versions .studio-grow.is-link").scrollIntoView({ block: "center" }); }, 50); }
  }
  function osDay(t) {
    var d = new Date(t), now = new Date(), p2 = function (n) { return (n < 10 ? "0" : "") + n; };
    var days = Math.round((new Date(now.getFullYear(), now.getMonth(), now.getDate()) - new Date(d.getFullYear(), d.getMonth(), d.getDate())) / 86400000);
    var clock = p2(d.getHours()) + ":" + p2(d.getMinutes());
    return (days === 0 ? "Today" : days === 1 ? "Yesterday" : days < 7 ? ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"][d.getDay()] :
      d.getDate() + " " + MONTHS[d.getMonth()] + (d.getFullYear() !== now.getFullYear() ? " " + d.getFullYear() : "")) + " " + clock;
  }
  function osField(label, input, hint) {
    return el("label", { class: "studio-grow studio-osfield" }, [el("div", { class: "studio-grow-text" }, [el("div", { class: "studio-grow-title", text: label }),
      hint ? el("div", { class: "studio-grow-sub", text: hint }) : null]), input]);
  }
  // kit 2.30: two kinds of Hetzner storage. Storage Box (SFTP, flat price): its password is used once to put the server's
  // own key on the box, and is not saved. Object Storage (S3): endpoint, bucket and keys, as before.
  var osKind = "storagebox";
  function osSetupForm(body, status) {
    var inp = function (name, type, ph) { return el("input", { class: "studio-text studio-osinput", name: name, type: type || "text", placeholder: ph || "", autocomplete: type === "password" ? "new-password" : "off", spellcheck: "false" }); };
    var ep = inp("endpoint", "text", "fsn1.your-objectstorage.com"), bu = inp("bucket", "text", "harrbor-backup"), ak = inp("key", "text", "Access key"),
      sk = inp("secret", "password", "Secret key"), pw = inp("password", "password", "At least 12 characters"), pw2 = inp("password2", "password", "The same again");
    var bh = inp("host", "text", "u123456.your-storagebox.de"), bus = inp("user", "text", "u123456"), bpw = inp("box_password", "password", "The Storage Box's password");
    var saved = el("input", { type: "checkbox", class: "studio-oscheck" });
    var box = osKind === "storagebox", WH = box ? "Storage Box" : "bucket";
    body.appendChild(el("div", { class: "studio-sub studio-os-intro", text: "Every night the whole server is saved to your Hetzner " + WH + ": photos, files, every app's data and databases, " +
      "Umbrel's and Studio's settings. Only changes are uploaded, and everything is encrypted on the server first." }));
    var seg = el("div", { class: "studio-seg studio-os-kind" }, [["storagebox", "Storage Box"], ["s3", "Object Storage (S3)"]].map(function (o) {
      return el("button", { type: "button", class: "studio-seg-btn" + (osKind === o[0] ? " is-on" : ""), text: o[1], "data-kind": o[0],
        onclick: function () { if (osKind !== o[0]) { osKind = o[0]; osRepaint(); } } });
    }));
    body.appendChild(seg);
    if (box) {
      body.appendChild(el("div", { class: "studio-label studio-grp-label", text: "Your Hetzner Storage Box" }));
      body.appendChild(el("div", { class: "studio-grp" }, [
        osField("Server", bh, "Hetzner Console > Storage Boxes > your box"),
        osField("Username", bus, "On the same page, like u123456"),
        osField("Box password", bpw, "Used once, to put this server's own key on the box. Not saved."),
        el("div", { class: "studio-grow" }, [el("div", { class: "studio-grow-text" }, [el("div", { class: "studio-grow-sub", text: "In the box's settings, turn on SSH support and External reachability." })])])]));
    } else {
      body.appendChild(el("div", { class: "studio-label studio-grp-label", text: "Your Hetzner bucket" }));
      body.appendChild(el("div", { class: "studio-grp" }, [
        osField("Endpoint", ep, "Hetzner Console > Object Storage > your bucket (fsn1, nbg1 or hel1)"),
        osField("Bucket name", bu),
        osField("Access key", ak, "Object Storage > Security > S3 credentials"),
        osField("Secret key", sk, "Shown once when you make the credentials")]));
    }
    body.appendChild(el("div", { class: "studio-label studio-grp-label", text: "Backup password" }));
    body.appendChild(el("div", { class: "studio-grp" }, [osField("Password", pw), osField("Again", pw2),
      el("label", { class: "studio-grow studio-oscheck-row" }, [saved, el("div", { class: "studio-grow-text" }, [el("div", { class: "studio-grow-title", text: "I've saved this password in my password manager" }),
        el("div", { class: "studio-grow-sub", text: "Without it nobody can open the backups, not even to restore them. Using a " + WH + " that already has Harrbor backups? Type the password you chose then." })])])]));
    var go = el("button", { type: "button", class: "studio-btn studio-os-go", text: "Connect and back up tonight", onclick: function () {
      if (pw.value !== pw2.value) return say(status, "The two passwords are not the same.", true);
      if (!saved.checked) return say(status, "Save the password in your password manager first, then tick the box.", true);
      go.disabled = true; say(status, "Connecting to the " + WH + " (installing restic the first time takes a minute)...");
      var req = box ? { kind: "storagebox", host: bh.value, user: bus.value, box_password: bpw.value, password: pw.value } :
        { endpoint: ep.value, bucket: bu.value, key: ak.value, secret: sk.value, password: pw.value };
      api("POST", "/offsite/setup", JSON.stringify(req), "application/json").then(function (j) {
        sk.value = bpw.value = pw.value = pw2.value = "";
        if (!j.ok) { go.disabled = false; return say(status, j.error || "Could not connect.", true); }
        say(status, j.new ? "Connected. The " + WH + " is ready; the first backup runs tonight (or press Back up now)." : "Connected to your existing backups. Their versions are listed below.");
        osState = null; osRepaint();
      }, function (e) { go.disabled = false; say(status, e.message, true); });
    } });
    body.appendChild(el("div", { class: "studio-actions studio-os-actions" }, [go]));
  }
  function osRestoreWin(v, status) {
    var parts = (osState && osState.parts) || ["Files", "Apps", "Umbrel settings", "Databases", "Studio", "Server Kit"];
    var picks = {};
    var list = el("div", { class: "studio-grp" }, parts.map(function (p) {
      var cb = el("input", { type: "checkbox", class: "studio-oscheck", onchange: function () { picks[p] = cb.checked; } });
      return el("label", { class: "studio-grow studio-oscheck-row" }, [cb, el("div", { class: "studio-grow-text" }, [el("div", { class: "studio-grow-title", text: p })])]);
    }));
    var msg = el("div", { class: "studio-status" });
    var btn = el("button", { type: "button", class: "studio-btn", text: "Copy into Files", onclick: function () {
      var f = Object.keys(picks).filter(function (k) { return picks[k]; });
      if (!f.length) return say(msg, "Tick at least one.", true);
      btn.disabled = true; say(msg, "Copying from the backup... large folders take a while; you can close this.");
      api("POST", "/offsite/restore", JSON.stringify({ version: v.id, folders: f }), "application/json").then(function () {
        var t0 = Date.now();
        (function poll() {
          osLoad().then(function (S) {
            var r = S.restore || {};
            if (r.running && Date.now() - t0 < 6 * 3600000) return setTimeout(poll, 3000);
            var res = r.result || {};
            if (res.ok) say(msg, "Done: Files > Home > " + res.folder + ". Move back what you need; nothing on the server was overwritten.");
            else { btn.disabled = false; say(msg, res.error || "The restore did not finish.", true); }
          }, function () { setTimeout(poll, 5000); });
        })();
      }, function (e) { btn.disabled = false; say(msg, e.message, true); });
    } });
    smallWindow("Restore from " + osDay(v.time), "Copies what you tick into Files > Home > " + "Restored from backup, as it was then. Nothing on the server is changed. " +
      "Putting a whole app or the whole server back comes with the new-server setup.", el("div", {}, [list, el("div", { class: "studio-actions" }, [btn]), msg]));
  }
  // kit 2.24: Umbrel's Backups row: its Set up and Restore menus get a Hetzner item, which opens Harrbor backups > Off-site
  function backupsMenu(menu) {
    if (!menu || menu.querySelector("[data-studio-menu]")) return;
    var trig = document.getElementById(menu.getAttribute("aria-labelledby") || "");
    var row = trig && trig.closest(".settings-list-row"), t = row && textSpans(row)[0];
    if (!t || (firstText(t) || t.textContent.trim()) !== "Backups") return;
    var tt = trig.textContent.trim(), kind = /^Set up/.test(tt) ? "setup" : /^Restore/.test(tt) ? "restore" : "";
    var model = kind && menu.querySelector('[role="menuitem"]');
    if (!model) return;
    var it = model.cloneNode(true);
    ["id", "data-highlighted", "data-radix-collection-item", "aria-disabled", "data-disabled"].forEach(function (a) { it.removeAttribute(a); });
    origSetAttr.call(it, "data-studio-menu", kind);
    it.classList.add("studio-menu-item");
    var tl = it.querySelector(".text-14") || it.querySelector("div div"), ds = it.querySelector(".text-12");
    if (tl) tl.textContent = kind === "setup" ? "Hetzner (off-site)" : "From Hetzner (off-site)";
    if (ds) ds.textContent = kind === "setup" ? "The whole server, encrypted, to your Hetzner Storage Box or bucket every night" : "Pick a night and copy back what you need";
    it.addEventListener("mouseenter", function () { origSetAttr.call(it, "data-highlighted", ""); });
    it.addEventListener("mouseleave", function () { it.removeAttribute("data-highlighted"); });
    it.addEventListener("click", function (e) {
      e.preventDefault(); e.stopPropagation();
      document.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }));   // Umbrel's menu closes
      setTimeout(function () { openBackups("offsite", kind === "restore" ? "restore" : ""); }, 60);
    });
    menu.appendChild(it);
  }
  function renderBackupAll(body, status) {
    var used = usedMedia(config);
    body.appendChild(el("div", { class: "studio-section-head" }, [
      el("div", {}, [el("div", { class: "studio-h", text: "Studio backups" }),
        el("div", { class: "studio-sub", text: "Studio settings, themes, wallpapers and icons in a single file. Use it to recover the dashboard's look or move it to another server." })])
    ]));

    // make a backup: the server writes it (settings + every picture they use) and keeps the last 10
    var bkList = logList("Saved backups", "studio-bk-list");
    var bkPreview = el("div", { class: "studio-backup-preview", "data-zone": "preview" });
    function bkFile(name) {
      return fetch(API + "/backups/file?name=" + encodeURIComponent(name), { headers: { Authorization: "Bearer " + token() }, cache: "no-store" })
        .then(function (r) { if (!r.ok) return r.json().catch(function () { return {}; }).then(function (j) { throw new Error(j.error || ("HTTP " + r.status)); }); return r.blob(); });
    }
    function bkSave(b, name) {
      var a = document.createElement("a");
      a.href = URL.createObjectURL(b); a.download = name;
      document.body.appendChild(a); a.click(); a.remove();
      setTimeout(function () { URL.revokeObjectURL(a.href); }, 30000);
    }
    function bkMake(download, btn) {
      btn.setAttribute("disabled", "disabled");
      say(status, "Making a backup on the server...");
      return api("POST", "/backups", JSON.stringify({ note: "" }), "application/json").then(function (j) {
        var m = j.backup;
        noticeLoad(true); bkLoad();
        if (!download) { btn.removeAttribute("disabled"); say(status, "Backup saved on the server (" + fmtSize(m.size) + ", " + m.pictures + " picture(s))."); return; }
        say(status, "Downloading the backup...");
        return bkFile(m.name).then(function (b) {
          bkSave(b, m.name); btn.removeAttribute("disabled");
          say(status, "Backup downloaded (" + fmtSize(b.size) + ", " + m.pictures + " picture(s)) and saved on the server. Keep the file somewhere safe.");
        });
      }).catch(function (err) { btn.removeAttribute("disabled"); say(status, "Could not make the backup: " + err.message, true); });
    }
    var dl = el("button", { type: "button", class: "studio-btn studio-btn-gold", text: "Download backup" });
    dl.addEventListener("click", function () { bkMake(true, dl); });
    var sv = el("button", { type: "button", class: "studio-btn", text: "Save to server" });
    sv.addEventListener("click", function () { bkMake(false, sv); });
    body.appendChild(el("div", { class: "studio-row", "data-zone": "export" }, [
      el("div", {}, [el("div", { class: "studio-label", text: "Create backup" }),
        el("div", { class: "studio-sub", text: "Current setup: " + counts([[config.wallpaper.images.length, "wallpaper"], [Object.keys(config.icons).length, "changed icon"], [config.themes.length, "theme"], [used.length, "picture"]]) + ". A backup is also created daily when settings change." })]),
      el("div", { class: "studio-hb-actions" }, [sv, dl])
    ]));

    // saved backups, newest first, in a box of its own that scrolls
    body.appendChild(el("div", { class: "studio-label studio-group-title", text: "Saved backups" }));
    var bkNote = el("div", { class: "studio-sub", text: "The last 10 backups are kept, plus any marked Keep. The contents are shown before restoring." });
    var bkOff = offlineNoteEl(); if (bkOff) body.appendChild(bkOff);
    body.appendChild(bkNote);
    body.appendChild(bkList);
    body.appendChild(bkPreview);
    var bkLastJson = "";
    function bkAct(m, action) {
      return api("POST", "/backups/act", JSON.stringify({ name: m.name, action: action }), "application/json").then(function (j) {
        menuCacheSet("backups", j); bkLastJson = JSON.stringify(j); bkDraw(j.backups || [], j.keep);
      }).catch(function (err) { say(status, err.message, true); });
    }
    function bkDraw(list, keep) {
      var prev = snapshotRows(bkList);
      bkList.innerHTML = "";
      if (keep) bkNote.textContent = "The last " + keep + " backups are kept, plus any marked Keep. The contents are shown before restoring.";
      if (!list.length) { bkList.appendChild(el("div", { class: "studio-log-empty", text: "No backups yet." })); diffRows(bkList, prev); return; }
      list.forEach(function (m) {
        var row = logRow({ when: fmtWhen(m.made), title: "Studio backup",
          chips: [m.kept ? logChip("kept", "done") : null, m.note ? logChip(m.note, "queued") : null],
          sub: (m.wallpapers != null ? counts([[m.wallpapers, "wallpaper"], [m.icons, "icon"], [m.themes, "theme"], [m.pictures, "picture"]]) + " \u00b7 " : "") +
            fmtSize(m.size || 0) + (m.studio && shortVer(m.studio) !== VERSION ? " \u00b7 kit " + shortVer(m.studio) : ""),
          actions: [
            logBtn("Restore", function () {
              say(status, "Opening the backup from " + fmtWhen(m.made) + "...");
              bkFile(m.name).then(function (b) { return readBackup(b); }).then(function (b) { say(status, ""); bkShow(b, "Backup " + fmtWhen(m.made)); })
                .catch(function (err) { say(status, "Could not open it: " + err.message, true); });
            }),
            logBtn(m.kept ? "Don't keep" : "Keep", function () { bkAct(m, m.kept ? "unkeep" : "keep"); }),
            logBtn("Download", function () {
              bkFile(m.name).then(function (b) { bkSave(b, m.name); }).catch(function (err) { say(status, "Could not download it: " + err.message, true); });
            }),
            logBtn("Delete", function () {
              ask("Delete the backup from " + fmtWhen(m.made) + "? It cannot be brought back.").then(function (ok) { if (!ok) return;
              bkAct(m, "delete");
    });
  }, { bad: true })] });
        row.setAttribute("data-row-key", "bk-" + m.name);
        bkList.appendChild(row);
      });
      diffRows(bkList, prev);
    }
    function bkLoad() {
      var cached = menuCacheGet("backups", null);
      if (cached && bkList.isConnected && !bkLastJson) {
        bkLastJson = JSON.stringify(cached);
        bkDraw(cached.backups || [], cached.keep);
      }
      if (!studioOnline) return;
      api("GET", "/backups").then(function (j) {
        menuCacheSet("backups", j);
        var js = JSON.stringify(j);
        if (bkList.isConnected && js !== bkLastJson) { bkLastJson = js; bkDraw(j.backups || [], j.keep); }
      }).catch(function (err) {
        if (!bkLastJson) { bkList.innerHTML = ""; bkList.appendChild(el("div", { class: "studio-log-empty", text: "Could not load the list: " + err.message })); }
      });
    }
    // what a backup holds, and the button that loads it (a backup of the current setup is saved first)
    function bkShow(b, label) {
      var c = b.config, made = b.made ? new Date(b.made) : null;
      bkPreview.innerHTML = "";
      var go = el("button", { type: "button", class: "studio-btn studio-btn-gold", text: "Restore this backup" });
      go.addEventListener("click", function () {
        ask("Replace your current Studio setup with this backup? Your current setup is saved as a backup first, so you can come back to it.").then(function (ok) { if (!ok) return;
        go.setAttribute("disabled", "disabled");
        say(status, "Saving your current setup first...");
        api("POST", "/backups", JSON.stringify({ note: "before restoring" }), "application/json").catch(function () {})
          .then(function () { return loadBackup(b, status); })
          .then(function () { openStudio(); say(document.querySelector(".studio-status"), "Backup loaded. Your dashboard now looks the way it did in the backup; your previous setup is in Saved backups."); })
          .catch(function (err) { go.removeAttribute("disabled"); say(status, "Could not load the backup: " + err.message, true); });
    });
  });
      bkPreview.appendChild(el("div", { class: "studio-look" }, [
        el("div", { class: "studio-label", text: label }),
        el("div", { class: "studio-sub", text: (made && !isNaN(made) ? "Made " + fmtMs(made.getTime()) + ". " : "") + [plural(c.wallpaper.images.length, "wallpaper"), plural(Object.keys(c.icons).length, "changed icon"), plural(c.themes.length, "theme"), plural(Object.keys(b.media).length, "picture file")].join(", ") + " inside." }),
        el("div", { class: "studio-actions" }, [go, el("button", { type: "button", class: "studio-btn", text: "Cancel", onclick: function () { bkPreview.innerHTML = ""; } })])
      ]));
      setTimeout(function () { try { bkPreview.scrollIntoView({ block: "nearest", behavior: "smooth" }); } catch (e) {} }, 0);
    }
    bkLoad();

    // any backup file of your own
    var input = el("input", { type: "file", accept: ".json,application/json", class: "studio-file" });
    var pick = el("label", { class: "studio-btn" }, ["Choose backup file", input]);
    input.addEventListener("change", function () {
      var f = input.files && input.files[0]; if (!f) return;
      bkPreview.innerHTML = ""; say(status, "Reading " + f.name + "...");
      readBackup(f).then(function (b) { say(status, ""); bkShow(b, f.name); })
        .catch(function (err) { say(status, err.message.charAt(0).toUpperCase() + err.message.slice(1) + ".", true); });
      input.value = "";
    });
    body.appendChild(el("div", { class: "studio-row", "data-zone": "import" }, [
      el("div", {}, [el("div", { class: "studio-label", text: "Restore from a backup file" }),
        el("div", { class: "studio-sub", text: "Restore a Studio backup file (.json) saved on this device, from this server or another one. The contents are shown before restoring." })]),
      pick
    ]));

    // kit 2.28: Harrbor Setup.exe, the one-file way to set up a server from a Windows PC
    var exeBtn = el("button", { type: "button", class: "studio-btn", text: "Download" });
    exeBtn.addEventListener("click", function () {
      exeBtn.setAttribute("disabled", "disabled");
      say(status, "Getting Harrbor Setup ready (the first time for a kit version takes about a minute)...");
      fetch(API + "/setup-exe", { headers: { Authorization: "Bearer " + token() }, cache: "no-store" }).then(function (r) {
        if (!r.ok) return r.json().catch(function () { return {}; }).then(function (j) { throw new Error(j.error || ("HTTP " + r.status)); });
        var cd = r.headers.get("Content-Disposition") || "", m = /filename="([^"]+)"/.exec(cd);
        return r.blob().then(function (b) { return [b, m ? m[1] : "Harrbor-Setup.exe"]; });
      }).then(function (x) {
        var a = document.createElement("a");
        a.href = URL.createObjectURL(x[0]); a.download = x[1];
        document.body.appendChild(a); a.click(); a.remove();
        setTimeout(function () { URL.revokeObjectURL(a.href); }, 30000);
        exeBtn.removeAttribute("disabled");
        say(status, x[1] + " downloaded (" + fmtSize(x[0].size) + "). Double-click it on your PC to set up a new server.");
      }).catch(function (err) { exeBtn.removeAttribute("disabled"); say(status, "Could not get Harrbor Setup: " + err.message, true); });
    });
    // restore points (moved from Updates in kit 2.18), then rebuilding on a new server
    var rpBox = el("div", { class: "studio-part", "data-part": "restore", "data-zone": "restore" });
    body.appendChild(rpBox);
    renderRestorePoints(rpBox, status);
    body.appendChild(el("div", { class: "studio-part studio-part-head", "data-part": "rebuild", "data-zone": "rebuild" }, [el("div", { class: "studio-section-head" }, [el("div", {}, [
      el("div", { class: "studio-h", text: "Rebuild on a new server" }),
      el("div", { class: "studio-sub", text: "Everything needed to set up this server again from scratch." })])])]));
    body.appendChild(el("div", { class: "studio-row", "data-zone": "rebuild" }, [
      el("div", {}, [el("div", { class: "studio-label", text: "Harrbor Setup for Windows" }),
        el("div", { class: "studio-sub", text: "One file for your PC: type a new server's IP and root password, and the Setup wizard opens in your browser. Contains no passwords or tokens." })]),
      exeBtn
    ]));

    var undo = null;
    try { undo = JSON.parse(localStorage.getItem(UNDO_KEY)); } catch (e) {}
    if (undo && undo.config) {
      body.appendChild(el("div", { class: "studio-row", "data-zone": "undo" }, [
        el("div", {}, [el("div", { class: "studio-label", text: "Undo" }),
          el("div", { class: "studio-sub", text: "Go back to how Studio was set up before the last backup load or full reset (" + fmtMs(undo.at) + "). Saved in this browser only." })]),
        el("button", { type: "button", class: "studio-btn", text: "Undo",
          onclick: function () {
            ask("Go back to your Studio setup from " + fmtMs(undo.at) + "?").then(function (ok) { if (!ok) return;
            config = normalize(undo.config);
            try { localStorage.removeItem(UNDO_KEY); } catch (e) {}
            save().then(function () { openStudio(); say(document.querySelector(".studio-status"), "Your earlier setup is back."); })
              .catch(function (err) { say(status, "Could not save: " + err.message, true); });
    });
  } })
      ]));
    }

    body.appendChild(el("div", { class: "studio-label studio-group-title", "data-zone": "resethead", text: "Start over" }));
    body.appendChild(el("div", { class: "studio-row", "data-zone": "reset" }, [
      el("div", {}, [el("div", { class: "studio-label", text: "Restore everything to Umbrel" }),
        el("div", { class: "studio-sub", text: "Umbrel's own look everywhere and the theme schedule off. Uploads and saved themes stay, and you can undo it." })]),
      el("button", { type: "button", class: "studio-btn studio-btn-bad", text: "Restore everything",
        onclick: function () {
          ask("Put everything back to Umbrel's own look? Your uploads and saved themes are kept.").then(function (ok) { if (!ok) return;
          say(status, "Restoring...");
          resetEverything().then(function () { openStudio(); say(document.querySelector(".studio-status"), "Everything is back to Umbrel's own look. Use Undo if you change your mind."); })
            .catch(function (err) { say(status, "Could not save: " + err.message, true); });
    });
  } })
    ]));
    body.appendChild(el("div", { class: "studio-sub studio-tip", "data-zone": "tip", text: "Tip: if the dashboard misbehaves, open " + location.host + "/?studio=off to load it without Studio in that browser (/?studio=on brings it back)." }));
  }

  // ------------------------------------------------------------------ app windows inside the dashboard
  // Apps open as windows in this tab (one tab, one-app feel) instead of new browser tabs. Each open app keeps
  // running while you switch between them; the bar at the top switches, reloads, pops out or closes them.
  // Needs the app router 1.2+ (it lets the dashboard show its own app addresses inside it).
  // windows need the router in front of the dashboard (tunnel route on the router's port); without it Umbrel's
  // rules block them, so Studio checks and falls back to tabs (also after a rollback of that route)
  var FRAME_KEY = "umbrel-studio-frames", framesOk = false;
  try { framesOk = localStorage.getItem(FRAME_KEY) === "1"; } catch (e) {}
  function checkFrames() {
    fetch("/__studio_router_health", { cache: "no-store" }).then(function (r) { return r.ok ? r.text() : ""; }).then(function (t) {
      framesOk = /app router (\d+)\.(\d+)/.test(t) && (function (m) { return +m[1] > 1 || (+m[1] === 1 && +m[2] >= 2); })(/app router (\d+)\.(\d+)/.exec(t));
      try { localStorage.setItem(FRAME_KEY, framesOk ? "1" : "0"); } catch (e) {}
    }).catch(function () {});
  }
  function windowsOn() { return framesOk && !(config && config.windows && config.windows.inside === false); }
  var wins = [], wmRoot = null, wmChips = null, wmStage = null, wmPill = null, wmActive = null, wmDock = null;
  function appIdOf(u) {
    var base = "." + location.hostname, h = u.hostname;
    if (h.length <= base.length || h.slice(-base.length) !== base) return null;
    var id = h.slice(0, -base.length);
    return /^[a-z0-9-]+$/.test(id) ? id : null;
  }
  function windowTarget(to) {   // {id, url} when this address can be shown in a window here
    if (!windowsOn()) return null;
    var u; try { u = new URL(String(to), location.href); } catch (e) { return null; }
    if (u.protocol !== "https:" && location.protocol === "https:") return null;
    if (u.origin === location.origin && u.pathname === "/studio/open") return { id: "port-" + u.searchParams.get("port"), url: u.href, port: u.searchParams.get("port") };
    var id = appIdOf(u);
    return id ? { id: id, url: u.href } : null;
  }
  function appName(id) {
    if (/^port-/.test(id)) return "Opening…";
    return seenApps[id] || id.replace(/-/g, " ").replace(/\b\w/g, function (c) { return c.toUpperCase(); });
  }
  function appIcon(id) {
    var ov = (live().icons || {})["app:" + id];
    if (ov && ov.url) return ov.url;
    return /^port-/.test(id) ? "" : ownIcon(id);
  }
  function wmBuild() {
    if (wmRoot && wmRoot.isConnected) return;
    wmChips = el("div", { class: "studio-wm-chips" });
    wmStage = el("div", { class: "studio-wm-stage" });
    var tool = function (label, glyph, fn) { return el("button", { type: "button", class: "studio-wm-tool", title: label, "aria-label": label, text: glyph, onclick: function () { wmDockOpen(false); fn(); } }); };
    var logo = function (cls) { return el("img", { class: cls, src: titleBarLogo(), alt: "", onerror: function () { this.src = "/favicon/favicon-32x32.png"; } }); };
    // the app gets the whole window; a small button floats over it, and opens the pill (home, open apps, tools)
    wmDock = el("div", { class: "studio-wm-dock" }, [
      el("div", { class: "studio-wm-capsule", role: "toolbar", "aria-label": "Open apps" }, [
        el("button", { type: "button", class: "studio-wm-home", title: "Back to the dashboard", "aria-label": "Back to the dashboard",
          onclick: function () { wmDockOpen(false); wmHomeClick(); } }, [logo("studio-wm-home-logo"), el("span", { text: "Home" })]),
        wmChips,
        el("span", { class: "studio-wm-sep", "aria-hidden": "true" }),
        el("div", { class: "studio-wm-tools" }, [
          tool("Reload this app", "↻", function () { if (wmActive) { try { wmLoading(wmActive); wmActive.frame.src = wmActive.frame.src; } catch (e) {} } }),
          tool("Open this app in its own browser tab", "↗", function () {
            if (!wmActive) return;
            nativeOpen.call(window, wmActive.url, "_blank");
          }),
          tool("Close this app", "×", function () { if (wmActive) wmClose(wmActive); })
        ])
      ]),
      el("button", { type: "button", class: "studio-wm-fab", title: "Apps", "aria-label": "Show home, open apps and tools", "aria-expanded": "false",
        onclick: function () { wmDockOpen(!wmDock.classList.contains("is-open")); } }, [logo("studio-wm-fab-logo")])
    ]);
    wmRoot = el("div", { class: "studio-wm", hidden: "" }, [wmStage, wmDock]);
    wmPill = el("button", { type: "button", class: "studio-wm-pill", hidden: "", onclick: function () { wmShow(wmActive || wins[wins.length - 1]); } });
    document.body.appendChild(wmRoot);
    document.body.appendChild(wmPill);
    edgeBuild();
    // the pill closes again when you go back into the app (a click inside it moves focus out of the dashboard),
    // press Escape, or tap anywhere outside it
    window.addEventListener("blur", function () { wmDockOpen(false); });
    document.addEventListener("keydown", function (e) { if (e.key === "Escape") wmDockOpen(false); });
    document.addEventListener("pointerdown", function (e) { if (wmDock && !wmDock.contains(e.target)) wmDockOpen(false); }, true);
  }
  function wmDockOpen(on) {
    if (!wmDock) return;
    wmDock.classList.toggle("is-open", !!on);
    var fab = wmDock.querySelector(".studio-wm-fab");
    if (fab) fab.setAttribute("aria-expanded", on ? "true" : "false");
  }
  function wmPaint() {
    wmChips.innerHTML = "";
    wins.forEach(function (w) {
      var ic = appIcon(w.id);
      var chip = el("div", { class: "studio-wm-chip" + (w === wmActive && !wmRoot.hidden ? " is-active" : ""), role: "tab", tabindex: "0", title: appName(w.id),
        onclick: function () { wmDockOpen(false); wmShow(w); }, onkeydown: function (e) { if (e.key === "Enter") { wmDockOpen(false); wmShow(w); } } }, [
        ic ? el("img", { class: "studio-wm-icon", src: ic, alt: "", onerror: function () { this.remove(); } }) : null,
        el("span", { class: "studio-wm-name", text: appName(w.id) }),
        el("button", { type: "button", class: "studio-wm-x", "aria-label": "Close " + appName(w.id), text: "×",
          onclick: function (e) { e.stopPropagation(); wmClose(w); } })
      ]);
      wmChips.appendChild(chip);
    });
    var n = wins.length;
    if (!n && wmRoot && !wmRoot.hidden) wmRoot.hidden = true;
    wmPill.hidden = !(n && wmRoot.hidden);
    if (wmRoot.hidden) wmDockOpen(false);
    wmPill.textContent = n === 1 ? appName(wins[0].id) : n + " apps open";
    document.documentElement.classList.toggle("studio-wm-open", !wmRoot.hidden);
    edgePaint();
  }
  // ------------------------------------------------------------------ Harrbor on Android: an edge tab instead of the pill
  // A small translucent tab on the edge of the screen (drag it to any edge, at any height; it remembers). Tap it for
  // home, the open apps and reload/close in a translucent panel next to it; it folds away after a few seconds, or when
  // you tap elsewhere. Android's back gesture goes back inside the app, then to the dashboard (session history).
  var edgeEl = null, edgePanel = null, edgeTimer = 0;
  function edgeOn() { return IN_HARRBOR && /Android/i.test(navigator.userAgent || ""); }
  function edgePos() {
    try {
      var p = JSON.parse(localStorage.getItem("studio-edge-pos") || "null");
      if (p && /^(left|right|top|bottom)$/.test(p.side) && p.at >= 0 && p.at <= 1) return p;
    } catch (e) {}
    return { side: "right", at: 0.42 };
  }
  function edgeBuild() {
    if (edgeEl || !edgeOn()) return;
    document.documentElement.classList.add("studio-edge-mode");
    edgeEl = el("div", { class: "studio-edge", role: "button", tabindex: "0", hidden: "", "aria-label": "Home, open apps and tools" }, [el("span", { class: "studio-edge-grip" })]);
    edgePanel = el("div", { class: "studio-edge-panel", role: "toolbar", "aria-label": "Open apps" });
    document.body.appendChild(edgePanel);
    document.body.appendChild(edgeEl);
    var start = null, moved = false;
    var end = function (e) {
      if (!start) return;
      start = null;
      edgeEl.classList.remove("is-dragging");
      if (!moved) { edgeOpen(!edgePanel.classList.contains("is-open")); return; }
      var w = innerWidth, h = innerHeight, x = Math.min(Math.max(e.clientX, 0), w), y = Math.min(Math.max(e.clientY, 0), h);
      var d = { left: x, right: w - x, top: y, bottom: h - y };
      var side = Object.keys(d).sort(function (a, b) { return d[a] - d[b]; })[0];
      var at = side === "left" || side === "right" ? y / h : x / w;
      try { localStorage.setItem("studio-edge-pos", JSON.stringify({ side: side, at: Math.min(0.94, Math.max(0.06, at)) })); } catch (e2) {}
      edgePlace();
    };
    edgeEl.addEventListener("pointerdown", function (e) {
      start = { x: e.clientX, y: e.clientY };
      moved = false;
      try { edgeEl.setPointerCapture(e.pointerId); } catch (e2) {}
    });
    edgeEl.addEventListener("pointermove", function (e) {
      if (!start) return;
      if (!moved && Math.abs(e.clientX - start.x) + Math.abs(e.clientY - start.y) < 10) return;
      if (!moved) { moved = true; edgeOpen(false); edgeEl.classList.add("is-dragging"); }
      var st = edgeEl.style;
      st.left = e.clientX + "px"; st.top = e.clientY + "px"; st.right = st.bottom = "auto";
    });
    edgeEl.addEventListener("pointerup", end);
    edgeEl.addEventListener("pointercancel", end);
    edgeEl.addEventListener("keydown", function (e) { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); edgeOpen(!edgePanel.classList.contains("is-open")); } });
    edgePanel.addEventListener("pointerdown", edgeKeepOpen);
    document.addEventListener("pointerdown", function (e) {
      if (edgePanel.classList.contains("is-open") && !edgePanel.contains(e.target) && !edgeEl.contains(e.target)) edgeOpen(false);
    }, true);
    window.addEventListener("blur", function () { edgeOpen(false); });     // a tap inside the app
    window.addEventListener("resize", function () { edgePlace(); if (edgePanel.classList.contains("is-open")) edgeOpen(true); });
    edgePlace();
  }
  function edgePlace() {
    if (!edgeEl) return;
    var p = edgePos(), st = edgeEl.style;
    edgeEl.classList.remove("is-left", "is-right", "is-top", "is-bottom");
    edgeEl.classList.add("is-" + p.side);
    st.left = st.right = st.top = st.bottom = "";
    st[p.side] = "0";
    if (p.side === "left" || p.side === "right") st.top = (p.at * 100) + "%"; else st.left = (p.at * 100) + "%";
  }
  function edgeKeepOpen() {
    clearTimeout(edgeTimer);
    edgeTimer = setTimeout(function () { edgeOpen(false); }, 4500);
  }
  function edgeFill() {
    edgePanel.innerHTML = "";
    var btn = function (label, kids, fn, cls) {
      return el("button", { type: "button", class: cls || "", title: label, "aria-label": label, onclick: function () { edgeOpen(false); fn(); } }, kids);
    };
    edgePanel.appendChild(btn("Back to the dashboard", [el("img", { src: titleBarLogo(), alt: "", onerror: function () { this.src = "/favicon/favicon-32x32.png"; } })],
      function () { wmHomeClick(); }, wmRoot && wmRoot.hidden ? "is-active" : ""));
    wins.forEach(function (w) {
      var ic = appIcon(w.id);
      edgePanel.appendChild(btn(appName(w.id), [ic ? el("img", { src: ic, alt: "", onerror: function () { this.replaceWith(document.createTextNode(appName(w.id).charAt(0))); } }) : el("span", { text: appName(w.id).charAt(0) })],
        function () { wmShow(w); }, w === wmActive && wmRoot && !wmRoot.hidden ? "is-active" : ""));
    });
    if (wmActive && wmRoot && !wmRoot.hidden) {
      edgePanel.appendChild(el("span", { class: "studio-edge-sep", "aria-hidden": "true" }));
      edgePanel.appendChild(btn("Reload " + appName(wmActive.id), [el("span", { text: "\u21bb" })], function () {
        if (wmActive) { try { wmLoading(wmActive); wmActive.frame.src = wmActive.frame.src; } catch (e) {} }
      }));
      edgePanel.appendChild(btn("Close " + appName(wmActive.id), [el("span", { text: "\u00d7" })], function () { if (wmActive) wmClose(wmActive); }));
    }
  }
  function edgeOpen(on) {
    if (!edgePanel) return;
    clearTimeout(edgeTimer);
    if (!on) { edgePanel.classList.remove("is-open"); edgeEl.classList.remove("is-open"); return; }
    edgeFill();
    var p = edgePos(), vertical = p.side === "left" || p.side === "right", st = edgePanel.style;
    edgePanel.classList.toggle("is-vertical", vertical);
    st.left = st.right = st.top = st.bottom = "";
    st[p.side] = "16px";
    edgePanel.classList.add("is-open");
    edgeEl.classList.add("is-open");
    var r = edgePanel.getBoundingClientRect(), pad = 8;
    if (vertical) st.top = Math.round(Math.min(Math.max(p.at * innerHeight - r.height / 2, pad), innerHeight - r.height - pad)) + "px";
    else st.left = Math.round(Math.min(Math.max(p.at * innerWidth - r.width / 2, pad), innerWidth - r.width - pad)) + "px";
    edgeKeepOpen();
  }
  function edgePaint() {
    if (!edgeEl) return;
    edgeEl.hidden = !wins.length;         // nothing to switch to: no tab
    if (!wins.length) edgeOpen(false);
    else if (edgePanel.classList.contains("is-open")) edgeFill();
  }
  function wmOpen(t) {
    wmBuild();
    var w = null;
    for (var i = 0; i < wins.length; i++) if (wins[i].id === t.id) w = wins[i];
    if (!w) {
      w = { id: t.id, url: t.url };
      w.cover = el("div", { class: "studio-wm-cover" }, [
        appIcon(t.id) ? el("img", { class: "studio-wm-cover-icon", src: appIcon(t.id), alt: "", onerror: function () { this.remove(); } }) : null,
        el("div", { class: "studio-wm-spin" }),
        el("div", { class: "studio-wm-cover-text", text: "Opening " + appName(t.id) + "\u2026" })
      ]);
      w.frame = el("iframe", { class: "studio-wm-frame is-loading", src: t.url, title: appName(t.id),
        allow: "fullscreen; clipboard-read; clipboard-write; camera; microphone; display-capture; autoplay; encrypted-media; picture-in-picture; geolocation; web-share; screen-wake-lock",
        allowfullscreen: "", referrerpolicy: "no-referrer" });
      wmLoading(w);
      wmStage.appendChild(w.cover);
      wmStage.appendChild(w.frame);
      wins.push(w);
      if (t.port) {
        // a port Studio had no address for yet: the window loads through Studio's redirect meanwhile;
        // once the list is fresh, give the window its proper name and icon
        refreshAppLinks(true).then(function () {
          var real = appLinks[t.port] && windowTarget(appLinks[t.port]);
          if (!real || real.id === w.id) return;
          var dup = wins.filter(function (x) { return x.id === real.id && x !== w; })[0];
          if (dup) { wmClose(dup, true); }
          w.id = real.id; w.url = real.url; w.frame.title = appName(real.id);
          wmPaint();
        }).catch(function () {});
      }
    } else if (t.url !== w.url && new URL(t.url).pathname !== "/") {
      w.url = t.url; wmLoading(w); w.frame.src = t.url;     // opened again at a particular page of the app
    }
    wmShow(w);
    return w;
  }
  // until a window's page has loaded, a dark cover with the app's icon shows instead of an empty white frame
  function wmLoading(w) {
    w.frame.classList.add("is-loading");
    if (w.cover) w.cover.hidden = false;
    var done = function () {
      w.frame.classList.remove("is-loading");
      if (w.cover) w.cover.hidden = true;
      clearTimeout(w.coverTimer);
    };
    w.frame.onload = done;
    clearTimeout(w.coverTimer);
    w.coverTimer = setTimeout(done, 30000);       // never hide an app for good if its page never says it loaded
  }
  function wmShow(w) {
    if (!w) return;
    wmActive = w;
    wins.forEach(function (x) {
      x.frame.classList.toggle("is-active", x === w);
      if (x.cover) x.cover.classList.toggle("is-active", x === w);
    });
    var wasHidden = wmRoot.hidden;
    wmRoot.hidden = false;
    // the browser's Back button (and Android's back gesture) returns to the dashboard
    if (wasHidden && !(history.state && history.state.studioWin)) {
      try { history.pushState(Object.assign({}, history.state || {}, { studioWin: 1 }), ""); } catch (e) {}
    }
    wmPaint();
    try { w.frame.focus(); } catch (e) {}
  }
  function wmClearWinHistoryState() {
    if (history.state && history.state.studioWin) {
      try {
        var st = Object.assign({}, history.state);
        delete st.studioWin;
        history.replaceState(st, "");
      } catch (e) {}
    }
  }
  function wmHide() {
    if (!wmRoot) return;
    wmRoot.hidden = true;
    wmClearWinHistoryState();
    wmDockOpen(false);
    edgeOpen(false);
    wmPaint();
  }
  function wmHomeClick() {
    wmHide();
  }
  function wmClose(w, quiet) {
    var i = wins.indexOf(w);
    if (i < 0) return;
    wins.splice(i, 1);
    w.frame.remove();
    if (w.cover) w.cover.remove();
    clearTimeout(w.coverTimer);
    if (quiet) return;
    if (wmActive === w) {
      wmActive = wins[i] || wins[i - 1] || null;
      if (wmActive) wmShow(wmActive); else wmHide();
    }
    wmPaint();
  }
  window.addEventListener("popstate", function (e) {
    if (wmRoot && !wmRoot.hidden && (!wins.length || !(e.state && e.state.studioWin))) wmHide();
  });
  function wmFromAddress() {   // ?studio-app=<id> opens that app in a window straight away (handy for shortcuts)
    var m = /[?&]studio-app=([a-z0-9-]+)/.exec(location.search);
    if (!m) return;
    if (!windowsOn()) {   // not known yet on this device: ask, then try once more
      if (!wmFromAddress.again) { wmFromAddress.again = true; setTimeout(wmFromAddress, 1500); }
      else { try { history.replaceState(history.state, "", location.pathname + location.hash); } catch (e) {} nativeOpen.call(window, "https://" + m[1] + "." + location.hostname + "/", "_blank"); }
      return;
    }
    try { history.replaceState(history.state, "", location.pathname + location.search.replace(/[?&]studio-app=[a-z0-9-]+/, "").replace(/^&/, "?") + location.hash); } catch (e) {}
    var known = Object.keys(appLinks).map(function (k) { return windowTarget(appLinks[k]); }).filter(function (t) { return t && t.id === m[1]; })[0];
    wmOpen(known || { id: m[1], url: "https://" + m[1] + "." + location.hostname + "/" });
  }

  // ------------------------------------------------------------------ the desktop app's title bar
  // Installed as a desktop app (Chrome or Edge), the app may hand its title bar to the page ("window controls
  // overlay"). Studio then draws a see-through bar with the logo and the name, which the dashboard shows
  // through; the window buttons stay where Windows puts them, and the page can still be dragged by this bar.
  // The arrow next to the window buttons switches back to the normal title bar.
  var titleBar = null;
  function titleBarLogo() {
    var I = (config && config.identity) || {};
    return typeof I.icon === "string" && I.icon ? I.icon : "/favicon/favicon-32x32.png";
  }
  function paintTitleBar() {
    var wco = navigator.windowControlsOverlay, on = !!(wco && wco.visible);
    document.documentElement.classList.toggle("studio-wco", on);
    if (on && !titleBar) {
      titleBar = el("div", { class: "studio-titlebar", "aria-hidden": "true" }, [
        el("img", { class: "studio-titlebar-logo", src: titleBarLogo(), alt: "", onerror: function () { this.src = "/favicon/favicon-32x32.png"; } }),
        el("span", { class: "studio-titlebar-name", text: "Umbrel" })
      ]);
      document.body.appendChild(titleBar);
    }
    if (titleBar) {
      titleBar.hidden = !on;
      var img = titleBar.querySelector("img");
      if (img && img.getAttribute("src") !== titleBarLogo()) img.src = titleBarLogo();
    }
  }
  function startTitleBar() {
    var wco = navigator.windowControlsOverlay;
    if (!wco) return;
    wco.addEventListener("geometrychange", paintTitleBar);
    paintTitleBar();
  }


  // ------------------------------------------------------------------ Apps tab: Harrbor for Windows and Android
  // Harrbor is this dashboard in an app of its own, with the browser engine inside (Gecko for now). The server builds
  // it (lib/harrbor.py); installed apps read /studio/harrbor/feed.json and update themselves.
  var IN_HARRBOR = /Harrbor\//.test(navigator.userAgent || "");
  // ---- kit 2.33: speed test. Measures this engine on this device the way the dashboard is really used: full loads
  // of the dashboard (repeat visits, as the apps open it), then Studio's panel animation, a glassy-cards animation like
  // the dashboard's (blur over the wallpaper), and building a large page. Results go to the server, so Studio > Apps >
  // Speed tests can put Firefox and Chromium, Windows and Android side by side.
  var SPEED_KEY = "harrbor-speedtest", SPEED_ROUNDS = 4;
  function speedEngine() {
    var ua = navigator.userAgent || "", m;
    var eng = (m = ua.match(/Firefox\/([\d.]+)/)) ? "Firefox (Gecko) " + m[1] : (m = ua.match(/Chrome\/([\d.]+)/)) ? "Chromium " + m[1] : "Other";
    var plat = /Android/i.test(ua) ? "Android" : /Windows/i.test(ua) ? "Windows" : /Mac OS X/.test(ua) ? "Mac" : "Other";
    var app = /Harrbor\//.test(ua) ? "Harrbor " + (ua.match(/Harrbor\/(\S+)/) || [0, ""])[1] : "browser";
    return { engine: eng, family: /^Firefox/.test(eng) ? "Firefox (Gecko)" : /^Chromium/.test(eng) ? "Chromium" : "Other", platform: plat, app: app };
  }
  function speedPlan() { try { return JSON.parse(sessionStorage.getItem(SPEED_KEY) || "null"); } catch (e) { return null; } }
  function speedSave(p) { try { if (p) sessionStorage.setItem(SPEED_KEY, JSON.stringify(p)); else sessionStorage.removeItem(SPEED_KEY); } catch (e) {} }
  // kit 2.33: effect presets to test with. Each one is applied for the test only (a style sheet added on top and, for
  // Low, the opening animation off on this device) and taken away afterwards; nothing is saved. "Current" is the
  // dashboard exactly as you have set it.
  var SPEED_PRESETS = [
    ["current", "Current", "Your settings as they are"],
    ["low", "Low", "No blur or glass anywhere, solid backgrounds, no shadows or fades, quick animations, no opening animation"],
    ["medium", "Medium", "Light blur (windows 8 px, menus 6 px, dock 4 px), quick animations, opening animation on"],
    ["high", "High", "Umbrel's own glass (windows 40 px, menus 20 px, dock 4.5 px), normal animations, opening animation on"],
    ["max", "Max", "Heavy glass (windows 60 px, menus 40 px, dock 30 px) with extra saturation, blurred wallpaper, normal animations"]];
  function speedPresetCss(k) {
    var SNAP = ".animate-in{animation-duration:.18s !important;animation-delay:0s !important}.umbrel-window-wallpaper{animation-duration:.2s !important;animation-delay:0s !important}" +
      '.umbrel-sheet-zoom[data-state="open"]{animation-duration:.18s !important}.umbrel-sheet-zoom[data-state="closed"]{animation-duration:.12s !important}';
    function glass(win, men, dock, extra) {
      return "html:root{--window-background-blur:" + win + "px !important;--material-blur:" + men + "px !important;--window-background-tint-opacity:.6 !important;--material-tint-opacity:.35 !important}" +
        ".shadow-dock-drop > div[aria-hidden]:first-child{backdrop-filter:blur(" + dock + "px) saturate(" + (extra ? 2 : 1.4) + ") !important;-webkit-backdrop-filter:blur(" + dock + "px) saturate(" + (extra ? 2 : 1.4) + ") !important}";
    }
    if (k === "low") return "html:root{--wallpaper-blur:0px !important;--material-blur:0px !important;--window-background-blur:0px !important;--material-tint-opacity:.85 !important;--window-background-tint-opacity:.9 !important}" +
      "*,*::before,*::after{backdrop-filter:none !important;-webkit-backdrop-filter:none !important}" +
      ".shadow-dock-drop > div[aria-hidden]:first-child{background-color:rgba(0,0,0,.55) !important}" +
      '[class*="umbrel-fade-scroller"],[class*="wallpaper-fade-scroller"]{mask-image:none !important;-webkit-mask-image:none !important}' +
      '.umbrel-window-shadow,[class*="drop-shadow"]{box-shadow:none !important;filter:none !important}' + SNAP;
    if (k === "medium") return glass(8, 6, 4) + SNAP;
    if (k === "high") return glass(40, 20, 4.5);
    if (k === "max") return glass(60, 40, 30, true) + "html:root:not([data-studio-login]){--wallpaper-blur:6px !important}";
    return "";
  }
  function speedPresetApply(p) {
    var k = p && p.presets ? p.presets[p.pi || 0] : null, st = document.getElementById("studio-bench-preset");
    var css = k ? speedPresetCss(k) : "";
    if (!css) { if (st) st.remove(); return; }
    if (!st) { st = document.createElement("style"); st.id = "studio-bench-preset"; }
    st.textContent = css; (document.head || document.documentElement).appendChild(st);    // last, so it wins
  }
  function speedIntroFor(p) {     // the opening animation as the preset wants it, set before that preset's first load
    var k = p.presets ? p.presets[p.pi || 0] : "current";
    try {
      if (k === "low") localStorage.setItem("umbrel-studio-intro", "off");
      else if (k === "current") { if (p.introWas === "off") localStorage.setItem("umbrel-studio-intro", "off"); else localStorage.removeItem("umbrel-studio-intro"); }
      else localStorage.removeItem("umbrel-studio-intro");
    } catch (e) {}
  }
  function speedBegin(presets, full, asked) {
    var was = null; try { was = localStorage.getItem("umbrel-studio-intro"); } catch (e) {}
    var p = { at: Date.now(), i: 0, loads: [], presets: presets.length ? presets : ["current"], pi: 0, full: !!full, introWas: was,
              sid: Math.random().toString(36).slice(2, 10), asked: asked || null };
    speedIntroFor(p); speedSave(p); speedGoHome();
  }
  function speedEnd(p) {         // after the last preset: everything back as it was
    speedAwake(false);
    try { if (p.introWas === "off") localStorage.setItem("umbrel-studio-intro", "off"); else localStorage.removeItem("umbrel-studio-intro"); } catch (e) {}
    speedPresetApply(null);
  }
  function speedStart() {
    var picks = {}, full = { on: true };
    picks.current = true;
    var boxes = SPEED_PRESETS.map(function (pr) {
      var b = el("input", { type: "checkbox", class: "studio-speed-preset", value: pr[0], checked: picks[pr[0]] ? "checked" : null });
      b.addEventListener("change", function () { picks[pr[0]] = b.checked; est(); });
      return el("label", { class: "studio-speed-item" }, [b, el("span", {}, [el("b", { text: pr[1] }), el("span", { class: "studio-sub", text: " " + pr[2] })])]);
    });
    var all = el("button", { type: "button", class: "studio-btn studio-btn-sm studio-speed-all", text: "Select all", onclick: function () {
      [].forEach.call(document.querySelectorAll(".studio-speed-preset"), function (b) { b.checked = true; picks[b.value] = true; }); est(); } });
    var fullBox = el("input", { type: "checkbox", class: "studio-speed-full", checked: "checked" });
    fullBox.addEventListener("change", function () { full.on = fullBox.checked; est(); });
    var note = el("div", { class: "studio-sub studio-speed-est" });
    function chosen() { return SPEED_PRESETS.map(function (x) { return x[0]; }).filter(function (k) { return picks[k]; }); }
    function est() { var n = chosen().length; note.textContent = n ? "About " + n * (full.on ? 8 : 3) + " minutes. The dashboard reloads and opens menus and apps by itself: leave it alone until the results show. Your settings are not changed." : "Pick at least one preset."; }
    est();
    var go = el("button", { type: "button", class: "studio-btn studio-btn-gold studio-speed-go", text: "Run", onclick: function () {
      var ps = chosen(); if (!ps.length) return;
      closeSmall(); speedBegin(ps, full.on);
    } });
    var apps = el("button", { type: "button", class: "studio-btn studio-speed-go-apps", text: "Run in my apps", onclick: function () {
      var ps = chosen(); if (!ps.length) return;
      api("POST", "/harrbor/speedtest/ask", JSON.stringify({ presets: ps, full: full.on }), "application/json").then(function () {
        say(note, "Asked: every open Harrbor app runs these presets once (apps opened in the next 15 minutes too). Press Results when they are done.");
      }).catch(function (e) { say(note, e.message, true); });
    } });
    smallWindow("Speed test", "Pick the effect presets to measure; each runs the whole test. Presets are applied for the test only.",
      el("div", {}, [el("div", { class: "studio-speed-list" }, boxes), el("div", { class: "studio-speed-savebar" }, [all]),
        el("label", { class: "studio-speed-item" }, [fullBox, el("span", { text: "Every menu, with their sub-menus (about 5 more minutes per preset)" })]),
        note, el("div", { class: "studio-speed-savebar" }, [go, apps])]));
  }
  // kit 2.33: "Run in my apps": the server keeps one request for 15 minutes; every open Harrbor app checks for it
  // (when it starts and every 30 s while shown) and runs the test once, without asking. Results land in Results.
  function speedAskApps(status) { speedStart(); }
  function speedCheckAsk() {
    if (!IN_HARRBOR || speedPlan() || document.hidden) return;
    api("GET", "/harrbor/speedtest/ask").then(function (j) {
      var a = j && j.ask, done = "";
      if (!a || !a.id) return;
      try { done = localStorage.getItem("harrbor-speedtest-done") || ""; } catch (e) {}
      if (done === a.id) return;
      try { localStorage.setItem("harrbor-speedtest-done", a.id); } catch (e) {}
      speedBegin(Array.isArray(a.presets) ? a.presets : ["current"], a.full !== false, a.id);
    }).catch(function () {});
  }
  // each round loads the home page: elsewhere (Settings, an app page) the dock is covered and "ready" would never come
  function speedGoHome() { if (location.pathname === "/" && !location.search) location.reload(); else location.href = location.origin + "/"; }
  function speedFrames(ms, during) {
    return new Promise(function (done) {
      var t = [], start = performance.now();
      function f(now) { t.push(now); if (now - start < ms) requestAnimationFrame(f); else finish(); }
      function finish() {
        var iv = []; for (var i = 1; i < t.length; i++) iv.push(t[i] - t[i - 1]);
        var dur = (t[t.length - 1] - t[0]) || 1, slow = iv.filter(function (x) { return x > 25; }).length;
        done({ fps: Math.round((iv.length / dur) * 1000 * 10) / 10, slow: iv.length ? Math.round(slow / iv.length * 1000) / 10 : 0,
               worst: Math.round(Math.max.apply(null, iv.concat([0]))) });
      }
      requestAnimationFrame(f);
      if (during) setTimeout(during, 30);
    });
  }
  function speedGlass() {      // 48 translucent blurred cards gliding over the wallpaper, like the dashboard's widgets
    var layer = el("div", { style: "position:fixed;inset:0;z-index:2147483646;pointer-events:none;overflow:hidden" });
    for (var i = 0; i < 48; i++) {
      var c = el("div", { style: "position:absolute;width:180px;height:120px;border-radius:18px;background:rgba(255,255,255,.08);" +
        "backdrop-filter:blur(24px) saturate(160%);-webkit-backdrop-filter:blur(24px) saturate(160%);box-shadow:0 8px 24px rgba(0,0,0,.25);" +
        "left:" + ((i % 8) * 12) + "%;top:" + (Math.floor(i / 8) * 15) + "%;transition:transform 1.8s ease-in-out;transform:translate(0,0)" });
      layer.appendChild(c);
    }
    document.body.appendChild(layer);
    layer.getBoundingClientRect();
    return { go: function () { [].forEach.call(layer.children, function (c, i) { c.style.transform = "translate(" + (i % 2 ? 160 : -160) + "px," + (i % 3 ? 90 : -90) + "px) rotate(" + (i % 5 - 2) * 3 + "deg)"; }); },
             remove: function () { layer.remove(); } };
  }
  function speedBuild() {      // building and laying out a large page, five times (scripting + layout speed)
    var t0 = performance.now();
    for (var r = 0; r < 5; r++) {
      var host = el("div", { style: "position:fixed;left:-9999px;top:0;width:800px" });
      for (var i = 0; i < 2000; i++) host.appendChild(el("div", { class: "studio-row", text: "Row " + i + " " + Math.random().toString(36).slice(2) }));
      document.body.appendChild(host); host.getBoundingClientRect().height; host.remove();
    }
    return Math.round(performance.now() - t0);
  }
  function speedLoad() {
    var nav = (performance.getEntriesByType && performance.getEntriesByType("navigation")[0]) || {};
    var fcp = ((performance.getEntriesByType && performance.getEntriesByType("paint")) || []).filter(function (e) { return e.name === "first-contentful-paint"; })[0];
    return { ttfb: Math.round(nav.responseStart || 0), dom: Math.round(nav.domContentLoadedEventEnd || 0), load: Math.round(nav.loadEventEnd || 0),
             fcp: fcp ? Math.round(fcp.startTime) : null };
  }
  function speedWaitDock(max) {
    return new Promise(function (done) {
      var t0 = performance.now();
      (function look() {
        if (dialDock()) return done(Math.round(performance.now()));
        if (performance.now() - t0 > max) return done(null);     // no dock: no "ready" figure (a timeout would skew the median)
        setTimeout(look, 50);
      })();
    });
  }
  // kit 2.33: keep the screen on while the test runs (a phone would lock after its timeout: input is what keeps it
  // awake, and the test presses nothing). Taken again after each reload and when the page shows again.
  var speedLock = null, speedRunning = false;
  var speedVideo = null, speedDialogs = null;
  function speedAwake(on) {
    speedRunning = on;
    // while the test runs, a page question can never be answered yes: confirm says Cancel, prompt gives nothing,
    // alert is skipped (they would also stop the test until someone presses a button)
    if (on && !speedDialogs) {
      speedDialogs = { c: window.confirm, p: window.prompt, a: window.alert };
      window.confirm = function () { return false; }; window.prompt = function () { return null; }; window.alert = function () {};
    } else if (!on && speedDialogs) { window.confirm = speedDialogs.c; window.prompt = speedDialogs.p; window.alert = speedDialogs.a; speedDialogs = null; }
    try {     // and a tiny muted video playing in a corner: browsers keep the screen on while a video plays
      if (!on && speedVideo) { speedVideo.pause(); speedVideo.remove(); speedVideo = null; }
      if (on && !speedVideo) {
        speedVideo = el("video", { muted: "", loop: "", playsinline: "", "aria-hidden": "true", class: "studio-awake",
          style: "position:fixed;right:0;bottom:0;width:2px;height:2px;opacity:.01;pointer-events:none;z-index:-1" },
          [el("source", { src: "/studio/keepawake.webm", type: "video/webm" }), el("source", { src: "/studio/keepawake.mp4", type: "video/mp4" })]);
        speedVideo.muted = true; document.body.appendChild(speedVideo);
        var pl = speedVideo.play(); if (pl && pl.catch) pl.catch(function () {});
      }
    } catch (e) {}
    try {
      if (!on) { if (speedLock) speedLock.release(); speedLock = null; return; }
      if (navigator.wakeLock && !speedLock) navigator.wakeLock.request("screen").then(function (l) { speedLock = l; l.addEventListener("release", function () { speedLock = null; }); }).catch(function () {});
    } catch (e) {}
  }
  document.addEventListener("visibilitychange", function () { if (document.visibilityState === "visible" && (speedPlan() || speedRunning)) speedAwake(true); });
  function speedRound(plan) {
    speedAwake(true);
    speedPresetApply(plan);
    var lcp = 0;
    try { new PerformanceObserver(function (l) { l.getEntries().forEach(function (e) { lcp = Math.max(lcp, e.startTime); }); }).observe({ type: "largest-contentful-paint", buffered: true }); } catch (e) {}
    // kit 2.33: the opening animation and logo play over the first 3 s of every load; their frames are measured too
    var opening = speedFrames(3000, function () {}), intro = !!document.getElementById("studio-intro");
    speedWaitDock(20000).then(function (ready) {
      return opening.then(function (op) { return [ready, op]; });
    }).then(function (pair) {
      var ready = pair[0], op = pair[1];
      setTimeout(function () {               // a moment after the dock appears, so the page has settled
        var r = speedLoad(); r.ready = ready; r.lcp = lcp ? Math.round(lcp) : null;
        r.open_fps = op.fps; r.open_slow = op.slow; r.open_worst = op.worst; r.intro = intro;
        plan.loads.push(r); plan.i++;
        if (plan.i < SPEED_ROUNDS) { speedSave(plan); setTimeout(speedGoHome, 400); return; }
        speedSave(null);
        speedFinal({ loads: plan.loads, plan: plan });
      }, 1500);
    });
  }
  // kit 2.33: the rest of the test, one step after another; a step that fails is left out, the others still count
  function speedStep(res, name, fn) {
    return function () {
      return Promise.resolve().then(fn).then(function (v) { res[name] = v; }, function () { res[name] = null; });
    };
  }
  function speedNext() { return new Promise(function (d) { requestAnimationFrame(function () { requestAnimationFrame(function () { d(); }); }); }); }
  function speedWait(ms) { return new Promise(function (d) { setTimeout(d, ms); }); }
  // frames from now until `until` settles (or max ms): how long it took and how smooth it was meanwhile
  function speedFramesUntil(start, until, max) {
    return new Promise(function (done) {
      var t = [], t0 = performance.now(), over = false, end = 0;
      until.then(function () { if (!end) end = performance.now(); over = true; }, function () { over = true; });
      setTimeout(function () { over = true; }, max);
      function f(now) { t.push(now); if (!over) requestAnimationFrame(f); else finish(); }
      function finish() {
        var iv = []; for (var i = 1; i < t.length; i++) iv.push(t[i] - t[i - 1]);
        var dur = (t[t.length - 1] - t[0]) || 1, slow = iv.filter(function (x) { return x > 25; }).length;
        done({ ms: end ? Math.round(end - t0) : null, fps: Math.round((iv.length / dur) * 1000 * 10) / 10,
               slow: iv.length ? Math.round(slow / iv.length * 1000) / 10 : 0, worst: Math.round(Math.max.apply(null, iv.concat([0]))) });
      }
      start(); requestAnimationFrame(f);
    });
  }
  // kit 2.33: Umbrel's own menus (the main ones; Studio's panel is the backup). "ms" is until the menu has finished
  // drawing and animating (the page stops changing for a quarter of a second); fps is how smooth it was meanwhile.
  function speedSettle(max) {
    return new Promise(function (done) {
      var t0 = performance.now(), last = t0, seen = false;
      var mo = new MutationObserver(function () { last = performance.now(); seen = true; });
      mo.observe(document.body, { childList: true, subtree: true, attributes: true, characterData: true });
      (function chk() {
        var now = performance.now();
        if ((seen && now - last > 250) || now - t0 > max) { mo.disconnect(); done(seen ? Math.round(last - t0) : null); }
        else setTimeout(chk, 50);
      })();
    });
  }
  function speedUi(act) {
    var settle, fin, until = new Promise(function (r) { fin = r; }), visMs = null, t0 = 0;
    return speedFramesUntil(function () {
      t0 = performance.now();
      speedNext().then(function () { visMs = Math.max(0, Math.round(performance.now() - t0)); });
      settle = speedSettle(4000); settle.then(fin); act();
    }, until, 5000)
      .then(function (f) { return settle.then(function (ms) { f.ms = ms; f.vis = visMs; return f; }); });
  }
  function umDialog() { var d = document.querySelectorAll('[role="dialog"]'); return d.length ? d[d.length - 1] : null; }
  function umRow(label) {
    var d = umDialog(); if (!d) return null;
    return [].filter.call(d.querySelectorAll("a, button"), function (x) { return x.textContent.trim().indexOf(label) === 0; })[0] || null;
  }
  function umEscape() { document.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", code: "Escape", keyCode: 27, bubbles: true })); }
  function umBack() { if (/[?&]dialog=/.test(location.search) || location.pathname !== "/settings") history.back(); else umEscape(); }
  // kit 2.33: every menu, the way a person opens them: Umbrel's Settings and each row in it (also the ones Studio hides,
  // shown for the test only), and inside each one its tabs, drop-downs and further menus, three levels deep; the
  // Harrbor classic window; the dock's App Store, Files and Live usage; Studio's panel and all its tabs. Only things
  // that open a menu are pressed (rows with an arrow, tabs, drop-downs, Studio's rows and pills): never switches,
  // and never anything that changes, saves, removes, restarts or signs out. Each menu is closed again afterwards.
  // kit 2.33: never pressed, even as a row with an arrow: a few rows act straight away (Harrbor backups' Disconnect
  // asks first, a version's Restore opens a password form), so their titles are kept out whatever they look like
  var MENU_SKIP = /terminal|support|help|factory|log ?out|restart|shut ?down|reboot|disconnect|forget|restore|wipe|erase|delete|remove|uninstall|revoke|reset|back ?up now|sign ?out/i;
  var MENU_DANGER = /delete|remove|uninstall|reset|erase|format|restore|stop|disable|turn (off|on)|update now|install|build|download|upload|save|apply|confirm|^run|play|copy|generate|create|^add|connect|revoke|send|test|enable|sign|back ?up now|share|eject|mount|rename|repair|migrate|transfer|check for/i;
  function menuLayers() {
    return [].filter.call(document.querySelectorAll('[role="dialog"], [role="menu"], [role="listbox"], .studio-overlay'), function (x) { return x.getClientRects().length > 0; });
  }
  function menuState() { var l = menuLayers(); return { url: location.pathname + location.search, n: l.length, top: l[l.length - 1] || null }; }
  function menuLabel(x) {       // the row's title: its first piece of text (not the description under it)
    var h = x.querySelector("h1, h2, h3, h4, .studio-label, .studio-row-title"), t = h && h.textContent;
    if (!t) { var w = document.createTreeWalker(x, NodeFilter.SHOW_TEXT), n; while ((n = w.nextNode())) if (n.nodeValue.trim()) { t = n.nodeValue; break; } }
    return (t || x.getAttribute("aria-label") || "").replace(/\s+/g, " ").trim().slice(0, 40);
  }
  function menuItems(c, noTabs) {
    return [].filter.call(c.querySelectorAll('button, a, [role="button"], [role="tab"], [role="menuitem"]'), function (x) {
      if (!x.getClientRects().length || x.getAttribute("role") === "switch" || x.closest('[role="switch"]') || x.disabled) return false;
      if (x.closest("form") && x.closest("form").querySelector('input[type="password"]')) return false;   // sign-in and secret forms
      var label = menuLabel(x); if (!label || MENU_SKIP.test(label)) return false;
      if (x.getAttribute("role") !== "tab" && MENU_SKIP.test(x.textContent || "")) return false;   // e.g. a version row whose button says Restore
      var role = x.getAttribute("role") || "", href = x.getAttribute("href") || "";
      var tab = role === "tab" && x.getAttribute("aria-selected") !== "true" && !x.classList.contains("is-active");
      if (role === "tab" && (noTabs || !tab)) return false;
      var pop = /menu|listbox|true|dialog/.test(x.getAttribute("aria-haspopup") || "");
      var chev = !!x.querySelector('path[d^="m9 18 6-6-6-6"]');
      var studio = x.hasAttribute("data-studio-row") || x.hasAttribute("data-studio-pill");
      var dlg = /^\/settings\?dialog=/.test(href) && !/logout|restart|shutdown/.test(href);
      if (x.tagName === "A" && href && !dlg && !chev) return false;      // links (other sites, downloads, app pages) are not menus
      if (!(tab || pop || chev || studio || dlg)) return false;
      if (!chev && !studio && !tab && !pop && MENU_DANGER.test(label)) return false;
      if (role === "menuitem" && !pop) return false;                     // a menu's own choices change things: only submenus open
      return true;
    });
  }
  function menuClose(before) {
    var tries = 0;
    return (function again() {
      var now = menuState();
      if (now.url === before.url && now.n <= before.n) return speedWait(300);
      if (tries++ > 3) return speedWait(300);
      if (now.url !== before.url) history.back();
      else {
        var top = now.top, x = top && top.querySelector(".studio-sheet-x, .studio-nx, .studio-x:not(.studio-help-btn)");
        if (top && /menu|listbox/.test(top.getAttribute("role") || "")) umEscape(); else if (x) x.click(); else umEscape();
      }
      return speedWait(700).then(again);
    })();
  }
  // Umbrel redraws its windows after a menu closes, so each item is looked up again (by its title) just before it is
  // pressed, inside the window as it is now (getC finds that window again too)
  function menuCrawl(getC, depth, path, ctx, noTabs) {
    var c0 = typeof getC === "function" ? getC() : getC, find = typeof getC === "function" ? getC : function () { return c0; };
    if (!c0) return Promise.resolve();
    var keys = [], count = {};
    menuItems(c0, noTabs).forEach(function (x) { var l = menuLabel(x); count[l] = (count[l] || 0) + 1; keys.push([l, count[l] - 1]); });
    return keys.reduce(function (p, key) {
      return p.then(function () {
        if (performance.now() > ctx.until || ctx.out.length >= 160) return;
        var c = find(); if (!c || !document.contains(c)) return;
        var x = menuItems(c, noTabs).filter(function (y) { return menuLabel(y) === key[0]; })[key[1]];
        if (!x) return;
        var name = (path ? path + " \u203a " : "") + key[0] + (key[1] ? " (" + (key[1] + 1) + ")" : "");
        if (ctx.seen[name]) return;
        ctx.seen[name] = 1;
        var before = menuState(), isTab = x.getAttribute("role") === "tab";
        return speedUi(function () { x.click(); }).then(function (f) {
          ctx.out.push({ n: name.slice(0, 90), ms: f.ms, vis: f.vis, fps: f.fps, w: f.worst });
          var now = menuState(), opened = now.url !== before.url || now.n > before.n;
          var depthN = before.n, sub = opened ? function () { var l = menuLayers(); return l[depthN] ? l[l.length - 1] : null; } : (isTab ? find : null);
          return (depth < ctx.depth && sub ? menuCrawl(sub, depth + 1, name, ctx, isTab) : Promise.resolve()).then(function () { return opened ? menuClose(before) : null; });
        });
      });
    }, Promise.resolve());
  }
  function speedUmbrel(res) {
    var dockA = function (href) { return document.querySelector('.shadow-dock-drop a[href="' + href + '"]'); };
    if (!dockA("/settings")) return Promise.resolve(null);
    var full = !(res.plan && res.plan.full === false);    // quick: Settings' rows and Studio's tabs only, no sub-menus
    var out = {}, ctx = { out: [], seen: {}, until: performance.now() + 420000, depth: full ? 3 : 1 };
    var lay = config.layout || (config.layout = {}), hadAll = lay.umbrelAll;
    var umbrelSettings = function () { return [].filter.call(document.querySelectorAll('[role="dialog"]'), function (x) { return !x.closest(".studio-overlay") && x.getClientRects().length; })[0]; };
    return speedUi(function () { dockA("/settings").click(); }).then(function (f) {
      out.settings = f; lay.umbrelAll = true; umbrelTidy();            // the hidden rows too, for the test only
      return speedWait(800);
    }).then(function () {       // scrolling the Settings list
      var d = umbrelSettings(), box = d && [d].concat([].slice.call(d.querySelectorAll("*"))).filter(function (x) { return x.scrollHeight > x.clientHeight + 80 && /auto|scroll/.test(getComputedStyle(x).overflowY); })[0];
      if (!box) return;
      var max = box.scrollHeight - box.clientHeight, t0 = 0;
      return speedFrames(1200, function () {
        (function step(now) { if (!t0) t0 = now; var k = Math.min(1, (now - t0) / 1000); box.scrollTop = max * k; if (k < 1) requestAnimationFrame(step); })(performance.now());
      }).then(function (f) { out.scroll = f; box.scrollTop = 0; return speedWait(400); });
    }).then(function () {       // every row of Settings, and everything inside them
      return menuCrawl(umbrelSettings, 1, "Settings", ctx);
    }).then(function () {       // Harrbor classic (a hidden Studio window)
      var before = menuState();
      return speedUi(function () { openNative("classic"); }).then(function (f) {
        ctx.out.push({ n: "Settings \u203a Harrbor classic (hidden)", ms: f.ms, vis: f.vis, fps: f.fps, w: f.worst });
        var now = menuState();
        return (now.n > before.n && full ? menuCrawl(now.top, 2, "Settings \u203a Harrbor classic", ctx) : Promise.resolve()).then(function () { return menuClose(before); });
      });
    }).then(function () {
      lay.umbrelAll = hadAll; umbrelTidy();
      var close = umbrelSettings() && [].filter.call(umbrelSettings().querySelectorAll("button"), function (x) { return x.textContent.trim() === "Close"; })[0];
      return speedUi(function () { if (close) close.click(); else history.back(); }).then(function (f) { out.close = f; return speedWait(700); });
    }).then(function () {       // the dock's other windows: App Store (pictures and lists), Files, Live usage (live charts)
      return [["/app-store", "store", "App Store"], ["/files", "files", "Files"], ["/?dialog=live-usage", "usage", "Live usage"]].reduce(function (p, d) {
        return p.then(function () {
          var a = dockA(d[0]); if (!a) return;
          var before = menuState();
          return speedUi(function () { a.click(); }).then(function (f) {
            out[d[1]] = f; ctx.out.push({ n: "Dock \u203a " + d[2], ms: f.ms, vis: f.vis, fps: f.fps, w: f.worst });
            return menuClose(before).then(function () { return speedWait(500); });
          });
        });
      }, Promise.resolve());
    }).then(function () {       // Studio's panel and all its tabs (and the menus in them)
      var before = menuState();
      return speedUi(function () { openStudio("visuals"); }).then(function (f) {
        ctx.out.push({ n: "Studio panel", ms: f.ms, vis: f.vis, fps: f.fps, w: f.worst });
        var now = menuState();
        return menuCrawl(now.top || document.body, full ? 2 : 0, "Studio", ctx).then(function () { closeStudio(); return speedWait(600); });
      });
    }).then(function () {
      if (!out.sub && ctx.out.length) {
        var rows = ctx.out.filter(function (m) { return m.n.indexOf("Settings \u203a ") === 0; });
        if (rows.length) out.sub = { ms: median(rows.map(function (x) { return x.ms; })), fps: median(rows.map(function (x) { return x.fps; })),
                                     worst: Math.max.apply(null, rows.map(function (x) { return x.w; })) };
      }
      res.menus = ctx.out;
      var tries = 0;
      return (function home() {     // back on the home page with the dock showing before the next steps
        if ((location.pathname === "/" && !/[?&]dialog=/.test(location.search) && dialDock()) || tries++ > 3) return speedWait(500).then(function () { return out; });
        history.back(); return speedWait(900).then(home);
      })();
    }, function (e) { lay.umbrelAll = hadAll; umbrelTidy(); throw e; });
  }
  function speedTabs() {     // switching Studio's tabs: time until the new tab has drawn
    var tabs = ["layout", "optimize", "updates", "apps", "visuals"], ms = [];
    openStudio("visuals");
    return speedWait(700).then(function next() {
      if (!tabs.length) { closeStudio(); return speedWait(500).then(function () { return median(ms); }); }
      var t = tabs.shift(), t0 = performance.now();
      openStudio(t);
      return speedNext().then(function () { ms.push(Math.round(performance.now() - t0)); return speedWait(300); }).then(next);
    });
  }
  function speedApps(res) {   // apps opening in windows, switching between them, and the dashboard with them open
    if (!windowsOn()) return Promise.resolve(null);
    return (Object.keys(appLinks).length ? Promise.resolve(appLinks) : refreshAppLinks(true).catch(function () { return appLinks; })).then(function () {
      var seen = {}, list = Object.keys(appLinks).map(function (k) { return windowTarget(appLinks[k]); })
        .filter(function (t) { if (!t || t.port || seen[t.id]) return false; seen[t.id] = 1; return true; });
      var pref = ["immich", "nextcloud", "howlesh-foto-scale"];
      list.sort(function (a, b) { var x = pref.indexOf(a.id), y = pref.indexOf(b.id); return (x < 0 ? 99 : x) - (y < 0 ? 99 : y); });
      list = list.slice(0, 3);
      if (!list.length) return null;
      wins.slice().forEach(function (w) { wmClose(w, true); });
      var opens = [], opened = [];
      return list.reduce(function (p, t) {
        return p.then(function () {
          var w = null, loaded = new Promise(function (ok) {
            var hook = setInterval(function () {
              if (!w || !w.frame) return;
              clearInterval(hook);
              var prev = w.frame.onload;
              w.frame.onload = function () { if (prev) prev.apply(this, arguments); ok(); };
            }, 0);
          });
          return speedFramesUntil(function () { w = wmOpen(t); }, loaded, 20000).then(function (r) { opens.push(r); opened.push(w); return speedWait(800); });
        });
      }, Promise.resolve()).then(function () {
        var sw = [];
        return opened.reduce(function (p, w) {
          return p.then(function () { var t0 = performance.now(); wmShow(w); return speedNext().then(function () { sw.push(Math.round(performance.now() - t0)); return speedWait(400); }); });
        }, Promise.resolve()).then(function () {
          var t0 = performance.now(); wmHide();
          return speedNext().then(function () { res.apps_home_ms = Math.round(performance.now() - t0); return speedWait(600); });
        }).then(function () {
          var g = speedGlass();
          return speedFrames(2000, g.go).then(function (f) { g.remove(); res.multi_glass = f; });
        }).then(function () {
          return speedFrames(1300, function () { openStudio("visuals"); }).then(function (f) { res.multi_panel = f; closeStudio(); return speedWait(600); });
        }).then(function () {
          opened.forEach(function (w) { wmClose(w, true); });
          if (history.state && history.state.studioWin) { try { history.replaceState(Object.assign({}, history.state, { studioWin: 0 }), ""); } catch (e) {} }
          return { n: opened.length, ids: list.map(function (t) { return t.id; }).join(","),
                   open_ms: median(opens.map(function (o) { return o.ms; })), open_max: Math.max.apply(null, opens.map(function (o) { return o.ms || 0; })),
                   fps: median(opens.map(function (o) { return o.fps; })), slow: median(opens.map(function (o) { return o.slow; })),
                   worst: Math.max.apply(null, opens.map(function (o) { return o.worst; })), switch_ms: median(sw) };
        });
      });
    });
  }
  function speedFinal(res) {
    var g;
    speedAwake(true);
    [speedStep(res, "umbrel", function () { return speedUmbrel(res); }),
     speedStep(res, "panel_open", function () { return speedFrames(1300, function () { openStudio("visuals"); }); }),
     speedStep(res, "panel_close", function () { return speedFrames(900, function () { closeStudio(); }); }),
     speedStep(res, "tab_ms", speedTabs),
     speedStep(res, "dial_open", function () { return speedWait(400).then(function () {
       var t0 = 0, visMs = null;
       return speedFrames(1200, function () {
         t0 = performance.now();
         dialOpen();
         speedNext().then(function () { visMs = Math.max(0, Math.round(performance.now() - t0)); });
       }).then(function (f) { if (f) f.vis = visMs; return f; });
     }); }),
     speedStep(res, "dial_close", function () { return speedFrames(900, function () { dialClose(); }).then(function (f) { return speedWait(400).then(function () { return f; }); }); }),
     speedStep(res, "glass", function () { g = speedGlass(); return speedFrames(2000, g.go).then(function (f) { g.remove(); return f; }); }),
     speedStep(res, "apps", function () { return speedApps(res); }),
     speedStep(res, "build_ms", speedBuild)
    ].reduce(function (p, step) { return p.then(step); }, Promise.resolve()).then(function () { speedFinish(res); });
  }
  function median(a) { a = a.filter(function (x) { return typeof x === "number" && x > 0; }).sort(function (x, y) { return x - y; }); return a.length ? a[Math.floor((a.length - 1) / 2)] : null; }
  function median0(a) { a = a.filter(function (x) { return typeof x === "number" && x >= 0; }).sort(function (x, y) { return x - y; }); return a.length ? a[Math.floor((a.length - 1) / 2)] : null; }
  function speedFinish(res) {
    var e = speedEngine(), L = res.loads.slice(1).length ? res.loads.slice(1) : res.loads;   // the first load is a warm-up
    var sum = { engine: e.engine, family: e.family, platform: e.platform, app: e.app, at: Math.floor(Date.now() / 1000),
      screen: screen.width + "x" + screen.height + "@" + (window.devicePixelRatio || 1),
      load_ready: median(L.map(function (x) { return x.ready; })), load_fcp: median(L.map(function (x) { return x.fcp; })),
      load_lcp: median(L.map(function (x) { return x.lcp; })), load_dom: median(L.map(function (x) { return x.dom; })),
      load_ttfb: median(L.map(function (x) { return x.ttfb; })),
      build_ms: res.build_ms, raw: { loads: res.loads } };
    function put(prefix, f) { if (f) { sum[prefix + "_fps"] = f.fps; sum[prefix + "_slow"] = f.slow; sum[prefix + "_worst"] = f.worst; } }
    put("open", { fps: median(L.map(function (x) { return x.open_fps; })), slow: median(L.map(function (x) { return x.open_slow; })),
                  worst: Math.max.apply(null, L.map(function (x) { return x.open_worst || 0; })) });
    sum.intro = L.some(function (x) { return x.intro; }) ? "on" : "off";
    var u = res.umbrel || {};
    function putU(prefix, f) { if (f) { sum[prefix + "_ms"] = f.ms; sum[prefix + "_fps"] = f.fps; sum[prefix + "_worst"] = f.worst; } }
    putU("um_settings", u.settings); putU("um_sub", u.sub); putU("um_close", u.close); putU("um_store", u.store); putU("um_usage", u.usage); putU("um_files", u.files);
    var mm = res.menus || [];
    if (mm.length) {
      var slowest = mm.reduce(function (a, b) { return (b.ms || 0) > (a.ms || 0) ? b : a; });
      sum.menus_n = mm.length; sum.menu_visible_ms = median0(mm.map(function (x) { return typeof x.vis === "number" ? x.vis : null; }));
      sum.menu_ms = median(mm.map(function (x) { return x.ms; })); sum.menu_max = slowest.ms; sum.menu_max_name = slowest.n.slice(0, 120);
      sum.menu_fps = median(mm.map(function (x) { return x.fps; })); sum.menu_worst = Math.max.apply(null, mm.map(function (x) { return x.w || 0; }));
      sum.menus = mm;
    }
    if (u.scroll) { sum.um_scroll_fps = u.scroll.fps; sum.um_scroll_slow = u.scroll.slow; sum.um_scroll_worst = u.scroll.worst; }
    put("panel", res.panel_open);
    if (res.panel_open && res.panel_close) sum.panel_worst = Math.max(res.panel_open.worst, res.panel_close.worst);
    sum.tab_ms = res.tab_ms;
    sum.dial_ms = res.dial_open && typeof res.dial_open.vis === "number" ? res.dial_open.vis : null;
    put("dial", res.dial_open);
    if (res.dial_open && res.dial_close) sum.dial_worst = Math.max(res.dial_open.worst, res.dial_close.worst);
    put("glass", res.glass);
    var a = res.apps;
    if (a) {
      sum.apps_n = a.n; sum.apps_ids = a.ids; sum.app_open_ms = a.open_ms; sum.app_open_max = a.open_max;
      sum.app_open_fps = a.fps; sum.app_open_slow = a.slow; sum.app_open_worst = a.worst; sum.app_switch_ms = a.switch_ms;
      sum.apps_home_ms = res.apps_home_ms; put("multi_glass", res.multi_glass); put("multi_panel", res.multi_panel);
    }
    var pl = res.plan || {}, pk = pl.presets ? pl.presets[pl.pi || 0] : "current";
    sum.preset = (SPEED_PRESETS.filter(function (x) { return x[0] === pk; })[0] || [0, "Current"])[1];
    sum.mode = pl.full === false ? "quick" : "every menu"; sum.sid = pl.sid || "";
    var posted = api("POST", "/harrbor/speedtest", JSON.stringify(sum), "application/json").catch(function () {});
    if (pl.presets && (pl.pi || 0) + 1 < pl.presets.length) {      // the next preset: its own clean loads
      var nx = Object.assign({}, pl, { at: Date.now(), i: 0, loads: [], pi: (pl.pi || 0) + 1 });
      speedIntroFor(nx); speedSave(nx);
      return posted.then(function () { setTimeout(speedGoHome, 600); });
    }
    speedEnd(pl);
    posted.then(function () { return pl.presets && pl.presets.length > 1 ? api("GET", "/harrbor/speedtest") : null; }).then(function (j) {
      var mine = j ? (j.runs || []).filter(function (r) { return r.sid && r.sid === pl.sid; }) : [];
      if (mine.length > 1) speedShow(mine, "This test: " + mine.length + " presets on " + e.engine + " (" + e.platform + ")");
      else speedShow([sum], "This run: " + e.engine + " on " + e.platform + " (" + e.app + ")" + (sum.preset !== "Current" ? ", preset " + sum.preset : ""));
    });
  }
  var SPEED_ROWS = [["#", "Loading"], ["load_ready", "Dashboard ready", "ms", -1], ["load_fcp", "First paint", "ms", -1], ["load_lcp", "Largest paint", "ms", -1],
    ["load_dom", "Page parsed", "ms", -1], ["open_fps", "Opening animation and logo", "fps", 1], ["open_slow", "  slow frames", "%", -1], ["open_worst", "  worst frame", "ms", -1],
    ["#", "Every menu (Umbrel's, Studio's, hidden ones, their sub-menus)"], ["menus_n", "Menus opened", "", 1], ["menu_visible_ms", "Time until visible (median)", "ms", -1], ["menu_ms", "Open a menu (median)", "ms", -1],
    ["menu_max", "  slowest menu", "ms", -1], ["menu_fps", "  smoothness (median)", "fps", 1], ["menu_worst", "  worst frame", "ms", -1],
    ["#", "Umbrel menus"], ["um_settings_ms", "Open Settings", "ms", -1], ["um_settings_fps", "  smoothness", "fps", 1], ["um_settings_worst", "  worst frame", "ms", -1],
    ["um_scroll_fps", "Scroll the Settings list", "fps", 1], ["um_scroll_worst", "  worst frame", "ms", -1],
    ["um_sub_ms", "Open a Settings menu (median)", "ms", -1], ["um_sub_fps", "  smoothness", "fps", 1], ["um_sub_worst", "  worst frame", "ms", -1],
    ["um_close_ms", "Close Settings", "ms", -1], ["um_store_ms", "Open the App Store", "ms", -1], ["um_store_fps", "  smoothness", "fps", 1], ["um_store_worst", "  worst frame", "ms", -1],
    ["um_files_ms", "Open Files", "ms", -1], ["um_usage_ms", "Open Live usage", "ms", -1], ["um_usage_fps", "  smoothness", "fps", 1],
    ["#", "Studio and the dock"], ["panel_fps", "Studio panel animation", "fps", 1], ["panel_slow", "  slow frames", "%", -1], ["panel_worst", "  worst frame", "ms", -1],
    ["tab_ms", "Switch a Studio tab", "ms", -1], ["dial_ms", "App dial time until visible", "ms", -1], ["dial_fps", "App dial opening", "fps", 1], ["dial_slow", "  slow frames", "%", -1], ["dial_worst", "  worst frame", "ms", -1],
    ["glass_fps", "Glass cards animation", "fps", 1], ["glass_slow", "  slow frames", "%", -1], ["glass_worst", "  worst frame", "ms", -1],
    ["#", "Apps in windows"], ["apps_n", "Apps opened", "", 1], ["app_open_ms", "Open an app (median)", "ms", -1], ["app_open_max", "  slowest app", "ms", -1],
    ["app_open_fps", "  smoothness while opening", "fps", 1], ["app_open_worst", "  worst frame", "ms", -1], ["app_switch_ms", "Switch between apps", "ms", -1],
    ["apps_home_ms", "Back to the dashboard", "ms", -1], ["multi_glass_fps", "Glass animation, apps open", "fps", 1], ["multi_glass_worst", "  worst frame", "ms", -1],
    ["multi_panel_fps", "Studio panel, apps open", "fps", 1], ["multi_panel_worst", "  worst frame", "ms", -1],
    ["#", "Scripting"], ["build_ms", "Build a large page", "ms", -1]];
  function speedCol(r) { return (r.bench ? r.bench + ": " : "") + r.family + " · " + r.platform + (/^Harrbor/.test(r.app) ? "" : " (browser)") + (r.preset && r.preset !== "Current" ? " · " + r.preset : ""); }
  function speedShow(runs, sub) {
    smallWindow("Speed test", sub + ". " + SPEED_NOTE, speedTables(runs));
  }
  var SPEED_NOTE = "Lower ms and higher fps are better; the best in each row is marked. Loads are the median of 3 repeat visits; a menu's time runs until it has finished opening.";
  function speedTables(runs) {
    var cols = runs.map(speedCol);
    var tbl = el("table", { class: "studio-speed" }, [el("tr", {}, [el("th", { text: "" })].concat(cols.map(function (c) { return el("th", { text: c }); })))]);
    SPEED_ROWS.forEach(function (row) {
      if (row[0] === "#") return tbl.appendChild(el("tr", { class: "studio-speed-group" }, [el("td", { colspan: String(runs.length + 1), text: row[1] })]));
      var vals = runs.map(function (r) { return r[row[0]]; }), nums = vals.filter(function (v) { return typeof v === "number"; });
      var best = nums.length > 1 ? (row[3] > 0 ? Math.max.apply(null, nums) : Math.min.apply(null, nums)) : null;
      tbl.appendChild(el("tr", {}, [el("td", { text: row[1] })].concat(vals.map(function (v) {
        return el("td", { class: v === best ? "is-best" : "", text: typeof v === "number" ? (v + " " + row[2]).trim() : "–" }); }))));
    });
    tbl.appendChild(el("tr", {}, [el("td", { text: "Engine" })].concat(runs.map(function (r) { return el("td", { class: "studio-speed-eng", text: r.engine + " · " + (r.screen || "") }); }))));
    var content = tbl, names = [];
    runs.forEach(function (r) { (r.menus || []).forEach(function (m) { if (names.indexOf(m.n) < 0) names.push(m.n); }); });
    if (names.length) {     // kit 2.33: each menu on its own: time to open (and smoothness), per engine
      var det = el("table", { class: "studio-speed studio-speed-menus" }, [el("tr", {}, [el("th", { text: "Menu (" + names.length + ")" })].concat(cols.map(function (c) { return el("th", { text: c }); })))]);
      names.forEach(function (n) {
        var ms = runs.map(function (r) { var m = (r.menus || []).filter(function (x) { return x.n === n; })[0]; return m || null; });
        var nums = ms.filter(function (m) { return m && typeof m.ms === "number"; }).map(function (m) { return m.ms; });
        var best = nums.length > 1 ? Math.min.apply(null, nums) : null;
        det.appendChild(el("tr", {}, [el("td", { text: n })].concat(ms.map(function (m) {
          return el("td", { class: m && m.ms === best ? "is-best" : "", text: m ? (typeof m.ms === "number" ? m.ms + " ms" : "–") + " · " + m.fps + " fps" : "–" }); }))));
      });
      content = el("div", {}, [tbl, el("div", { class: "studio-label studio-group-title", text: "Every menu" }), det]);
    }
    return content;
  }
  // kit 2.33: Results: compare any runs (the latest of each engine and device to start with), and keep runs as a named
  // benchmark (kept for good, unlike the last 40 runs) to compare against later, e.g. "Firefox, before the update"
  function speedResults(status) {
    var shownJson = "";
    function show(j) {
      var runs = (j.runs || []).slice().reverse(), saved = j.saved || [], latest = {};
      runs.forEach(function (r) { var k = r.family + "|" + r.platform + "|" + (/^Harrbor/.test(r.app) ? "app" : "browser") + "|" + (r.preset || "Current"); if (!latest[k]) latest[k] = r; });
      if (!runs.length && !saved.length) return say(status, "No speed tests yet: run one in each Harrbor.", true);
      var pick = {}; Object.keys(latest).forEach(function (k) { pick["r:" + latest[k].id] = true; });
      var area = el("div", {}), info = el("div", { class: "studio-sub" }), name = el("input", { class: "studio-text studio-speed-name", type: "text", maxlength: "60", placeholder: "Name, e.g. Firefox before the update" });
      function chosen() {
        var out = [];
        runs.forEach(function (r) { if (pick["r:" + r.id]) out.push(r); });
        saved.forEach(function (b) { (b.runs || []).forEach(function (r) { if (pick["b:" + b.id + ":" + r.id]) out.push(Object.assign({}, r, { bench: b.name })); }); });
        return out;
      }
      function draw() {
        var c = chosen(); area.textContent = "";
        area.appendChild(c.length ? speedTables(c) : el("div", { class: "studio-sub", text: "Tick runs below to compare them." }));
      }
      function when(t) { return t ? fmtMs(t * 1000) : ""; }
      function box(key, text) {
        var b = el("input", { type: "checkbox", class: "studio-speed-pick", checked: pick[key] ? "checked" : null });
        b.addEventListener("change", function () { pick[key] = b.checked; draw(); });
        return el("label", { class: "studio-speed-item" }, [b, el("span", { text: text })]);
      }
      var list = el("div", { class: "studio-speed-list" });
      if (runs.length) list.appendChild(el("div", { class: "studio-label studio-group-title", text: "Recent runs (the last 40)" }));
      runs.forEach(function (r) { list.appendChild(box("r:" + r.id, speedCol(r) + " · " + (r.app || "") + " · " + when(r.at))); });
      if (saved.length) list.appendChild(el("div", { class: "studio-label studio-group-title", text: "Saved benchmarks" }));
      saved.forEach(function (b) {
        list.appendChild(el("div", { class: "studio-speed-bench" }, [el("b", { text: b.name }), el("span", { class: "studio-sub", text: " " + when(b.at) + " " }),
          el("button", { type: "button", class: "studio-btn studio-btn-sm studio-speed-del", text: "Delete", onclick: function () {
            ask("Delete the saved benchmark \u201c" + b.name + "\u201d? Its runs stay in Recent runs while they are among the last 40.", "Delete").then(function (ok) {
              if (!ok) return;
              api("POST", "/harrbor/speedtest/delete", JSON.stringify({ id: b.id }), "application/json").then(function () { closeSmall(); speedResults(status); });
            });
          } })]));
        (b.runs || []).forEach(function (r) { list.appendChild(box("b:" + b.id + ":" + r.id, speedCol(r) + " · " + (r.app || "") + " · " + when(r.at))); });
      });
      var saveBtn = el("button", { type: "button", class: "studio-btn studio-btn-gold studio-speed-save", text: "Save ticked as benchmark", onclick: function () {
        var ids = runs.filter(function (r) { return pick["r:" + r.id]; }).map(function (r) { return r.id; });
        if (!ids.length) return say(info, "Tick one or more recent runs first.", true);
        if (!name.value.trim()) { name.focus(); return say(info, "Give the benchmark a name first.", true); }
        api("POST", "/harrbor/speedtest/save", JSON.stringify({ name: name.value.trim(), ids: ids }), "application/json").then(function () {
          closeSmall(); speedResults(status);
        }).catch(function (e) { say(info, e.message, true); });
      } });
      draw();
      var offN = offlineNoteEl();
      smallWindow("Speed test results", "Compare any runs, and save runs as a benchmark to compare against later. " + SPEED_NOTE,
        el("div", {}, [offN, area, list, el("div", { class: "studio-speed-savebar" }, [name, saveBtn]), info]));
    }
    var cached = menuCacheGet("speedtest", null);
    if (cached) { shownJson = JSON.stringify(cached); show(cached); }
    if (!studioOnline && cached) return;
    api("GET", "/harrbor/speedtest").then(function (j) {
      menuCacheSet("speedtest", j);
      if (JSON.stringify(j) !== shownJson) { if (shownJson) closeSmall(); show(j); }
    }).catch(function (e) { if (!shownJson) say(status, e.message, true); });
  }
  function closeSmall() { [].forEach.call(document.querySelectorAll(".studio-actpanel .studio-x"), function (b) { b.click(); }); }

  var hbTimer = null;
  function hbSize(n) { return n >= 1048576 ? (n / 1048576).toFixed(n >= 104857600 ? 0 : 1) + " MB" : Math.round(n / 1024) + " KB"; }
  function hbWhen(t) { return t ? fmtMs(t * 1000) : ""; }
  function renderApps(body, status) {
    body.appendChild(el("div", { class: "studio-section-head" }, [
      el("div", {}, [el("div", { class: "studio-h", text: "Harrbor apps" }),
        el("div", { class: "studio-sub", text: "The dashboard as a Windows and Android app, built on this server with the engine you pick below (Firefox or Chromium). Installed apps are notified when a new build is available." })])
    ]));
    var box = el("div", {}), offN = offlineNoteEl();
    if (offN) body.appendChild(offN);
    body.appendChild(box);
    if (IN_HARRBOR) body.appendChild(hbDevice(status));
    var opBox = el("div", { class: "studio-part", "data-part": "opening" });   // kit 2.25: it follows the app icon chosen here
    body.appendChild(opBox); renderOpening(opBox, status);
    var hbCached = menuCacheGet("harrbor", null), hbLoaded = false;
    load();
    function load() {
      if (!hbLoaded && hbCached && box.isConnected) draw(hbCached);
      if (!studioOnline && hbCached) return;
      api("GET", "/harrbor").then(function (j) {
        hbLoaded = true; menuCacheSet("harrbor", j);
        if (box.isConnected) draw(j);
      }).catch(function (err) {
        if (!hbCached) { box.textContent = ""; box.appendChild(el("div", { class: "studio-sub", text: "Could not load: " + err.message })); }
      });
    }
    function build(what) {
      say(status, "Starting the build...");
      api("POST", "/harrbor/build", JSON.stringify({ what: what }), "application/json")
        .then(function () { say(status, ""); setTimeout(load, 800); })
        .catch(function (err) { say(status, "Could not start: " + err.message, true); });
    }
    function setting(obj) {
      api("POST", "/harrbor/settings", JSON.stringify(obj), "application/json").then(load)
        .catch(function (err) { say(status, "Could not save: " + err.message, true); });
    }
    var shape = "", logPre = null, native = !!(panelMode && panelMode.row === "appaddr"), logWin = null;
    function draw(j) {
      if (native) return drawNative(j);
      var st = j.state || {}, se = j.settings || {}, run = st.running;
      // while a build runs only the log changes: update it in place (no redraw, no flicker, scroll kept)
      var now = JSON.stringify([st.android, st.windows, st.engine_version, st.last_error, se, run && run.what, run && run.started, !!j.log, j.android_key]);
      if (now === shape && logPre && logPre.isConnected) {
        var atEnd = logPre.scrollHeight - logPre.scrollTop - logPre.clientHeight < 30;
        logPre.textContent = (j.log || "").split("\n").slice(-40).join("\n");
        if (atEnd) logPre.scrollTop = logPre.scrollHeight;
        clearTimeout(hbTimer);
        if (run) hbTimer = setTimeout(function () { if (box.isConnected) load(); }, 4000);
        return;
      }
      shape = now; logPre = null;
      box.textContent = "";
      var plats = [["windows", "Windows", "Windows 10 and 11. No administrator rights needed. The installer is not code-signed: on first run choose More info \u2192 Run anyway."],
                   ["android", "Android", "Android 8 and newer (64-bit). Allow installs from your browser once; updates install over the existing app."]];
      // one button builds and pushes both apps (kit 2.15); one app on its own is under More
      var eng = hbEngineLabel(se, st);
      var built = st.windows || st.android;
      var more = el("div", { class: "studio-hb-more", hidden: "hidden" }, plats.map(function (pl) {
        return el("button", { type: "button", class: "studio-btn", text: "Only " + pl[1], disabled: run ? "disabled" : null, onclick: function () { build(pl[0]); } });
      }));
      var moreBtn = el("button", { type: "button", class: "studio-btn", text: "More", "aria-expanded": "false", onclick: function () {
        var open = more.hasAttribute("hidden");
        if (open) more.removeAttribute("hidden"); else more.setAttribute("hidden", "hidden");
        moreBtn.setAttribute("aria-expanded", open ? "true" : "false");
      } });
      box.appendChild(el("div", { class: "studio-row" }, [
        el("div", {}, [el("div", { class: "studio-label", text: built ? "Build and push update" : "Build the apps" }),
          el("div", { class: "studio-sub", text: "Builds both apps and notifies installed apps. Engine: " + eng + ". The first build prepares the builder (about 3 GB, 10\u201315 minutes); later builds take a few minutes." }), more]),
        el("div", { class: "studio-hb-actions" }, [
          el("button", { type: "button", class: "studio-btn studio-btn-gold", text: built ? "Build and push update" : "Build", disabled: run ? "disabled" : null, onclick: function () { build("all"); } }),
          moreBtn])
      ]));
      // downloads, under the build (kit 2.17)
      var dls = el("div", { class: "studio-hb-dls" });
      plats.forEach(function (pl) {
        var b = st[pl[0]];
        dls.appendChild(el("div", { class: "studio-hb-dl" }, [
          el("div", {}, [el("div", { class: "studio-label", text: "Harrbor for " + pl[1] }),
            el("div", { class: "studio-sub", text: b ? "Version " + b.version + " \u00b7 " + hbSize(b.size) + " \u00b7 built " + hbWhen(b.at) : "Not built yet" }),
            el("div", { class: "studio-sub", text: pl[2] })]),
          b ? el("a", { class: "studio-btn", href: "/studio/harrbor/files/" + b.file, download: b.file, text: "Download" }) : null]));
      });
      box.appendChild(dls);
      box.appendChild(hbBrand(se, setting, status));
      box.appendChild(el("div", { class: "studio-row" }, [
        el("div", {}, [el("div", { class: "studio-label", text: "Automatic rebuilds" }),
          el("div", { class: "studio-sub", text: "Checks every 6 hours and rebuilds when the engine or Harrbor has changed." + (st.checked ? " Last checked " + hbWhen(st.checked) + "." : "") })]),
        toggle(se.auto !== false, "Automatic rebuilds", function (on) { setting({ auto: on }); })
      ]));
      var sel = el("select", { class: "studio-select", "aria-label": "Storage limit" }, [[2000, "2 GB"], [5000, "5 GB"], [10000, "10 GB"], [20000, "20 GB"], [50000, "50 GB"]].map(function (o) {
        return el("option", { value: o[0], text: o[1], selected: (se.storage_mb || 5000) === o[0] ? "selected" : null });
      }));
      sel.addEventListener("change", function () { setting({ storage_mb: parseInt(sel.value, 10) }); });
      box.appendChild(el("div", { class: "studio-row" }, [
        el("div", {}, [el("div", { class: "studio-label", text: "Engine" }),
          el("div", { class: "studio-sub", text: hbEngineSub(se, st) })]), hbEngineSelect(se, st, setting, status)]));
      box.appendChild(el("div", { class: "studio-row" }, [
        el("div", {}, [el("div", { class: "studio-label", text: "Speed test" }),
          el("div", { class: "studio-sub", text: "Measures loading and the opening animation, Umbrel's and Studio's menus, apps opening in windows (three at once) and drawing in this app (or browser). Run it here, or start it in every open Harrbor app at once." })]),
        el("div", { class: "studio-hb-actions" }, [el("button", { type: "button", class: "studio-btn studio-speed-run", text: "Run", onclick: speedStart }),
          el("button", { type: "button", class: "studio-btn studio-speed-apps", text: "Run in my apps", onclick: function () { speedAskApps(status); } }),
          el("button", { type: "button", class: "studio-btn studio-speed-res", text: "Results", onclick: function () { speedResults(status); } })])]));
      box.appendChild(el("div", { class: "studio-row" }, [
        el("div", {}, [el("div", { class: "studio-label", text: "Storage limit per app" }),
          el("div", { class: "studio-sub", text: "Space each installed app may use for cached files. Program files are kept first, then wallpapers, then photos and documents. The oldest files are removed first." })]),
        sel
      ]));
      // phones that get the notices while Harrbor is closed (kit 2.15)
      var phSub = el("div", { class: "studio-sub", text: "Harrbor for Android and Windows can show notifications while closed. Turn this on in the app under Apps > This device." });
      var phBtn = el("button", { type: "button", class: "studio-btn", text: "Turn off on all devices", hidden: "hidden", onclick: function () {
        ask("Turn off notifications on all devices? Each device can turn them on again in Harrbor.").then(function (ok) { if (!ok) return;
        api("DELETE", "/notices/phones").then(function () { try { localStorage.removeItem("harrbor-notice-key"); } catch (e) {} say(status, "Notifications turned off on all devices."); load(); })
          .catch(function (err) { say(status, "Could not stop them: " + err.message, true); });
    });
  } });
      box.appendChild(el("div", { class: "studio-row" }, [el("div", {}, [el("div", { class: "studio-label", text: "App notifications" }), phSub]), phBtn]));
      api("GET", "/notices/phones").then(function (r) {
        var n = (r.phones || []).length;
        if (!n) return;
        phSub.textContent = n + (n === 1 ? " device receives" : " devices receive") + " notifications while Harrbor is closed: " +
          r.phones.map(function (x) { return x.label + (x.used ? " (last checked " + hbWhen(x.used) + ")" : ""); }).join(", ") + ".";
        phBtn.removeAttribute("hidden");
      }).catch(function () {});
      if (j.android_key) box.appendChild(el("div", { class: "studio-row" }, [
        el("div", {}, [el("div", { class: "studio-label", text: "Android signing key" }),
          el("div", { class: "studio-sub", text: "Android only accepts updates signed with the same key. Download a copy and keep it private (needs your PIN)." })]),
        umPill("Download", function () { keyWin(status); })
      ]));
      if (run || j.log) {
        var head = run ? "Building " + (run.what === "all" ? "both apps" : run.what) + " (started " + hbWhen(run.started) + ")..." : (st.last_error ? "Last build: " + st.last_error : "Last build log");
        var pre = logPre = el("pre", { class: "studio-hb-log", text: (j.log || "").split("\n").slice(-40).join("\n") });
        box.appendChild(el("div", { class: "studio-row studio-hb-logrow" }, [el("div", {}, [el("div", { class: "studio-label" + (st.last_error && !run ? " is-bad" : ""), text: head }), pre])]));
        setTimeout(function () { pre.scrollTop = pre.scrollHeight; }, 0);
      }
      clearTimeout(hbTimer);
      if (run) hbTimer = setTimeout(function () { if (box.isConnected) load(); }, 4000);
    }
    // kit 2.23: the "Harrbor apps and updates" window, in Umbrel's App settings pattern: the two apps as tiles side
    // by side, then the build as one row, the settings as one grouped list, and the build log in its own window.
    function drawNative(j) {
      var st = j.state || {}, se = j.settings || {}, run = st.running;
      var logText = (j.log || "").split("\n").slice(-200).join("\n");
      if (logWin && logWin.pre && logWin.pre.isConnected) {   // the open log window follows the build
        var atEnd = logWin.pre.scrollHeight - logWin.pre.scrollTop - logWin.pre.clientHeight < 30;
        logWin.pre.textContent = logText || "Nothing logged yet.";
        if (atEnd) logWin.pre.scrollTop = logWin.pre.scrollHeight;
      }
      var now = JSON.stringify([st.android, st.windows, st.engine_version, st.last_error, se, run && run.what, run && run.started, !!j.log, j.android_key]);
      clearTimeout(hbTimer);
      if (run || (logWin && logWin.pre && logWin.pre.isConnected)) hbTimer = setTimeout(function () { if (box.isConnected) load(); }, 4000);
      if (now === shape && box.firstChild) return;
      shape = now;
      box.textContent = "";
      var ICON = {
        windows: '<svg viewBox="0 0 24 24" width="22" height="22" fill="currentColor" aria-hidden="true"><path d="M3 5.5 10.5 4.5v7H3zM11.5 4.4 21 3v8.5h-9.5zM3 12.5h7.5v7L3 18.5zM11.5 12.5H21V21l-9.5-1.4z"/></svg>',
        android: '<svg viewBox="0 0 24 24" width="22" height="22" fill="currentColor" aria-hidden="true"><path d="M17.6 9.48 19.44 6.3a.38.38 0 0 0-.66-.38l-1.86 3.22a11.5 11.5 0 0 0-9.84 0L5.22 5.92a.38.38 0 0 0-.66.38L6.4 9.48A10.8 10.8 0 0 0 1 18h22a10.8 10.8 0 0 0-5.4-8.52M7 15.25a1.25 1.25 0 1 1 1.25-1.25A1.25 1.25 0 0 1 7 15.25m10 0A1.25 1.25 0 1 1 18.25 14 1.25 1.25 0 0 1 17 15.25"/></svg>' };
      var plats = [["windows", "Windows", "Windows 10 and 11, no administrator rights needed"], ["android", "Android", "Android 8 and newer (64-bit)"]];
      // 1. the two apps
      box.appendChild(el("div", { class: "studio-label studio-grp-label", text: "Your apps" }));
      box.appendChild(el("div", { class: "studio-hb-tiles" }, plats.map(function (pl) {
        var b = st[pl[0]];
        return el("div", { class: "studio-hb-tile" + (b ? "" : " is-empty") }, [
          el("div", { class: "studio-hb-tile-top" }, [el("span", { class: "studio-hb-tile-icon", html: ICON[pl[0]] }),
            el("div", {}, [el("div", { class: "studio-hb-tile-name", text: "Harrbor for " + pl[1] }),
              el("div", { class: "studio-hb-tile-meta", text: b ? "Version " + b.version + " · " + hbSize(b.size) : "Not built yet" })])]),
          el("div", { class: "studio-hb-tile-sub", text: b ? "Built " + hbWhen(b.at) + ". " + pl[2] + "." : pl[2] + "." }),
          b ? el("a", { class: "studio-btn studio-btn-sm studio-btn-gold", href: "/studio/harrbor/files/" + b.file, download: b.file, text: "Download" })
            : el("span", { class: "studio-btn studio-btn-sm is-disabled", text: "Build first" })]);
      })));
      // 2. building
      var eng = hbEngineLabel(se, st);
      var built = st.windows || st.android;
      box.appendChild(el("div", { class: "studio-label studio-grp-label", text: "Building" }));
      var grp = el("div", { class: "studio-grp" });
      box.appendChild(grp);
      grp.appendChild(grpRow(built ? "Build and push update" : "Build the apps",
        run ? "Building " + (run.what === "all" ? "both apps" : "the " + run.what + " app") + ", started " + hbWhen(run.started) + "..." :
          "Both apps, with " + eng + ". Installed apps are told there is an update.",
        el("button", { type: "button", class: "studio-btn studio-btn-sm studio-btn-gold", text: run ? "Building..." : (built ? "Build" : "Build"), disabled: run ? "disabled" : null, onclick: function () { build("all"); } })));
      grp.appendChild(grpRow("Only one app", "Build just Windows or just Android", [
        el("button", { type: "button", class: "studio-btn studio-btn-sm", text: "Windows", disabled: run ? "disabled" : null, onclick: function () { build("windows"); } }),
        el("button", { type: "button", class: "studio-btn studio-btn-sm", text: "Android", disabled: run ? "disabled" : null, onclick: function () { build("android"); } })]));
      var lastDesc = run ? "Live while it builds" : st.last_error ? "Failed: " + st.last_error : j.log ? "The log of the last build" : "No build yet";
      grp.appendChild(grpRow(run ? "Build log" : "Last build", lastDesc, null, j.log || run ? function () { openLog(logText, run); } : null, st.last_error && !run ? "is-bad" : ""));
      // 3. settings
      box.appendChild(el("div", { class: "studio-label studio-grp-label", text: "Settings" }));
      var sg = el("div", { class: "studio-grp" });
      box.appendChild(sg);
      sg.appendChild(grpRow("Automatic rebuilds", "Every 6 hours, when the engine or Harrbor changed" + (st.checked ? " · checked " + hbWhen(st.checked) : ""),
        toggle(se.auto !== false, "Automatic rebuilds", function (on) { setting({ auto: on }); })));
      var sel = el("select", { class: "studio-select", "aria-label": "Storage limit" }, [[2000, "2 GB"], [5000, "5 GB"], [10000, "10 GB"], [20000, "20 GB"], [50000, "50 GB"]].map(function (o) {
        return el("option", { value: o[0], text: o[1], selected: (se.storage_mb || 5000) === o[0] ? "selected" : null });
      }));
      sel.addEventListener("change", function () { setting({ storage_mb: parseInt(sel.value, 10) }); });
      sg.appendChild(grpRow("Engine", hbEngineSub(se, st), hbEngineSelect(se, st, setting, status)));
      sg.appendChild(grpRow("Speed test", "Measures loading and the opening animation, every menu (Umbrel's, Harrbor's and the hidden ones, with their sub-menus), apps opening in windows (three at once) and drawing. Run it here, or start it in every open Harrbor app at once. Also in Speed and diagnostics.", [
        el("button", { type: "button", class: "studio-btn studio-btn-sm studio-speed-run", text: "Run", onclick: speedStart }),
        el("button", { type: "button", class: "studio-btn studio-btn-sm studio-speed-apps", text: "Run in my apps", onclick: function () { speedAskApps(status); } }),
        el("button", { type: "button", class: "studio-btn studio-btn-sm studio-speed-res", text: "Results", onclick: function () { speedResults(status); } })]));
      sg.appendChild(grpRow("Storage limit per app", "Space each app may use for cached files", sel));
      var phDesc = el("span", { text: "Turn on in the app, under Apps > This device" });
      var phBtn = el("button", { type: "button", class: "studio-btn studio-btn-sm", text: "Turn off everywhere", hidden: "hidden", onclick: function () {
        ask("Turn off notifications on all devices? Each device can turn them on again in Harrbor.").then(function (ok) { if (!ok) return;
          api("DELETE", "/notices/phones").then(function () { try { localStorage.removeItem("harrbor-notice-key"); } catch (e) {} say(status, "Notifications turned off on all devices."); shape = ""; load(); })
            .catch(function (err) { say(status, "Could not stop them: " + err.message, true); }); });
      } });
      sg.appendChild(grpRow("Notifications while closed", phDesc, phBtn));
      api("GET", "/notices/phones").then(function (r) {
        var n = (r.phones || []).length; if (!n) return;
        var by = {}, order = [];
        r.phones.forEach(function (x) { var k = x.label || "Device"; if (!by[k]) { by[k] = 0; order.push(k); } by[k]++; });
        phDesc.textContent = n + (n === 1 ? " device: " : " devices: ") + order.map(function (k) { return by[k] > 1 ? k + " ×" + by[k] : k; }).join(", ");
        phBtn.removeAttribute("hidden");
      }).catch(function () {});
      if (j.android_key) sg.appendChild(grpRow("Android signing key", "Android only accepts updates signed with this key. Keep a private copy.", umPill("Download", function () { keyWin(status); }, "studio-key-dl")));
      // 4. the apps' look
      var brand = hbBrand(se, setting, status); brand.classList.add("studio-grp-gap");
      box.appendChild(brand);
    }
    function openLog(text, running) {
      var pre = el("pre", { class: "studio-hb-log studio-hb-logwin", text: text || "Nothing logged yet." });
      logWin = smallWindow(running ? "Build log" : "Last build", running ? "Updates every few seconds while the build runs." : null, pre,
        el("button", { type: "button", class: "studio-btn studio-btn-sm", text: "Copy", onclick: function () { copyPlain(pre.textContent, status, "Log copied."); } }),
        function () { logWin = null; });
      logWin.pre = pre;
      setTimeout(function () { pre.scrollTop = pre.scrollHeight; }, 0);
      clearTimeout(hbTimer); hbTimer = setTimeout(function () { if (box.isConnected) load(); }, 4000);
    }
  }
  // kit 2.23: a grouped list row for Harrbor's windows (Umbrel's divided-card pattern): title, one-line description,
  // the control on the right, or a › when the row opens something
  function grpRow(title, desc, right, onclick, extra) {
    var kids = [el("div", { class: "studio-grow-text" }, [el("div", { class: "studio-grow-title" + (extra ? " " + extra : "") }, [].concat(title)),
      desc ? el("div", { class: "studio-grow-sub" }, [desc]) : null])];
    if (right) kids.push(el("div", { class: "studio-grow-right" }, [].concat(right)));
    if (onclick) {
      kids.push(el("span", { class: "studio-grow-chev", html: CHEVRON }));
      return el("button", { type: "button", class: "studio-grow is-link", onclick: onclick }, kids);
    }
    return el("div", { class: "studio-grow" }, kids);
  }
  // inside Harrbor: what this device keeps
  // the apps' name, icon and icon colour (kit 2.17): used by the next build
  // kit 2.18.7: ready-made app icons (harrbor/icons/<id>.svg). Each carries its own background.
  var HB_ICONS = [["original", "Original"], ["beacon", "Beacon"], ["lighthouse", "Lighthouse"], ["anchor", "Anchor"],
    ["compass", "Compass"], ["monogram", "Gold H"], ["sail", "Sunset sail"], ["wave", "Wave"], ["night", "Night harbour"]];
  function hbIconSrc(icon) {
    var m = /^preset:([a-z0-9-]+)$/.exec(icon || "");
    if (m) return "/studio/harrbor/icons/" + m[1] + ".svg";
    return icon ? "/studio/media/" + icon : "/studio/harrbor/icon.svg";
  }
  function hbBrand(se, setting, status) {
    var name = el("input", { type: "text", class: "studio-text", maxlength: "30", value: se.name || "Harrbor", "aria-label": "App name", placeholder: "Harrbor" });
    var bgOn = !!se.icon_bg;
    var color = el("input", { type: "color", class: "studio-color", value: se.icon_bg || "#1b1b24", "aria-label": "Icon background colour" });
    var file = el("input", { type: "file", accept: "image/png,image/webp,image/svg+xml", class: "studio-file" });
    var pic = el("button", { type: "button", class: "studio-hb-icon studio-hb-icon-btn", "aria-label": "Choose the app icon", "data-studio-tip": "Choose icon",
      onclick: function () { pickOpen(!picker.classList.contains("is-open")); } });
    var picker = el("div", { class: "studio-hb-picker", role: "listbox", "aria-label": "App icons" });
    var bgLine, ownImage = /^[a-f0-9]{20}\./.test(se.icon || "") ? se.icon : "";
    function isPreset() { return /^preset:/.test(se.icon || ""); }
    function paint() {
      var pre = isPreset(), withBg = bgOn && !pre;
      pic.textContent = ""; pic.style.background = withBg ? color.value : "";
      pic.classList.toggle("has-bg", withBg);
      var im = el("img", { alt: "" }); srcDesc.set.call(im, hbIconSrc(se.icon)); pic.appendChild(im);
      if (bgLine) bgLine.style.display = pre ? "none" : "";
      Array.prototype.forEach.call(picker.querySelectorAll(".studio-hb-pick"), function (b) {
        var on = b.getAttribute("data-icon") === (se.icon || "");
        b.classList.toggle("is-on", on); b.setAttribute("aria-selected", on ? "true" : "false");
      });
    }
    function introIcon(icon, reset) {     // kit 2.18.8: the opening's "Automatic" follows the ready-made icon
      var m = /^preset:([a-z0-9-]+)$/.exec(icon || ""), id = m ? m[1] : (icon ? "" : "original");
      var cur = config.intro || {};
      if (cur.icon === id && (!reset || !cur.style || cur.style === "auto")) return;
      config.intro = Object.assign({}, cur, reset ? { icon: id, style: "auto" } : { icon: id });
      save().catch(function () {});
    }
    if (/^preset:/.test(se.icon || "")) introIcon(se.icon);
    function choose(icon, label) {
      se.icon = icon; paint(); setting({ icon: icon }); introIcon(icon, true);
      say(status, label + " icon chosen. It is used by the next build.");
    }
    function tile(icon, label, src) {
      var im = el("img", { alt: "", draggable: "false" }); srcDesc.set.call(im, src);
      return el("button", { type: "button", class: "studio-hb-pick", role: "option", "data-icon": icon, title: label,
        onclick: function () { choose(icon, label); } }, [el("span", { class: "studio-hb-pick-img" }, [im]), el("span", { class: "studio-hb-pick-name", text: label })]);
    }
    function fillPicker() {
      picker.textContent = "";
      HB_ICONS.forEach(function (it) { picker.appendChild(it[0] === "original" ? tile("", it[1], "/studio/harrbor/icon.svg") : tile("preset:" + it[0], it[1], hbIconSrc("preset:" + it[0]))); });
      if (ownImage) picker.appendChild(tile(ownImage, "Your image", "/studio/media/" + ownImage));
      picker.appendChild(el("button", { type: "button", class: "studio-hb-pick studio-hb-pick-up", onclick: function () { file.click(); } },
        [el("span", { class: "studio-hb-pick-img", text: "+" }), el("span", { class: "studio-hb-pick-name", text: "Upload" })]));
    }
    function pickOpen(on) { picker.classList.toggle("is-open", on); pic.classList.toggle("is-open", on); }
    fillPicker(); paint();
    var bgToggle = toggle(bgOn, "Background colour", function (on) { bgOn = on; paint(); setting({ icon_bg: on ? color.value : "" }); });
    color.addEventListener("input", function () { if (!bgOn) return; paint(); });
    color.addEventListener("change", function () { if (bgOn) setting({ icon_bg: color.value }); });
    name.addEventListener("change", function () {
      var v = name.value.trim();
      if (!/^[A-Za-z0-9][A-Za-z0-9 ._-]{0,29}$/.test(v)) { say(status, "Use 1-30 letters, numbers, spaces, dots, dashes or underscores.", true); return; }
      setting({ name: v }); say(status, "Name saved. It is used by the next build.");
    });
    file.addEventListener("change", function () {
      var f = file.files && file.files[0]; file.value = "";
      if (!f) return;
      say(status, "Uploading the icon...");
      api("POST", "/images?kind=app-icon", f, f.type || "image/png").then(function (res) {
        ownImage = res.name; fillPicker(); se.icon = res.name; paint(); setting({ icon: res.name }); introIcon(res.name, true); say(status, "Icon saved. It is used by the next build.");
      }).catch(function (err) { say(status, "Could not upload the icon: " + err.message, true); });
    });
    function line(label, ctrl) { return el("div", { class: "studio-line" }, [el("span", { class: "studio-slider-label", text: label }), ctrl]); }
    bgLine = line("Background", el("div", { class: "studio-logo-row" }, [bgToggle, color, el("span", { class: "studio-sub", text: "For your own image" })]));
    paint();
    return el("div", { class: "studio-look studio-gap" }, [
      el("div", { class: "studio-look-head" }, [el("div", {}, [el("div", { class: "studio-label", text: "App appearance" }),
        el("div", { class: "studio-sub", text: "Name and icon of the installed apps. Click the icon to pick another. Changes apply with the next build." })]), pic]),
      picker,
      line("Name", name),
      bgLine, file
    ]);
  }
  // "This device" (kit 2.18): one card, with the switches this Harrbor understands
  function hbDevice(status) {
    var desk = hbDesktop(), phone = hbPhone();
    var sub = el("div", { class: "studio-sub", text: "Checking storage..." });
    if (navigator.storage && navigator.storage.estimate) navigator.storage.estimate().then(function (e) {
      sub.textContent = "Stored for the dashboard: " + hbSize(e.usage || 0) + ". App photos and documents are cached within the storage limit.";
    });
    var head = el("div", { class: "studio-look-head" }, [
      el("div", {}, [el("div", { class: "studio-label", text: "This device (Harrbor " + (navigator.userAgent.match(/Harrbor\/(\S+)/) || [0, "?"])[1] + ")" }), sub]),
      el("button", { type: "button", class: "studio-btn studio-btn-sm", text: "Download files again", onclick: function () {
        localStorage.removeItem("harrbor-prefetch"); hbPrefetch(true); say(status, "Downloading the dashboard's files again in the background...");
      } })]);
    var kids = [head];
    function sw(key, label, help, on, off) {
      kids.push(el("div", { class: "studio-line studio-line-wide" }, [
        el("div", {}, [el("div", { class: "studio-slider-label", text: label }), el("div", { class: "studio-sub", text: help })]),
        toggle(hbPref(key), label, function (v) { hbPref(key, v); hbSettings(); say(status, v ? on : off); })]));
    }
    if (desk || phone) {
      sw("up", "Update notifications", "Checks for a new version every 30 minutes while closed. Download and Install work in the background.", "Update notifications on.", "Update notifications off.");
      sw("nt", "Notifications while closed", "Shows Studio notifications as " + (desk ? "Windows" : "phone") + " notifications. Uses a key that can only read notifications.", "Notifications on.", "Notifications off.");
    }
    if (phone) sw("ka", "Keep running in the background", "Opens instantly. Android shows a silent \u201cHarrbor is ready\u201d notification.", "Harrbor stays ready in the background.", "Harrbor no longer stays in the background.");
    return el("div", { class: "studio-look" }, kids);
  }
  // kit 2.15.3: Harrbor for Android draws the dashboard under the status bar (the wallpaper runs to the top);
  // Studio's own full-screen parts (its panel, app windows) start below the bar
  (function () {
    var m = /HarrborEdge\/(\d+)/.exec(navigator.userAgent || "");
    if (!m) return;
    document.documentElement.style.setProperty("--studio-safe-top", Math.min(80, +m[1]) + "px");
    origSetAttr.call(document.documentElement, "data-studio-edge", "");
  })();
  // ---- kit 2.15: talking to Harrbor for Android (2.15 and newer: older ones would not understand)
  function hbPhone() {
    var m = /Harrbor\/(\d+)\.(\d+)\./.exec(navigator.userAgent || "");
    return !!m && /Android/i.test(navigator.userAgent || "") && (+m[1] > 2 || (+m[1] === 2 && +m[2] >= 15));
  }
  // kit 2.16.4: Harrbor for Windows 2.16.4 and newer (notifications while it is closed)
  function hbDesktop() {
    var m = /Harrbor\/(\d+)\.(\d+)\.(\d+)/.exec(navigator.userAgent || "");
    if (!m || !/Windows/i.test(navigator.userAgent || "")) return false;
    var v = +m[1] * 10000 + +m[2] * 100 + +m[3];
    return v >= 21604;
  }
  function hbSay(cmd) { if (hbPhone()) try { location.href = "harrbor:" + cmd; } catch (e) {} }
  function hbPref(k, v) {
    var key = "harrbor-pref-" + k;
    try {
      if (v === undefined) return localStorage.getItem(key) !== "0";
      localStorage.setItem(key, v ? "1" : "0");
    } catch (e) { return true; }
  }
  var hbKeyAsk = null;
  // kit 2.33: the engine the apps are built with (Studio > Apps > Engine)
  function hbEngineName(k) { return k === "chromium" ? "Chromium" : "Firefox (Gecko)"; }
  // kit 2.33: the engine line under Build: the version belongs to Firefox (Gecko) or to Electron (Chromium on Windows)
  function hbEngineLabel(se, st) {
    var want = (se && se.engine) || "gecko", have = st.engine_key || (st.build ? "gecko" : ""), v = st.engine_version;
    function lab(k) { return k === "chromium" ? "Chromium (Electron " + v + " on Windows, System WebView on Android)" : "Firefox " + v; }
    if (!v) return "chosen at the first build (the newest " + (want === "chromium" ? "Electron" : "Firefox") + ")";
    return have === want ? lab(want) : hbEngineName(want) + " from the next build (now " + lab(have) + ")";
  }
  function hbEngineSub(se, st) {
    var want = se.engine || "gecko", have = st.engine_key || (st.build ? "gecko" : "");
    var base = want === "chromium" ? "Chromium: Windows bundles it; Android uses the phone's own Chromium (System WebView, kept up to date by Google)."
      : "Firefox's engine, bundled in both apps.";
    return have && have !== want ? base + " The apps you have are still " + hbEngineName(have) + ": build to switch them." : base;
  }
  function hbEngineSelect(se, st, setting, status) {
    var s = el("select", { class: "studio-select studio-hb-engine", "aria-label": "Engine" }, [["gecko", "Firefox (Gecko)"], ["chromium", "Chromium"]].map(function (o) {
      return el("option", { value: o[0], text: o[1], selected: (se.engine || "gecko") === o[0] ? "selected" : null });
    }));
    s.addEventListener("change", function () {
      setting({ engine: s.value });
      say(status, "Engine: " + hbEngineName(s.value) + ". Press Build to make the apps with it; installed apps then update to it.");
    });
    return s;
  }
  function hbSettings() {
    var desk = hbDesktop();
    if (!(hbPhone() || desk) || !token()) return;
    var want = hbPref("nt"), have = "";
    try { have = localStorage.getItem("harrbor-notice-key") || ""; } catch (e) {}
    var send = desk ? function (key) {     // Windows: the engine catches this request and keeps the settings for notify.ps1
      fetch("/studio/harrbor/desktop-settings?updates=" + (hbPref("up") ? 1 : 0) + "&notices=" + (key ? 1 : 0),
        { headers: { "X-Harrbor-Key": key || "-" }, cache: "no-store" }).catch(function () {});
    } : function (key) { hbSay("settings?keepalive=" + (hbPref("ka") ? 1 : 0) + "&updates=" + (hbPref("up") ? 1 : 0) + "&key=" + encodeURIComponent(key)); };
    if (!want) return send("");
    if (have) return send(have);
    if (hbKeyAsk) return;
    var label = desk ? "Harrbor on Windows" : "Harrbor on " + ((/;\s*([^;)]+)\)\s*Gecko/.exec(navigator.userAgent || "") || [0, "Android"])[1]).slice(0, 40);
    hbKeyAsk = api("POST", "/notices/phones", JSON.stringify({ label: label }), "application/json").then(function (j) {
      try { localStorage.setItem("harrbor-notice-key", j.key); } catch (e) {}
      send(j.key);
    }).catch(function () {}).then(function () { hbKeyAsk = null; });
  }
  // the colours behind Android's status and navigation bars: the top and bottom of the wallpaper on screen
  var hbBarsSent = "", hbBarsFor = null;
  function hbBars() {
    if (!hbPhone() || !shownWall) return;
    var src = smallOf(shownWall), im = new Image();
    im.onload = function () {
      try {
        var c = document.createElement("canvas"); c.width = 9; c.height = 32;
        var g = c.getContext("2d"), r = innerWidth / innerHeight, w = im.naturalWidth, h = im.naturalHeight;
        var cw = Math.min(w, h * r), ch = cw / r;          // the part of the picture a portrait screen shows
        g.drawImage(im, (w - cw) / 2, (h - ch) / 2, cw, ch, 0, 0, 9, 32);
        var avg = function (y0, y1) {
          var d = g.getImageData(0, y0, 9, y1 - y0).data, t = [0, 0, 0], n = d.length / 4;
          for (var i = 0; i < d.length; i += 4) { t[0] += d[i]; t[1] += d[i + 1]; t[2] += d[i + 2]; }
          return "#" + t.map(function (x) { return ("0" + Math.round(x / n).toString(16)).slice(-2); }).join("");
        };
        var msg = "bars?top=" + encodeURIComponent(avg(0, 2)) + "&bottom=" + encodeURIComponent(avg(30, 32));
        if (msg !== hbBarsSent) { hbBarsSent = msg; hbSay(msg); }
      } catch (e) {}
    };
    srcDesc.set.call(im, src);
  }
  // inside Harrbor: keep storage that is never cleared, and download all of the dashboard's code ahead of time
  function hbPrefetch(force) {
    if (!IN_HARRBOR || !("serviceWorker" in navigator)) return;
    if (!force && /HarrborBundle\//.test(navigator.userAgent)) return;
    var key = "harrbor-prefetch", mark = VERSION + "|" + new Date().toISOString().slice(0, 10);
    try { if (!force && localStorage.getItem(key) === mark) return; } catch (e) {}
    if (navigator.storage && navigator.storage.persist) navigator.storage.persist().catch(function () {});
    api("GET", "/harrbor/manifest").then(function (j) {
      return navigator.serviceWorker.ready.then(function (reg) {
        if (reg.active) reg.active.postMessage({ type: "harrbor-prefetch", files: j.files || [] });
        try { localStorage.setItem(key, mark); } catch (e) {}
      });
    }).catch(function () {});
  }
  if (IN_HARRBOR) setTimeout(function () { if (token()) hbPrefetch(false); }, 8000);
  if (IN_HARRBOR) setTimeout(function () { hbSettings(); hbBars(); }, 3000);
  // inside Harrbor: a notice when the server has a newer Harrbor for this device. Nothing installs until you press
  // Update (Android: the app installs it over itself; Windows: Harrbor closes, installs it and opens again).
  var hbChecked = 0;
  // kit 2.33.0-26: on the login screen (a fresh profile) look again every 15 s until signed in, instead of waiting
  // half an hour; a check that failed (offline, say) does not count as done
  var hbRetry = 0;
  function hbUpdateCheck(force) {
    if (!IN_HARRBOR) return;
    if (!ntSignedIn()) { if (!hbRetry) hbRetry = setTimeout(function () { hbRetry = 0; hbUpdateCheck(true); }, 15000); return; }
    if (!force && Date.now() - hbChecked < 5 * 60000) return;
    hbChecked = Date.now();
    var mine = parseInt(((navigator.userAgent.match(/Harrbor\/(\S+)/) || [])[1] || "").split("-").pop(), 10);
    var plat = /Android/i.test(navigator.userAgent) ? "android" : "windows";
    if (!mine) return;
    fetch("/studio/harrbor/feed.json", { cache: "no-store" }).then(function (r) { if (!r.ok) throw r.status; return r.json(); }).then(function (f) {
      var b = f && f[plat];
      Object.keys(NT.local).forEach(function (k) { if (k.indexOf("harrbor-update-") === 0 && (!b || k !== "harrbor-update-" + b.build)) delete NT.local[k]; });
      if (!b || !(b.build > mine)) { ntPaint(); return; }
      ntLocal("harrbor-update-" + b.build, { level: "info", title: "Harrbor update ready",
        text: "Version " + b.version + " (" + hbSize(b.size || 0) + "). " + (plat === "android"
          ? "It installs over this one; your logins and saved files stay."
          : "Harrbor closes, installs it and opens again in about a minute; your logins and saved files stay."),
        actions: [{ label: plat === "android" ? "Update" : "Update and restart", fn: function () {
          if (plat === "android") { location.href = "harrbor:update"; if (!hbPhone()) hbUpdatePanel(b, plat); }
          else hbUpdatePanel(b, plat);
        } }] });
    }).catch(function () { hbChecked = 0; });
  }
  // kit 2.15.2: pressing Update shows that something is happening. On Windows the updater opens its own "Updating
  // Harrbor" window with a progress bar (Harrbor itself closes during the install); this panel says so, and after a
  // while offers the installer to run by hand in case no window came (an older Harrbor's updater, say).
  function hbUpdatePanel(b, plat) {
    var old = document.getElementById("studio-hb-upd"); if (old) old.remove();
    var head = el("div", { class: "studio-h", text: "Updating Harrbor" });
    var txt = el("div", { class: "studio-sub", text: plat === "android"
      ? "Downloading the update. Android may ask you to confirm; Harrbor then closes and opens again."
      : "Starting the updater..." });
    var fill = el("i"), bar = el("div", { class: "studio-hb-upd-bar" }, [fill]);
    var more = el("div", { class: "studio-actions", hidden: "hidden" });
    var box = el("div", { id: "studio-hb-upd", class: "studio-hb-upd" }, [el("div", { class: "studio-hb-upd-card" }, [head, txt, bar, more])]);
    document.body.appendChild(box);
    if (plat === "android") {
      setTimeout(function () {
        if (!document.body.contains(box)) return;
        txt.textContent = "No update yet? Open the downloaded Harrbor file from your notifications, or try again.";
        bar.remove(); more.appendChild(el("button", { type: "button", class: "studio-btn", text: "Close", onclick: function () { box.remove(); } }));
        more.removeAttribute("hidden");
      }, 90000);
      return;
    }
    // kit 2.18.14 (Windows): the updater reports each step to the server under a token made here, so this shows the
    // real progress, and any error, until Harrbor closes to install. No word from it: offer to try again.
    var token = "", seen = false, timer = null, started = Date.now();
    function tryUpdate() {
      token = Array.prototype.map.call(crypto.getRandomValues(new Uint8Array(12)), function (x) { return ("0" + x.toString(16)).slice(-2); }).join("");
      seen = false; started = Date.now();
      more.setAttribute("hidden", "hidden"); more.textContent = ""; bar.hidden = false; bar.classList.add("is-busy"); fill.style.width = "";
      head.textContent = "Updating Harrbor"; txt.textContent = "Starting the updater...";
      fetch("/studio/harrbor/update-now?t=" + Date.now() + "&token=" + token, { cache: "no-store" }).catch(function () {});
      clearInterval(timer); timer = setInterval(poll, 1000);
    }
    function offer(text, title) {
      clearInterval(timer);
      if (title) head.textContent = title;
      txt.textContent = text; bar.hidden = true;
      more.textContent = "";
      var save = el("button", { type: "button", class: "studio-btn", text: "Save the installer to Downloads", onclick: function () {
        var a = el("a", { href: b.url, download: "" }); document.body.appendChild(a); a.click(); a.remove();
        txt.textContent = "Saving Harrbor-Setup-" + b.build + ".exe to your Downloads folder (about " + hbSize(b.size || 0) + "). Open it from there to install; your logins and saved files stay.";
        save.remove();
      } });
      more.appendChild(el("button", { type: "button", class: "studio-btn studio-btn-gold", text: "Try again", onclick: tryUpdate }));
      more.appendChild(save);
      more.appendChild(el("button", { type: "button", class: "studio-btn", text: "Close", onclick: function () { clearInterval(timer); box.remove(); } }));
      more.removeAttribute("hidden");
    }
    function poll() {
      if (!document.body.contains(box)) return clearInterval(timer);
      fetch("/studio/harrbor/report?token=" + token, { cache: "no-store" }).then(function (r) { return r.ok ? r.json() : null; }).then(function (r) {
        if (!r || r.step === "none") {
          if (!seen && Date.now() - started > 20000)
            offer("The updater did not start. This Harrbor may have an older updater: try again, or save the installer and run it once; later updates then install by themselves.", "Harrbor did not update");
          return;
        }
        seen = true;
        if (r.text) txt.textContent = r.text;
        if (r.part >= 0) { bar.classList.remove("is-busy"); fill.style.width = Math.round(r.part * 100) + "%"; } else bar.classList.add("is-busy");
        if (r.step === "failed") offer(r.text || "Something went wrong.", "Harrbor did not update");
        else if (r.step === "done") { clearInterval(timer); bar.hidden = true; more.textContent = ""; more.appendChild(el("button", { type: "button", class: "studio-btn", text: "Close", onclick: function () { box.remove(); } })); more.removeAttribute("hidden"); }
        else if (r.step === "running") offer("An update is already running on this PC. Give it a minute, then try again.");
      }).catch(function () {});
    }
    tryUpdate();
  }
  if (IN_HARRBOR) {
    setTimeout(function () { hbUpdateCheck(true); }, 12000);
    setInterval(function () { if (document.visibilityState === "visible") hbUpdateCheck(true); }, 30 * 60000);
    document.addEventListener("visibilitychange", function () { if (document.visibilityState === "visible") hbUpdateCheck(false); });
  }

  // ------------------------------------------------------------------ a saved copy of the dashboard on this device
  var SW_KEY = "umbrel-studio-sw";
  // the saved copy is always on (kit 2.15: its switch is gone; ?studio=off still skips it); a device that had it
  // switched off gets it back
  try { if (localStorage.getItem(SW_KEY) === "0") localStorage.removeItem(SW_KEY); } catch (e) {}
  function swWanted() { return true; }
  function swRegister() {
    if (!("serviceWorker" in navigator) || !swWanted()) return;
    navigator.serviceWorker.register("/studio/sw.js", { scope: "/" }).catch(function () {});
  }
  function swRemove() {
    if (!("serviceWorker" in navigator)) return Promise.resolve();
    return navigator.serviceWorker.getRegistrations().then(function (regs) {
      return Promise.all(regs.filter(function (r) { var s = r.active || r.waiting || r.installing; return s && /\/studio\/sw\.js/.test(s.scriptURL); })
        .map(function (r) { return r.unregister(); }));
    }).then(function () {
      if (window.caches) return caches.keys().then(function (k) { return Promise.all(k.filter(function (n) { return n.indexOf("umbrel-studio-") === 0; }).map(function (n) { return caches.delete(n); })); });
    }).catch(function () {});
  }
  var updateToast = null;
  // Reload with the new version in one go: first refresh the saved copy on this device (straight from the server,
  // past Cloudflare's copy), then reload. Without that, the first reload still showed the old saved page.
  function reloadFresh(btn) {
    if (btn) { btn.disabled = true; btn.textContent = "Reloading..."; }
    var go = function () { location.reload(); };
    var sw = navigator.serviceWorker && navigator.serviceWorker.controller;
    if (!sw) return go();
    var done = false, finish = function () { if (!done) { done = true; go(); } };
    navigator.serviceWorker.addEventListener("message", function (e) { if (e.data && e.data.type === "studio-sw-refreshed") finish(); });
    setTimeout(finish, 6000);
    sw.postMessage({ type: "studio-sw-refresh" });
  }
  function showUpdateToast(text) {
    if (updateToast && updateToast.isConnected) return;
    var b = el("button", { type: "button", class: "studio-toast-btn", text: "Reload", onclick: function () { reloadFresh(b); } });
    updateToast = el("div", { class: "studio-toast", role: "status" }, [el("span", { text: text }), b,
      el("button", { type: "button", class: "studio-toast-x", "aria-label": "Dismiss", text: "×", onclick: function () { updateToast.remove(); } })]);
    document.body.appendChild(updateToast);
  }
  if ("serviceWorker" in navigator) navigator.serviceWorker.addEventListener("message", function (e) {
    // Umbrel itself was updated since the saved copy: offer the new version (never reload under the person)
    if (e.data && e.data.type === "studio-sw-updated") showUpdateToast("Your dashboard was updated.");
    // the saved "you are signed in" answer turned out to be out of date (signed out elsewhere, login expired)
    if (e.data && e.data.type === "studio-sw-loggedout" && !/^\/login/.test(location.pathname)) location.reload();
  });
  // a kit install (or any Studio update) changes Studio's files on the server: every open dashboard notices within a
  // few minutes (at once when the tab comes back to the front, or when an update finishes in the Updates tab)
  var filesAt = 0, lastDoneJob = null;
  function checkStudioFiles(force) {
    if (!LOADED_V || (!force && Date.now() - filesAt < 60000)) return;
    filesAt = Date.now();
    fetch(API + "/health", { cache: "no-store" }).then(function (r) { return r.json(); }).then(function (j) {
      if (j && j.studio_files && j.studio_files !== LOADED_V) showUpdateToast("Studio was updated.");
    }).catch(function () {});
  }
  setInterval(function () { if (document.visibilityState === "visible") checkStudioFiles(); }, 180000);
  document.addEventListener("visibilitychange", function () { if (document.visibilityState === "visible") checkStudioFiles(); });
  setTimeout(function () { checkStudioFiles(true); }, 8000);

  // ------------------------------------------------------------------ notices: small cards for what needs a look
  // The server works out most of them (updates, backups, the server's health, the AI Access Console left on);
  // this page adds what only it can see (a slow connection, being offline). "Later" = a day, "x" = not again for
  // that situation (a new situation, e.g. more updates, shows again). Off per browser in Optimizations.
  var NT_KEY = "umbrel-studio-notices", NT_LOCAL = "umbrel-studio-notices-local";
  var NT = { server: [], local: {}, box: null, at: 0, slow: [] };
  var offlinePill = null;
  function syncOfflinePill() {
    if (!document.body) return;
    if (!offlinePill || !offlinePill.isConnected) {
      offlinePill = document.getElementById("studio-offline-pill");
      if (!offlinePill) {
        offlinePill = el("div", { id: "studio-offline-pill", class: "studio-offline-pill", role: "status" }, [
          el("span", { class: "studio-sdot is-bad" }), el("span", { text: "Offline" })
        ]);
        document.body.appendChild(offlinePill);
      }
    }
    offlinePill.classList.toggle("is-online", studioOnline);
  }
  onlineListeners.push(function (on) {
    syncOfflinePill();
    if (on) {
      refreshAppLinks(true).catch(function () {});
      if (typeof dialRevalidate === "function") dialRevalidate();
      noticeLoad(true);
      scheduleTrpcResync(80);
    }
  });
  function noticesOn() { try { return localStorage.getItem(NT_KEY) !== "off"; } catch (e) { return true; } }
  function ntLocalSnooze(id, ms) {
    var m = {}; try { m = JSON.parse(localStorage.getItem(NT_LOCAL) || "{}"); } catch (e) {}
    if (ms === undefined) return (m[id] || 0) > Date.now();
    m[id] = Date.now() + ms; try { localStorage.setItem(NT_LOCAL, JSON.stringify(m)); } catch (e) {}
  }
  function ntSignedIn() { return !!token() && !/^\/(login|onboarding|factory-reset)/.test(location.pathname); }
  function noticeLoad(force) {
    if (!noticesOn() || !ntSignedIn()) { NT.server = []; ntPaint(); return; }
    if (!force && Date.now() - NT.at < 5 * 60000) return;
    NT.at = Date.now();
    api("GET", "/notices").then(function (j) {
      NT.server = j.notices || [];
      if (j.studio_files && LOADED_V && j.studio_files !== LOADED_V) showUpdateToast("Studio was updated.");
      ntPaint();
    }).catch(function () {});
  }
  function ntLocal(id, n) {   // n = notice, or null to take it away
    if (n && !ntLocalSnooze(id)) NT.local[id] = Object.assign({ id: id, local: true }, n); else delete NT.local[id];
    ntPaint();
  }
  setInterval(function () {   // the live connection keeps failing on this device (see __studioWs above)
    var w = window.__studioWs;
    if (!w || !ntSignedIn()) return;
    if (w.failsInRow >= 4 && !w.ok) ntLocal("live-fails", { level: "warn", title: "Live updates are not reaching this device",
      text: "The dashboard's live connection failed " + w.failsInRow + " times here, so it only updates when you reload. Often a VPN, proxy or network filter. Optimizations > Troubleshooting > Network diagnostics shows more.",
      actions: [{ label: "Open Optimizations", tab: "optimize" }] });
    else if (w.ok && NT.local["live-fails"]) ntLocal("live-fails", null);
  }, 20000);
  function ntAct(n, action, arg) {
    NT.server = NT.server.filter(function (x) { return x.id !== n.id; }); delete NT.local[n.id]; ntPaint();
    if (n.local) { ntLocalSnooze(n.id, action === "later" ? 3600000 : 86400000); return; }
    api("POST", "/notices/act", JSON.stringify({ action: action, id: n.id, arg: arg || "" }), "application/json")
      .then(function () { if (action === "ignore-containers" || action === "ai-off") noticeLoad(true); }).catch(function () {});
  }
  // kit 2.24.0: the notices are Umbrel's own toasts (its stack in the corner, its look, the area icon, the full-row
  // "View" and the tab's attention mark). Umbrel's toast function is one of the exports of its loaded files: found by
  // its shape (callable, with info / warning / error / dismiss / getHistory), not by a file or export name, which
  // change with every Umbrel build. Not found (an Umbrel update changed it): the small cards below, as before.
  var umToast = null, umToastLook = null;
  function findUmbrelToast() {
    if (umToastLook) return umToastLook;
    var urls = [].map.call(document.querySelectorAll('script[type="module"][src], link[rel="modulepreload"][href]'), function (x) { return x.src || x.href; })
      .filter(function (u) { return u.indexOf(location.origin + "/assets/") === 0 && /\.js(\?|$)/.test(u); });
    urls.sort(function (a, b) { return (/pin-input|index/.test(b) ? 1 : 0) - (/pin-input|index/.test(a) ? 1 : 0); });   // the usual home first
    umToastLook = urls.reduce(function (p, u) {
      return p.then(function (found) {
        if (found) return found;
        return import(u).then(function (m) {
          for (var k in m) {
            var v = m[k];
            if (typeof v === "function" && Object.prototype.hasOwnProperty.call(v, "getHistory") && typeof v.info === "function" &&
              typeof v.warning === "function" && typeof v.error === "function" && typeof v.dismiss === "function") return v;
          }
          return null;
        }).catch(function () { return null; });
      });
    }, Promise.resolve(null)).then(function (t) { umToast = t; return t; });
    return umToastLook;
  }
  var NT_NATIVE = { updates: "kitupdate", network: "speed", optimize: "speed" };   // (offsite: Harrbor backups > Off-site)
  function umbrelGo(path) {   // a page of Umbrel's, the way its own links go there (no reload)
    if (location.pathname + location.search === path) return;
    history.pushState(null, "", path); window.dispatchEvent(new PopStateEvent("popstate", { state: null }));
  }
  function ntOpen(tab) {
    if (tab === "ai") return umbrelGo("/settings/mcp");   // full server access lives in Umbrel's AI agents window now
    if (tab === "offsite") return openBackups("offsite");
    if (NT_NATIVE[tab]) openNative(NT_NATIVE[tab]); else openStudio(tab);
  }
  function ntDo(n, a) { if (a.fn) { delete NT.local[n.id]; ntPaint(); a.fn(); } else if (a.tab) ntOpen(a.tab); else if (a.do) ntAct(n, a.do, a.arg); }
  NT.toasts = {};   // notice id -> Umbrel's toast id (shown once per page load, as Umbrel does with its own)
  NT.shown = {};
  function ntToasts(list) {
    var want = {};
    list.forEach(function (n) {
      want[n.id] = 1;
      if (NT.shown[n.id]) return;
      NT.shown[n.id] = 1;
      var acts = n.actions || [], fn = n.level === "bad" ? umToast.error : n.level === "warn" ? umToast.warning : umToast.info;
      var opt = { id: "harrbor-" + n.id, description: n.text, duration: Infinity, className: "studio-umtoast", area: "settings",
        onDismiss: function () { if (NT.toasts[n.id] && !NT.toasts[n.id].gone) { delete NT.toasts[n.id]; ntAct(n, "later"); } } };
      // like Umbrel's own toasts: one action. A window to look at wins (the whole toast is "View"); else the one button.
      var go = acts.filter(function (a) { return a.tab; })[0] || acts[0];
      if (go) {
        opt.action = { label: go.tab ? "View" : go.label, onClick: function () { delete NT.toasts[n.id]; ntDo(n, go); } };
        if (go.tab) opt.fullClick = true;
      }
      try { NT.toasts[n.id] = { tid: fn(n.title, opt) }; } catch (e) { NT.shown[n.id] = 0; }
    });
    Object.keys(NT.toasts).forEach(function (id) {   // a situation that's over (or notices switched off): its toast goes
      if (want[id]) return;
      var t = NT.toasts[id]; t.gone = true; delete NT.toasts[id]; delete NT.shown[id];
      try { umToast.dismiss(t.tid); } catch (e) {}
    });
  }
  function ntPaint() {
    var list = noticesOn() ? NT.server.concat(Object.keys(NT.local).map(function (k) { return NT.local[k]; })) : [];
    var order = { bad: 0, warn: 1, info: 2 };
    var rank = function (n) { return n.level in order ? order[n.level] : 2; };
    list.sort(function (a, b) { return rank(a) - rank(b) || (b.local ? 1 : 0) - (a.local ? 1 : 0); });
    if (umToast) { if (NT.box) { NT.box.remove(); NT.box = null; } return ntToasts(list); }
    if (!umToastLook && list.length) { findUmbrelToast().then(function () { ntPaint(); }); return; }
    if (!list.length) { if (NT.box) { NT.box.remove(); NT.box = null; } return; }
    if (!NT.box || !NT.box.isConnected) { NT.box = el("div", { class: "studio-notices", role: "region", "aria-label": "Notices" }); document.body.appendChild(NT.box); }
    NT.box.innerHTML = "";
    list.slice(0, 3).forEach(function (n) {
      var acts = (n.actions || []).map(function (a) {
        return el("button", { type: "button", class: "studio-notice-btn", text: a.label, onclick: function () {
          ntDo(n, a); } });
      });
      NT.box.appendChild(el("div", { class: "studio-notice is-" + (n.level || "info") }, [
        el("div", { class: "studio-notice-top" }, [el("b", { text: n.title }),
          el("button", { type: "button", class: "studio-notice-x", "aria-label": "Don't show this again", title: "Don't show this again", text: "×", onclick: function () { ntAct(n, "hide"); } })]),
        el("div", { class: "studio-notice-text", text: n.text }),
        el("div", { class: "studio-notice-acts" }, acts.concat([el("button", { type: "button", class: "studio-notice-btn is-quiet", text: "Later", onclick: function () { ntAct(n, "later"); } })]))
      ]));
    });
    if (list.length > 3) NT.box.appendChild(el("div", { class: "studio-notice-more", text: "+" + (list.length - 3) + " more after these" }));
  }
  // the connection, as this page sees it: several slow answers from the server within a few minutes
  try {
    new PerformanceObserver(function (l) {
      l.getEntries().forEach(function (e) {
        if (e.name.indexOf(location.origin) !== 0 || !/\/(trpc|studio\/api)\//.test(e.name) || /\/studio\/api\/diag\//.test(e.name)) return;
        if (e.duration > 4000) NT.slow.push(Date.now());
      });
      NT.slow = NT.slow.filter(function (t) { return Date.now() - t < 180000; });
      if (NT.slow.length >= 3) ntLocal("conn-slow", { level: "warn", title: "The connection to the server is slow",
        text: "Several answers took more than 4 seconds in the last few minutes. A network test shows which part of the way is slow.",
        actions: [{ label: "Run network diagnostics", tab: "network" }] });
    }).observe({ type: "resource", buffered: false });
  } catch (e) {}
  window.addEventListener("offline", function () { setStudioOnline(false); });
  window.addEventListener("online", function () { setStudioOnline(true); });
  setTimeout(function () { noticeLoad(true); }, 10000);
  setInterval(function () { if (document.visibilityState === "visible") noticeLoad(true); }, 15 * 60000);
  document.addEventListener("visibilitychange", function () { if (document.visibilityState === "visible") noticeLoad(); });

  // ------------------------------------------------------------------ the dashboard's identity as an installed app
  function useManifest() {
    var links = document.querySelectorAll('link[rel="manifest"]');
    var want = location.origin + "/studio/manifest.webmanifest";
    if (!links.length) { var l = document.createElement("link"); l.rel = "manifest"; l.href = want; (document.head || document.documentElement).appendChild(l); return; }
    [].forEach.call(links, function (l) { if (l.href !== want) l.href = want; });
  }
  useManifest();
  document.addEventListener("DOMContentLoaded", useManifest);

  // ---- App tab
  function optRow(title, sub, control) {
    return el("div", { class: "studio-look" }, [el("div", { class: "studio-look-head" }, [
      el("div", {}, [el("div", { class: "studio-label", text: title }), el("div", { class: "studio-sub", text: sub })]), control])]);
  }
  function renderSpeed(body, status) {
    var W = config.windows || {}, row = optRow, L = config.layout;
    body.appendChild(el("div", { class: "studio-section-head" }, [el("div", {}, [el("div", { class: "studio-h", text: "Optimizations" }),
      el("div", { class: "studio-sub", text: "App windows, performance and notifications." })])]));
    body.appendChild(el("div", { class: "studio-label studio-group-title", text: "Apps" }));
    body.appendChild(row("Open apps in the dashboard",
      "Apps open as windows in the dashboard, with a bar to switch between them. When off, each app opens in a new browser tab. Nextcloud always opens in a new tab.",
      toggle(W.inside !== false, "Open apps in the dashboard", function (on) {
        config.windows = Object.assign({}, config.windows || {}, { inside: on });
        save().then(function () { say(status, on ? "Apps open in the dashboard." : "Apps open in new tabs."); })
          .catch(function (err) { say(status, "Could not save: " + err.message, true); });
      })));
    if (!framesOk) body.appendChild(el("div", { class: "studio-note", text: "Apps currently open in new tabs because the dashboard's tunnel route points to port 80. Point it to the app router (port 8791) to open apps in the dashboard." }));
    body.appendChild(el("div", { class: "studio-label studio-group-title", text: "Settings" }));
    body.appendChild(row("Show all of Umbrel's settings",
      "Shows the settings that do nothing on this server: Wallpaper (Appearance replaces it), File sharing, Migration Assistant, Wi-Fi, and in Advanced settings the Beta Program, Network, Thunderbolt and Remote Tor access. Settings search finds them either way.",
      toggle(L.umbrelAll, "Show all of Umbrel's settings", function (on) {
        L.umbrelAll = on; umbrelTidy();
        save().then(function () { say(status, on ? "All of Umbrel's settings are shown." : "Settings that do nothing on this server are hidden."); })
          .catch(function (err) { say(status, "Could not save: " + err.message, true); });
      })));
    body.appendChild(el("div", { class: "studio-label studio-group-title", text: "Performance" }));
    body.appendChild(row("Faster animations", "Windows, icons and wallpapers animate about three times faster.",
      toggle(L.snappy, "Faster animations", function (on) {
        L.snappy = on; applyLayout();
        save().then(function () { say(status, on ? "Faster animations on." : "Faster animations off."); }).catch(function (err) { say(status, "Could not save: " + err.message, true); });
      })));
    body.appendChild(el("div", { class: "studio-label studio-group-title", text: "Notifications" }));
    body.appendChild(row("Show notifications on this device",
      "Shown as Umbrel's notifications (top right): updates, failed off-site backups, low disk space or memory, stopped apps and an active AI console.",
      toggle(noticesOn(), "Show notifications", function (on) {
        try { localStorage.setItem(NT_KEY, on ? "on" : "off"); } catch (e) {}
        if (on) { NT.at = 0; noticeLoad(true); say(status, "Notifications on."); } else { ntPaint(); say(status, "Notifications off on this device."); }
      })));
  }
  function renderIdentity(body, status) {
    var I = config.identity || {};
    body.appendChild(el("div", { class: "studio-section-head" }, [el("div", {}, [el("div", { class: "studio-h", text: "Installed as an app" }),
      el("div", { class: "studio-sub", text: "The name and colour shown when the dashboard is installed as an app." })])]));
    var nameIn = el("input", { class: "studio-text", type: "text", maxlength: "60", "aria-label": "App name", placeholder: (location.hostname.split(".")[0] || "Umbrel").replace(/^./, function (c) { return c.toUpperCase(); }), value: I.name || "" });
    var colIn = el("input", { class: "studio-color", type: "color", "aria-label": "App colour", value: /^#[0-9a-f]{6}$/i.test(I.color || "") ? I.color : "#000000" });
    function persist() {
      config.identity = Object.assign({}, config.identity || {}, { name: nameIn.value.trim(), color: colIn.value });
      save().then(function () { say(status, "Saved. Installed copies pick it up the next time they start."); })
        .catch(function (err) { say(status, "Could not save: " + err.message, true); });
    }
    var hex = el("span", { class: "studio-colour-hex", text: colIn.value });
    nameIn.addEventListener("change", persist); colIn.addEventListener("change", persist);
    colIn.addEventListener("input", function () { hex.textContent = colIn.value; });
    body.appendChild(el("div", { class: "studio-look" }, [
      el("div", { class: "studio-line studio-ident" }, [el("span", { class: "studio-slider-label", text: "Name" }), nameIn]),
      el("div", { class: "studio-line studio-ident" }, [el("span", { class: "studio-slider-label", text: "Colour" }), el("div", { class: "studio-colour-wrap" }, [colIn, hex])]),
      el("div", { class: "studio-sub studio-ident-hint", text: "Install it: Firefox on Windows: web apps button in the address bar > Add to taskbar. Firefox on Android: menu (\u22ee) > Add app to Home screen." })
    ]));
  }

  // ---- Updates tab: update buttons, saved versions to go back to, and what changed (to share when asking for help)
  var updState = menuCacheGet("updates", null), updPoll = null, updOpen = {}, updAt = 0;
  function updApi(method, path, body) { return api(method, "/updates" + path, body ? JSON.stringify(body) : undefined, body ? "application/json" : undefined); }
  var MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
  function fmtWhen(s) {   // "2026-11-26T18:04:14Z" (UTC, shown in this device's time) or older "2026-11-26 15:10:02" -> "26 Nov 23:04"
    var p2 = function (n) { return (n < 10 ? "0" : "") + n; };
    if (/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$/.test(s || "")) {
      var d = new Date(s);
      return d.getDate() + " " + MONTHS[d.getMonth()] + " " + p2(d.getHours()) + ":" + p2(d.getMinutes());
    }
    var m = /^(\d{4})-?(\d\d)-?(\d\d)[ -T]?(\d\d):?(\d\d)/.exec(s || "");
    if (!m) return s || "";
    return (+m[3]) + " " + MONTHS[+m[2] - 1] + " " + m[4] + ":" + m[5];
  }
  // the list look of AI Access > Activity, used for saved versions, history, saved backups and the backups folder:
  // a dark recessed box that scrolls, one compact row per entry, buttons on the right, details opening inside the row
  function logList(label, extraClass) {
    return el("div", { class: "studio-log" + (extraClass ? " " + extraClass : ""), role: "list", "aria-label": label });
  }
  function logRow(o) {
    var titleKids = [o.title].concat((o.chips || []).filter(Boolean));
    var main = el("div", { class: "studio-log-main" }, [el("div", { class: "studio-log-title" }, titleKids),
      o.sub ? el("div", { class: "studio-log-sub", text: o.sub }) : null]);
    var row = el("div", { class: "studio-log-row" + (o.when === undefined ? " is-nowhen" : "") + (o.actions && o.actions.length === 1 ? " is-one" : ""), role: "listitem" }, [
      o.when !== undefined ? el("span", { class: "studio-log-when", text: o.when }) : null, main,
      (o.actions && o.actions.length) ? el("div", { class: "studio-log-actions" }, o.actions) : null]);
    return row;
  }
  function logChip(text, kind) { return el("span", { class: "studio-upd-chip" + (kind ? " is-" + kind : ""), text: text }); }
  function logBtn(text, onclick, opts) {
    opts = opts || {};
    return el("button", { type: "button", class: "studio-btn studio-btn-xs" + (opts.bad ? " studio-btn-bad" : "") + (opts.gold ? " studio-btn-gold" : ""),
      text: text, disabled: opts.disabled || null, onclick: onclick });
  }
  function fmtMs(ms) { var d = new Date(ms); return isNaN(d) ? "" : fmtWhen(d.toISOString().replace(/\.\d+Z$/, "Z")); }
  function counts(list) {   // "3 wallpapers, 2 themes" (zeros left out); "Umbrel's own look" when everything is zero
    var out = list.filter(function (x) { return x[0]; }).map(function (x) { return plural(x[0], x[1]); });
    return out.length ? out.join(", ") : "Umbrel defaults";
  }
  function plural(n, word) { return n + " " + word + (n === 1 ? "" : "s"); }
  function shortVer(v) { return String(v || "").split(" ")[0]; }
  function verText(studio, kit) {   // one version for everything since 2.12.0; older saved versions may differ
    var a = shortVer(studio), b = shortVer(kit);
    if (a && b && a !== b) return "Studio " + a + " \u00b7 kit " + b;
    return "kit " + (a || b || "?");
  }

  function copyText(text, status) {
    function fallback() {
      var ta = el("textarea", { class: "studio-upd-copy", readonly: "readonly" }); ta.value = text;
      document.body.appendChild(ta); ta.select();
      var ok = false; try { ok = document.execCommand("copy"); } catch (e) {}
      ta.remove();
      say(status, ok ? "Report copied to clipboard." : "Could not copy by itself: select the report text and copy it.", !ok);
    }
    if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(text).then(function () { say(status, "Report copied to clipboard."); }, fallback);
    else fallback();
  }
  // kit 2.18.4: Studio's own confirm and text boxes. The browser's confirm() and prompt() do nothing inside the
  // Android app (GeckoView shows no page dialogs), so buttons that asked first never went ahead there.
  function ask(msg, okText) {
    return new Promise(function (resolve) {
      var lines = String(msg).split("\n\n");
      var box = el("div", { class: "studio-ask", role: "dialog", "aria-modal": "true" });
      var shade = el("div", { class: "studio-ask-shade" }, [box]);
      function close(v) { shade.remove(); document.removeEventListener("keydown", key, true); resolve(v); }
      function key(e) { if (e.key === "Escape") { e.stopPropagation(); close(false); } if (e.key === "Enter") { e.stopPropagation(); e.preventDefault(); close(true); } }
      box.appendChild(el("div", { class: "studio-ask-title", text: lines[0] }));
      lines.slice(1).forEach(function (t) { box.appendChild(el("div", { class: "studio-ask-text", text: t })); });
      var no = el("button", { type: "button", class: "studio-btn", text: "Cancel", onclick: function () { close(false); } });
      var yes = el("button", { type: "button", class: "studio-btn studio-btn-gold", text: okText || "Continue", onclick: function () { close(true); } });
      box.appendChild(el("div", { class: "studio-ask-actions" }, [no, yes]));
      shade.addEventListener("click", function (e) { if (e.target === shade) close(false); });
      document.addEventListener("keydown", key, true);
      document.body.appendChild(shade);
      setTimeout(function () { yes.focus(); }, 30);
    });
  }
  function askIf(cond, msg) { return cond ? ask(msg) : Promise.resolve(true); }
  function askText(msg, value) {
    return new Promise(function (resolve) {
      var input = el("input", { type: "text", class: "studio-text", value: value || "", maxlength: "60" });
      var box = el("div", { class: "studio-ask", role: "dialog", "aria-modal": "true" });
      var shade = el("div", { class: "studio-ask-shade" }, [box]);
      function close(v) { shade.remove(); resolve(v); }
      input.addEventListener("keydown", function (e) { if (e.key === "Enter") { e.preventDefault(); close(input.value); } if (e.key === "Escape") { e.stopPropagation(); close(null); } });
      box.appendChild(el("div", { class: "studio-ask-title", text: msg }));
      box.appendChild(input);
      box.appendChild(el("div", { class: "studio-ask-actions" }, [
        el("button", { type: "button", class: "studio-btn", text: "Cancel", onclick: function () { close(null); } }),
        el("button", { type: "button", class: "studio-btn studio-btn-gold", text: "Save", onclick: function () { close(input.value); } })]));
      shade.addEventListener("click", function (e) { if (e.target === shade) close(null); });
      document.body.appendChild(shade);
      setTimeout(function () { input.focus(); input.select(); }, 30);
    });
  }
  function stateChip(st) {
    var t = { queued: "waiting", running: "working", done: "done", failed: "failed", restarting: "restarting", interrupted: "interrupted" }[st] || st;
    return el("span", { class: "studio-upd-chip is-" + st, text: t });
  }
  function startJob(action, arg, status, question) {
    askIf(question, question).then(function (ok) { if (!ok) return;
    say(status, "Starting...");
    updApi("POST", "/run", { action: action, arg: arg || "" }).then(function () { say(status, ""); loadUpdates(); })
      .catch(function (err) { say(status, err.message, true); });
    });
  }
  // kit 2.29, update guard: Umbrel's own Update buttons (App Store, the app's page, Update all) send apps.update over
  // Umbrel's WebSocket. Studio holds that message, asks first (from -> to, tested with this kit or not), and on Yes
  // runs the kit's guarded update instead (restore point, update, health check, the version recorded as tested).
  // Umbrel's page gets an answer either way, so its buttons never hang.
  function guardText(g) {
    var to = g.to ? " to " + g.to : "";
    var tested = !g.to ? "" : g.to_tested ? "This version was tested with your Harrbor kit." :
      "This version has not been tested with your Harrbor kit yet" + (g.tested_version ? " (tested: " + g.tested_version + ")" : "") + ". If it works, it is recorded as tested.";
    return "Update " + (g.name || g.app) + to + "?\n\n" + (g.from ? "Now: " + g.from + ". " : "") + tested + "\n\nHarrbor saves a restore point first. " +
      "App updates convert app data, so the restore point can't undo the app itself" + (/nextcloud/.test(g.app) ? " (Nextcloud upgrades its database)" : "") +
      ". You can follow it in Settings > Software update.";
  }
  function guardUpdate(appId, done) {
    if (!/^[a-z0-9-]{1,60}$/.test(appId || "")) return done({ ok: false, message: "Not an app" });
    updApi("GET", "/guard?app=" + encodeURIComponent(appId)).catch(function () { return { app: appId, name: appId }; }).then(function (g) {
      return ask(guardText(g), "Update").then(function (yes) {
        if (!yes) return done({ ok: false, message: "Update cancelled" });
        updApi("POST", "/run", { action: "app", arg: appId }).then(function () {
          done({ ok: true }); updState = null;
          if (umToast) try { umToast("Updating " + (g.name || appId) + " safely", { description: "A restore point first. Follow it in Settings > Software update.", duration: 6000 }); } catch (e) {}
        }).catch(function (err) { done({ ok: false, message: "Could not start the update: " + err.message }); });
      });
    });
  }
  (function hookUpdates() {
    var send = WebSocket.prototype.send;
    WebSocket.prototype.send = function (d) {
      if (typeof d !== "string" || d.indexOf("apps.update") < 0 || !/\/trpc/.test(this.url || "")) return send.apply(this, arguments);
      var msgs;
      try { msgs = JSON.parse(d); } catch (e) { return send.apply(this, arguments); }
      var list = Array.isArray(msgs) ? msgs : [msgs];
      var held = list.filter(function (m) { return m && m.method === "mutation" && m.params && m.params.path === "apps.update"; });
      if (!held.length) return send.apply(this, arguments);
      var rest = list.filter(function (m) { return held.indexOf(m) < 0; });
      if (rest.length) send.call(this, JSON.stringify(Array.isArray(msgs) ? rest : rest[0]));
      var ws = this;
      held.forEach(function (m) {
        guardUpdate(m.params.input && m.params.input.appId, function (r) {
          var reply = r.ok ? { id: m.id, result: { type: "data", data: true } } :
            { id: m.id, error: { message: r.message, code: -32603, data: { code: "BAD_REQUEST", httpStatus: 400, path: "apps.update", zodError: null } } };
          try { ws.dispatchEvent(new MessageEvent("message", { data: JSON.stringify(reply) })); } catch (e) {}
        });
      });
    };
  })();
  // Cloudflare's saved copy (the server kit's edge Worker keeps the dashboard page and the App Store list
  // at the Cloudflare server nearest you). After an update that changes the dashboard, it is retired so
  // nobody gets the old page; the Worker checks the login with the server before doing it.
  var EDGE_AFTER = { umbrel: 1, kit: 1, restore: 1 }, EDGE_SEEN = "umbrel-studio-edge-cleared";
  function edgeSeen() { try { return JSON.parse(localStorage.getItem(EDGE_SEEN) || "[]"); } catch (e) { return []; } }
  function clearEdge() {
    return fetch("/__edge/clear", { method: "POST", headers: { Authorization: "Bearer " + token() } }).then(function (r) {
      return r.json().catch(function () { return {}; }).then(function (j) {
        if (r.ok && j.ok) return j;
        throw new Error(r.status === 403 ? "not signed in" : "Cloudflare's edge Worker is not set up (Server Kit: setup.sh install speed)");
      });
    });
  }
  function clearEdgeAfterUpdates(S) {
    var seen = edgeSeen(), todo = (S && S.history || []).filter(function (h) { return h.state === "done" && EDGE_AFTER[h.action] && seen.indexOf(h.id) < 0; });
    if (!todo.length) return;
    clearEdge().then(function () {
      seen = seen.concat(todo.map(function (h) { return h.id; })).slice(-40);
      try { localStorage.setItem(EDGE_SEEN, JSON.stringify(seen)); } catch (e) {}
    }).catch(function () { /* tried again the next time the Updates tab opens */ });
  }
  var updAutoPoll = null;
  function loadUpdates() {
    updAt = Date.now();
    var had = updState && !updState.error ? JSON.stringify(updState) : "";
    return updApi("GET", "").then(function (j) {
      updState = j; updAt = Date.now(); menuCacheSet("updates", j); clearEdgeAfterUpdates(j);
      var h0 = j && j.history && j.history[0];   // an update just finished: has it changed Studio's files?
      if (h0 && h0.state === "done" && h0.id !== lastDoneJob) { if (lastDoneJob !== null) checkStudioFiles(true); lastDoneJob = h0.id; }
      if (JSON.stringify(j) !== had && panel && (activeTab === "updates" || activeTab === "backup")) openStudio();
      return j;
    }).catch(function (err) {
      if (!had || studioOnline) { updState = { error: err.message }; if (panel && (activeTab === "updates" || activeTab === "backup")) openStudio(); }
    });
  }
  function jobBox(job, status) {
    var box = el("div", { class: "studio-upd-job" });
    var head = el("div", { class: "studio-upd-jobhead" }, [el("b", { text: job.title }), stateChip(job.state), el("span", { class: "studio-sub", text: fmtWhen(job.started) + (job.note ? " \u00b7 " + job.note : "") })]);
    var logEl = el("pre", { class: "studio-upd-log", text: "..." });
    box.appendChild(head); box.appendChild(logEl);
    var note = el("div", { class: "studio-sub" });
    box.appendChild(note);
    function poll() {
      if (!box.isConnected) { clearTimeout(updPoll); return; }
      updApi("GET", "/job?id=" + encodeURIComponent(job.id)).then(function (j) {
        note.textContent = "";
        var lines = (j.log || "").trim().split("\n");
        logEl.textContent = lines.slice(-14).join("\n") || "...";
        logEl.scrollTop = logEl.scrollHeight;
        head.replaceChild(stateChip(j.state), head.children[1]);
        if (j.state === "running" || j.state === "queued" || j.state === "restarting") { updPoll = setTimeout(poll, j.state === "restarting" ? 5000 : 2000); return; }
        updOpen[j.id] = true;
        loadUpdates();
      }).catch(function () {
        // the server restarts parts of itself during some updates; keep trying quietly
        note.textContent = "The server is busy restarting something; reconnecting... (this is normal during Ubuntu, Docker and UmbrelOS updates)";
        updPoll = setTimeout(poll, 5000);
      });
    }
    clearTimeout(updPoll); updPoll = setTimeout(poll, 300);
    return box;
  }
  function detailsBox(id, status) {
    var box = el("div", { class: "studio-upd-details", text: "Loading..." });
    updApi("GET", "/job?id=" + encodeURIComponent(id)).then(function (j) {
      box.innerHTML = "";
      if (j.error) box.appendChild(el("div", { class: "studio-note", text: "Error: " + j.error }));
      if (j.action !== "check") {
        box.appendChild(el("div", { class: "studio-label", text: "What changed" }));
        box.appendChild(el("pre", { class: "studio-upd-log is-tall", text: j.changes_text || "(no comparison was recorded)" }));
      }
      box.appendChild(el("div", { class: "studio-label", text: "Log" }));
      box.appendChild(el("pre", { class: "studio-upd-log", text: (j.log || "").trim().split("\n").slice(-40).join("\n") }));
      if (j.share) box.appendChild(el("div", { class: "studio-actions" }, [
        el("button", { type: "button", class: "studio-btn studio-btn-gold", text: "Copy diagnostic report", onclick: function () { copyText(j.share, status); } }),
        el("span", { class: "studio-sub", text: "What was done, what changed, the server's health and the log. No passwords or tokens." })
      ]));
    }).catch(function (err) { box.textContent = "Could not load: " + err.message; });
    return box;
  }
  function renderUpdates(body, status) {
    if (panelMode && panelMode.row === "kitupdate") return renderUpdatesNative(body, status);
    body.appendChild(el("div", { class: "studio-section-head" }, [
      el("div", {}, [el("div", { class: "studio-h", text: "Updates" }),
        el("div", { class: "studio-sub", text: "Updates for Ubuntu, UmbrelOS, apps and Umbrel Studio. A restore point is saved before each update." })])
    ]));
    var offU = offlineNoteEl(); if (offU) body.appendChild(offU);
    if (!updState || (studioOnline && Date.now() - updAt > 15000)) {
      if (studioOnline || !updState) loadUpdates();
      if (!updState) { body.appendChild(el("div", { class: "studio-sub", text: "Loading..." })); return; }
    }
    if (updState.error) {
      body.appendChild(el("div", { class: "studio-note", text: updState.error }));
      body.appendChild(el("button", { type: "button", class: "studio-btn", text: "Try again", onclick: function () { updState = null; openStudio(); } }));
      return;
    }
    var S = updState, c = S.check, busy = !!S.job;
    if (S.job) body.appendChild(jobBox(S.job, status));
    var dis = busy ? "disabled" : null;

    var checkBtn = el("button", { type: "button", class: "studio-btn studio-btn-gold", text: "Check for updates", disabled: dis,
      onclick: function () { startJob("check", "", status); } });
    body.appendChild(el("div", { class: "studio-row" }, [
      el("div", {}, [el("div", { class: "studio-label", text: S.checking ? "Checking for updates..." :
          c ? "Last checked " + fmtWhen(c.checked) + (c.stale ? " \u00b7 checking again soon" : "") : "Not checked yet" }),
        el("div", { class: "studio-sub", text: "Checks automatically every " + (S.check_every_h || 6) + " hours, after a restart and after each update. Checking does not install anything." })]), checkBtn]));
    clearTimeout(updAutoPoll);
    if (S.checking) updAutoPoll = setTimeout(function () { if (panel && activeTab === "updates") loadUpdates(); }, 6000);

    // Ubuntu, UmbrelOS and apps side by side (kit 2.17)
    function tile(title, state, text, kids) {
      return el("div", { class: "studio-upd-tile is-" + state }, [el("div", { class: "studio-upd-tile-head" }, [el("span", { class: "studio-upd-dot" }), el("span", { class: "studio-label", text: title })]),
        el("div", { class: "studio-sub", text: text })].concat(kids || []));
    }
    var u = c && c.ubuntu;
    var uBtns = [];
    if (u && u.count) uBtns.push(el("button", { type: "button", class: "studio-btn studio-btn-sm", text: "Update", disabled: dis, onclick: function () {
      startJob("ubuntu", "", status, "Update Ubuntu now (" + u.count + " package(s))?\n\nA restore point is saved first, but Ubuntu updates cannot be undone by restoring it. " +
        (u.docker.length ? "Docker is included: the dashboard, Nextcloud and the apps are offline for 2-3 minutes.\n\n" : "\n") + "For a complete undo, take a Contabo snapshot first.");
    } }));
    if (u && u.reboot_needed) uBtns.push(el("button", { type: "button", class: "studio-btn studio-btn-sm", text: "Restart server", disabled: dis, onclick: function () {
      startJob("reboot", "", status, "Restart the server now? Everything is offline for 2-3 minutes and starts again automatically.");
    } }));
    var uState = !u ? "unknown" : u.count || u.reboot_needed ? "due" : "ok";
    var uText = !u ? "Not checked" : u.count ? u.count + " update" + (u.count === 1 ? "" : "s") + (u.security ? " (" + u.security + " security)" : "") + (u.docker.length ? ". Includes Docker: 2-3 minutes offline." : "") :
      u.reboot_needed ? "Restart required" : "Up to date";
    if (u && u.held && u.held.length) uText += ". " + u.held.length + " more held back by Ubuntu's gradual rollout; they install with a later update.";
    var o = c && c.umbrel;
    var oState = !o ? "unknown" : o.update ? "due" : "ok";
    var oText = !o ? "Not checked" : (o.version || "") + (!o.known ? " \u00b7 could not check" : o.update ? " \u00b7 update available" : " \u00b7 up to date");
    var oBtn = o && o.update ? el("button", { type: "button", class: "studio-btn studio-btn-sm", text: "Update", disabled: dis, onclick: function () {
      startJob("umbrel", "", status, "Update UmbrelOS now?\n\nA restore point is saved first and can undo this update. The dashboard is offline for 2-3 minutes.");
    } }) : null;
    var a = c && c.apps, aKids = [];
    var aState = !a || !a.known ? "unknown" : a.updates.length ? "due" : "ok";
    var aText = !a ? "Not checked" : !a.known ? "Use the Umbrel App Store" : a.updates.length ? a.updates.length + " update" + (a.updates.length === 1 ? "" : "s") : "Up to date";
    if (a && a.known) a.updates.forEach(function (x) {
      var cur = (a.installed || {})[x.id] || "?";
      // kit 2.18.16: the app and its versions on their own lines, its Update button below like the other tiles'
      aKids.push(el("div", { class: "studio-upd-app" }, [
        el("div", { class: "studio-upd-app-name", text: seenApps[x.id] || x.id }),
        el("div", { class: "studio-upd-app-ver", text: cur + " \u2192 " + x.version }),
        el("div", { class: "studio-upd-tile-actions" }, [el("button", { type: "button", class: "studio-btn studio-btn-sm", text: "Update", disabled: dis, onclick: function () {
          startJob("app", x.id, status, "Update " + (seenApps[x.id] || x.id) + " to " + x.version + "?\n\nApp updates convert app data, so restoring a restore point cannot undo them" +
            (/nextcloud/.test(x.id) ? " (Nextcloud upgrades its database)" : "") + ". For a complete undo, take a Contabo snapshot first.");
        } })])]));
    });
    body.appendChild(el("div", { class: "studio-upd-tiles" }, [
      tile("Ubuntu and Docker", uState, uText, uBtns.length ? [el("div", { class: "studio-upd-tile-actions" }, uBtns)] : []),
      tile("UmbrelOS", oState, oText + (o ? " (pinned)" : ""), oBtn ? [el("div", { class: "studio-upd-tile-actions" }, [oBtn])] : []),
      tile("Umbrel apps", aState, aText, aKids)
    ]));

    // Studio and the installers
    var v = S.versions || (c && c.studio) || {};   // what is installed now (older servers: as of the last check)
    var kitIn = el("input", { type: "file", accept: ".zip,application/zip", class: "studio-file" });
    kitIn.addEventListener("change", function () {
      var f = kitIn.files && kitIn.files[0]; if (!f) return;
      ask("Install " + f.name + "?\n\nThis updates Umbrel Studio, the app router and the server installers. A restore point is saved first and can undo it.").then(function (ok) { if (!ok) { kitIn.value = ""; return; }
      say(status, "Uploading " + f.name + "...");
      fetch(API + "/updates/kit", { method: "POST", headers: { Authorization: "Bearer " + token(), "Content-Type": "application/zip" }, body: f })
        .then(function (r) { return r.json().catch(function () { return {}; }).then(function (j) { if (!r.ok) throw new Error(j.error || ("HTTP " + r.status)); return j; }); })
        .then(function () { say(status, ""); loadUpdates(); }).catch(function (err) { kitIn.value = ""; say(status, "Could not install it: " + err.message, true); });
    });
  });
    body.appendChild(el("div", { class: "studio-row" }, [
      el("div", {}, [el("div", { class: "studio-label", text: "Umbrel Studio" }),
        el("div", { class: "studio-sub", text: "Kit " + VERSION + (v.kit && v.kit.split(" ")[0] !== VERSION ? " (kit " + v.kit.split(" ")[0] + " installed: reload the page)" : "") +
          (v.kit_note ? " \u2014 " + v.kit_note : "") + ". A kit file updates Studio, the app router and the server installers." }),
        (function () {   // every part carries the kit's version: say so, or name the ones that do not
          var all = Object.assign({ "server": v.server, "app router": v.router, "kit": shortVer(v.kit) }, v.parts || {});
          var off = Object.keys(all).filter(function (k) { return all[k] && shortVer(all[k]) !== VERSION; });
          return el("div", { class: "studio-sub studio-ver-parts" + (off.length ? " is-off" : ""), text: off.length ?
            "Not at " + VERSION + ": " + off.map(function (k) { return k + " " + shortVer(all[k]); }).join(", ") + ". Install the kit file again to fix this." :
            "All components at " + VERSION + ".", title: Object.keys(all).join(", ") });
        })()]),
      el("label", { class: "studio-btn" + (busy ? " is-disabled" : "") }, ["Install kit file", busy ? null : kitIn])]));

    body.appendChild(el("div", { class: "studio-sub studio-gap" }, ["Restore points saved before each update are in ",
      el("button", { type: "button", class: "studio-link", text: "Backup \u2192 Restore points", onclick: function () { openStudio("restore"); } }), "."]));
    // history
    body.appendChild(el("div", { class: "studio-label studio-group-title", text: "Update history" }));
    body.appendChild(el("div", { class: "studio-sub", text: "The last 40 updates, with logs." }));
    var hist = logList("History", "studio-log-tall");
    (S.history || []).forEach(function (h) {
      var row, btn = logBtn(updOpen[h.id] ? "Hide" : "Details", function () {
        updOpen[h.id] = !updOpen[h.id];
        btn.textContent = updOpen[h.id] ? "Hide" : "Details";
        var d = row.querySelector(".studio-log-detail");
        if (d) d.remove();
        if (updOpen[h.id]) row.appendChild(el("div", { class: "studio-log-detail" }, [detailsBox(h.id, status)]));
      });
      row = logRow({ when: fmtWhen(h.started), title: h.title, chips: [stateChip(h.state)],
        sub: (h.note || "") + (h.error ? (h.note ? " \u00b7 " : "") + h.error : ""), actions: [btn] });
      if (updOpen[h.id]) row.appendChild(el("div", { class: "studio-log-detail" }, [detailsBox(h.id, status)]));
      hist.appendChild(row);
    });
    if (!(S.history || []).length) hist.appendChild(el("div", { class: "studio-log-empty", text: "Nothing yet." }));
    body.appendChild(hist);
  }

  // kit 2.23: the "Harrbor updates" window, in the shape of Umbrel's own umbrelOS update row: one status card at
  // the top, each part as a row with a status dot, and the history and saved versions in their own windows.
  var updWin = null;
  function updDot(state) { return el("span", { class: "studio-sdot is-" + state }); }
  var lockState = menuCacheGet("upd-lock", null), lockAt = 0;      // kit 2.29: Updates > Tested versions
  function renderUpdatesNative(body, status) {
    var offUN = offlineNoteEl(); if (offUN) body.appendChild(offUN);
    if (!updState || (studioOnline && Date.now() - updAt > 15000)) {
      if (studioOnline || !updState) loadUpdates();
      if (!updState) { body.appendChild(el("div", { class: "studio-sub", text: "Loading..." })); return; }
    }
    if (updState.error) {
      body.appendChild(el("div", { class: "studio-grp" }, [grpRow("Could not load updates", updState.error,
        el("button", { type: "button", class: "studio-btn studio-btn-sm", text: "Try again", onclick: function () { updState = null; openStudio(); } }))]));
      return;
    }
    var S = updState, c = S.check, busy = !!S.job, dis = busy ? "disabled" : null;
    var u = c && c.ubuntu, o = c && c.umbrel, a = c && c.apps;
    var uDue = u && (u.count || u.reboot_needed), oDue = o && o.update, aDue = a && a.known && a.updates.length;
    var v = S.versions || (c && c.studio) || {};
    var all = Object.assign({ "server": v.server, "app router": v.router, "kit": shortVer(v.kit) }, v.parts || {});
    var off = Object.keys(all).filter(function (k) { return all[k] && shortVer(all[k]) !== VERSION; });
    var due = (uDue ? 1 : 0) + (oDue ? 1 : 0) + (aDue ? a.updates.length : 0);
    // 1. the status card
    var line = S.checking ? "Checking for updates..." : !c ? "Not checked yet" :
      due ? due + " update" + (due === 1 ? "" : "s") + " available" : "Everything is up to date";
    body.appendChild(el("div", { class: "studio-grp studio-upd-top" }, [el("div", { class: "studio-grow" }, [
      el("span", { class: "studio-upd-top-icon", html: '<svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M21 12a9 9 0 1 1-3-6.7L21 8"/><path d="M21 3v5h-5"/></svg>' }),
      el("div", { class: "studio-grow-text" }, [el("div", { class: "studio-upd-top-title", text: "Harrbor " + VERSION }),
        el("div", { class: "studio-grow-sub" }, [updDot(S.checking ? "busy" : !c ? "unknown" : due ? "due" : "ok"), " " + line +
          (c && !S.checking ? " · checked " + fmtWhen(c.checked) : "")])]),
      el("button", { type: "button", class: "studio-btn studio-btn-sm", text: S.checking ? "Checking..." : "Check for updates", disabled: dis || (S.checking ? "disabled" : null),
        onclick: function () { startJob("check", "", status); } })])]));
    body.appendChild(el("div", { class: "studio-sub studio-upd-every", text: "Checks by itself every " + (S.check_every_h || 6) + " hours, after a restart and after each update. A restore point is saved before each update." }));
    clearTimeout(updAutoPoll);
    if (S.checking) updAutoPoll = setTimeout(function () { if (panel && activeTab === "updates") loadUpdates(); }, 6000);
    if (S.job) body.appendChild(jobBox(S.job, status));
    // 2. the parts
    body.appendChild(el("div", { class: "studio-label studio-grp-label", text: "Parts" }));
    var g = el("div", { class: "studio-grp" }); body.appendChild(g);
    var uBtns = [];
    if (u && u.count) uBtns.push(el("button", { type: "button", class: "studio-btn studio-btn-sm studio-btn-gold", text: "Update", disabled: dis, onclick: function () {
      startJob("ubuntu", "", status, "Update Ubuntu now (" + u.count + " package(s))?\n\nA restore point is saved first, but Ubuntu updates cannot be undone by restoring it. " +
        (u.docker.length ? "Docker is included: the dashboard, Nextcloud and the apps are offline for 2-3 minutes.\n\n" : "\n") + "For a complete undo, take a Contabo snapshot first.");
    } }));
    if (u && u.reboot_needed) uBtns.push(el("button", { type: "button", class: "studio-btn studio-btn-sm", text: "Restart server", disabled: dis, onclick: function () {
      startJob("reboot", "", status, "Restart the server now? Everything is offline for 2-3 minutes and starts again automatically.");
    } }));
    var uText = !u ? "Not checked" : u.count ? u.count + " update" + (u.count === 1 ? "" : "s") + (u.security ? ", " + u.security + " for security" : "") + (u.docker.length ? " · includes Docker (2-3 min offline)" : "") :
      u.reboot_needed ? "Restart needed to finish" : "Up to date";
    if (u && u.held && u.held.length) uText += " · " + u.held.length + " held back by Ubuntu for now";
    g.appendChild(grpRow([updDot(!u ? "unknown" : uDue ? "due" : "ok"), " Ubuntu and Docker"], uText, uBtns.length ? uBtns : null));
    g.appendChild(grpRow([updDot(!o ? "unknown" : oDue ? "due" : "ok"), " umbrelOS"], !o ? "Not checked" : (o.version || "") + (!o.known ? " · could not check" : oDue ? " · update available" : " · up to date") + " (pinned)",
      oDue ? el("button", { type: "button", class: "studio-btn studio-btn-sm studio-btn-gold", text: "Update", disabled: dis, onclick: function () {
        startJob("umbrel", "", status, "Update UmbrelOS now?\n\nA restore point is saved first and can undo this update. The dashboard is offline for 2-3 minutes.");
      } }) : null));
    g.appendChild(grpRow([updDot(!a || !a.known ? "unknown" : aDue ? "due" : "ok"), " Apps"], !a ? "Not checked" : !a.known ? "Updated from the Umbrel App Store" : aDue ? a.updates.length + " update" + (a.updates.length === 1 ? "" : "s") : "Up to date"));
    if (aDue) a.updates.forEach(function (x) {
      var cur = (a.installed || {})[x.id] || "?";
      g.appendChild(grpRow(el("span", { class: "studio-grow-indent", text: seenApps[x.id] || x.id }), cur + " → " + x.version,
        el("button", { type: "button", class: "studio-btn studio-btn-sm", text: "Update", disabled: dis, onclick: function () {
          startJob("app", x.id, status, "Update " + (seenApps[x.id] || x.id) + " to " + x.version + "?\n\nApp updates convert app data, so restoring a restore point cannot undo them" +
            (/nextcloud/.test(x.id) ? " (Nextcloud upgrades its database)" : "") + ". For a complete undo, take a Contabo snapshot first.");
        } })));
    });
    var kitIn = el("input", { type: "file", accept: ".zip,application/zip", class: "studio-file" });
    kitIn.addEventListener("change", function () {
      var f = kitIn.files && kitIn.files[0]; if (!f) return;
      ask("Install " + f.name + "?\n\nThis updates Harrbor (Studio, the app router and the server installers). A restore point is saved first and can undo it.").then(function (ok) { if (!ok) { kitIn.value = ""; return; }
        say(status, "Uploading " + f.name + "...");
        fetch(API + "/updates/kit", { method: "POST", headers: { Authorization: "Bearer " + token(), "Content-Type": "application/zip" }, body: f })
          .then(function (r) { return r.json().catch(function () { return {}; }).then(function (j) { if (!r.ok) throw new Error(j.error || ("HTTP " + r.status)); return j; }); })
          .then(function () { say(status, ""); loadUpdates(); }).catch(function (err) { kitIn.value = ""; say(status, "Could not install it: " + err.message, true); });
      });
    });
    var kitNote = (v.kit && v.kit.split(" ")[0] !== VERSION ? "Kit " + v.kit.split(" ")[0] + " installed: reload the page" : v.kit_note || "What's new is in Update history");
    g.appendChild(grpRow([updDot(off.length ? "due" : "ok"), " Harrbor kit"], off.length ? "Not at " + VERSION + ": " + off.map(function (k) { return k + " " + shortVer(all[k]); }).join(", ") + ". Install the kit file again." : kitNote,
      el("label", { class: "studio-btn studio-btn-sm" + (busy ? " is-disabled" : "") }, ["Install kit file", busy ? null : kitIn])));
    // 3. history and saved versions, each in its own window
    body.appendChild(el("div", { class: "studio-label studio-grp-label", text: "More" }));
    var m = el("div", { class: "studio-grp" }); body.appendChild(m);
    var h = S.history || [], sn = S.snapshots || [];
    m.appendChild(grpRow("Update history", h.length ? "Last: " + h[0].title + ", " + fmtWhen(h[0].started) : "Nothing yet", el("span", { class: "studio-grow-count", text: h.length ? String(h.length) : "" }),
      function () { openUpdWin("history", status); }));
    m.appendChild(grpRow("Saved versions", "Restore points made before each update, to go back to", el("span", { class: "studio-grow-count", text: sn.length ? String(sn.length) : "" }),
      function () { openUpdWin("saved", status); }));
    var lk = lockState, lkSub = !lk ? "Checking..." : lk.error ? "Could not read them: " + lk.error : !lk.has_lock ? "No versions.lock in the kit" :
      lk.untested.length ? lk.untested.length + " not tested: " + lk.untested.join(", ") : "Everything runs a version tested with this kit";
    m.appendChild(grpRow([updDot(!lk || lk.error ? "unknown" : lk.untested && lk.untested.length ? "due" : "ok"), " Tested versions"], lkSub, null,
      function () { openUpdWin("lock", status); }));
    if (studioOnline && (!lk || Date.now() - lockAt > 60000)) {
      lockAt = Date.now();
      var hadLk = lk && !lk.error ? JSON.stringify(lk) : "";
      updApi("GET", "/lock").then(function (j) { lockState = j; menuCacheSet("upd-lock", j); return j; })
        .catch(function (e) { if (!hadLk) lockState = { error: e.message }; })
        .then(function (j) { if ((!j || JSON.stringify(j) !== hadLk) && panel && activeTab === "updates") openStudio(); });
    }
    if (updWin && updWin.box && updWin.box.isConnected) updWin.fill();
  }
  function openUpdWin(which, status) {
    var content = el("div", {});
    function fill() {
      var oldList = content.querySelector(".studio-log"), prev = snapshotRows(oldList);
      content.textContent = "";
      if (which === "saved") return renderRestorePoints(content, status, prev);
      if (which === "lock") {     // kit 2.29: each part, the version running and the one tested with this kit
        var lk = lockState || {}, ll = logList("Tested versions", "studio-log-plain");
        (lk.items || []).forEach(function (i) {
          var row = logRow({ title: i.label, chips: [el("span", { class: "studio-upd-chip is-" + ({ tested: "done", untested: "failed" }[i.state] || "queued"), text: { tested: "tested", untested: "not tested" }[i.state] || "not in the lock" })],
            sub: (i.running || "?") + (i.state === "tested" ? " · tested" : i.state === "untested" ? " · not tested (tested: " + i.tested + ")" : " · not in the lock"), actions: [] });
          row.setAttribute("data-row-key", "lock-" + i.id);
          ll.appendChild(row);
        });
        if (!(lk.items || []).length) ll.appendChild(el("div", { class: "studio-log-empty", text: lk.error || "Checking..." }));
        diffRows(ll, prev);
        content.appendChild(ll);
        content.appendChild(el("div", { class: "studio-sub", text: "Updates through Harrbor record a version as tested once the app runs well after it. " +
          "The list comes from the kit's versions.lock" + (lk.lock_made ? " (made " + lk.lock_made + ")" : "") + "; a new server installs exactly these versions." }));
        return;
      }
      var S = updState || {}, hist = logList("History", "studio-log-tall studio-log-plain");
      (S.history || []).forEach(function (h) {
        var row, btn = logBtn(updOpen[h.id] ? "Hide" : "Details", function () {
          updOpen[h.id] = !updOpen[h.id];
          btn.textContent = updOpen[h.id] ? "Hide" : "Details";
          var d = row.querySelector(".studio-log-detail"); if (d) d.remove();
          if (updOpen[h.id]) row.appendChild(el("div", { class: "studio-log-detail" }, [detailsBox(h.id, status)]));
        });
        row = logRow({ when: fmtWhen(h.started), title: h.title, chips: [stateChip(h.state)], sub: (h.note || "") + (h.error ? (h.note ? " · " : "") + h.error : ""), actions: [btn] });
        row.setAttribute("data-row-key", "hist-" + h.id);
        if (updOpen[h.id]) row.appendChild(el("div", { class: "studio-log-detail" }, [detailsBox(h.id, status)]));
        hist.appendChild(row);
      });
      if (!(S.history || []).length) hist.appendChild(el("div", { class: "studio-log-empty", text: "Nothing yet." }));
      diffRows(hist, prev);
      content.appendChild(hist);
    }
    fill();
    var w = smallWindow(which === "saved" ? "Saved versions" : which === "lock" ? "Tested versions" : "Update history",
      which === "history" ? "The last 40 updates, with their logs." : null, content, null, function () { updWin = null; });
    updWin = { box: w.box, fill: fill };
  }

  // ---- Restore points (Backup tab, kit 2.18): previous versions of UmbrelOS and the kit, saved by Updates
  function renderRestorePoints(body, status, prevRows) {
    var offR = offlineNoteEl(); if (offR) body.appendChild(offR);
    if (!updState || (studioOnline && Date.now() - updAt > 15000)) {
      if (studioOnline || !updState) loadUpdates();
      if (!updState) { body.appendChild(el("div", { class: "studio-sub", text: "Loading restore points..." })); return; }
    }
    if (updState.error) { body.appendChild(el("div", { class: "studio-note", text: updState.error })); return; }
    var S = updState, dis = S.job ? "disabled" : null;
    if (S.job && (S.job.action === "restore" || S.job.action === "snapshot")) body.appendChild(jobBox(S.job, status));
    // restore points: copies of UmbrelOS and the installed kit, saved before each update
    body.appendChild(el("div", { class: "studio-section-head" }, [el("div", {}, [el("div", { class: "studio-h", text: "Restore points" }),
      el("div", { class: "studio-sub", text: "Previous versions of UmbrelOS and the installed kit (Umbrel Studio, app router and installers), saved automatically before each update or kit install. The last " + (S.keep_auto || 6) + " are kept, plus any marked Keep." })])]));
    body.appendChild(el("div", { class: "studio-note", text: "Restoring does not undo Ubuntu or app updates, and does not change app data. For a complete undo, take a Contabo snapshot (VPS > Snapshots) before updating." }));
    var list = logList("Saved versions");
    (S.snapshots || []).forEach(function (s) {
      var sRow = logRow({ when: fmtWhen(s.made), title: s.label, chips: [s.keep ? logChip("kept", "done") : null],
        sub: "UmbrelOS " + (s.umbrel_version || "?") + " \u00b7 " + verText(s.studio, s.kit) + " \u00b7 " + fmtSize(s.bytes || 0),
        actions: [
          logBtn("Restore", function () {
            startJob("restore", s.id, status, "Restore the version saved " + fmtWhen(s.made) + "?\n\nUmbrelOS " + (s.umbrel_version || "?") + ", " + verText(s.studio, s.kit) +
              ". The current version is saved first. App data and Ubuntu packages are not changed.");
          }, { disabled: dis }),
          logBtn(s.keep ? "Don't keep" : "Keep", function () {
            updApi("POST", "/keep", { id: s.id, on: !s.keep }).then(loadUpdates).catch(function (err) { say(status, err.message, true); });
          }),
          logBtn("Delete", function () {
            ask("Delete the restore point from " + fmtWhen(s.made) + "? This cannot be undone.").then(function (ok) { if (!ok) return;
            updApi("POST", "/delete", { id: s.id }).then(loadUpdates).catch(function (err) { say(status, err.message, true); });
    });
  }, { bad: true })] });
      sRow.setAttribute("data-row-key", "snap-" + s.id);
      list.appendChild(sRow);
    });
    if (!(S.snapshots || []).length) list.appendChild(el("div", { class: "studio-log-empty", text: "None yet." }));
    if (prevRows) diffRows(list, prevRows);
    body.appendChild(list);
    body.appendChild(el("div", { class: "studio-actions" }, [el("button", { type: "button", class: "studio-btn", text: "Create restore point", disabled: dis, onclick: function () {
      askText("Name (optional):", "Manual restore point").then(function (label) {
        if (label === null) return;
        startJob("snapshot", label, status);
      });
    } })]));

  }

  // Help: what each file is, what it is for, and where in Umbrel to get it again
  var HELP_ITEMS = [
    { name: "Studio backup", file: "umbrel-studio-backup-<date>.json",
      what: "The dashboard's look: wallpapers, icons, themes, layout and settings.",
      get: "Backup > Download backup. The server keeps the last 10.", use: "Backup > Restore, or Restore from a backup file.", tab: "backup" },
    { name: "Off-site backup", file: "Your Hetzner Storage Box or bucket",
      what: "The whole server's data, encrypted with your backup password, every night: files, photos, apps and databases, settings, keys and secrets.",
      get: "Harrbor backups > Off-site (connect once).", use: "Pick a version and Restore: copies into Files > Restored from backup.", tab: "backup" },
    { name: "Android signing key", file: "harrbor-android-signing-key.zip",
      what: "The key Harrbor for Android is signed with. Android only installs updates signed with the same key.",
      get: "Apps > Android signing key > Download (needs your PIN).", use: "Keep it private. On a new server: copy both files to /root/.server-kit/harrbor/.", tab: "apps" },
    { name: "Harrbor apps", file: "Harrbor-Setup-<build>.exe, Harrbor-<build>.apk",
      what: "The dashboard as a Windows and Android app. Installed apps are notified of updates.",
      get: "Apps > Download.", use: "Run the .exe on Windows; open the .apk on Android.", tab: "apps" },
    { name: "Harrbor Setup for Windows", file: "Harrbor-Setup-<version>.exe",
      what: "One file for your PC that installs the Server Kit and opens the Setup wizard in your browser. Contains no passwords.",
      get: "Harrbor backups > Harrbor Setup for Windows.",
      use: "Double-click it on Windows, type the new server's IP and root password, and follow the Setup wizard.", tab: "backup" },
    { name: "Kit update", file: "server-kit-<version>.zip",
      what: "A newer version of Umbrel Studio, the app router and the installers. Not a backup.",
      get: "Upload a release package.", use: "Updates > Install kit file. A restore point is saved first.", tab: "updates" },
    { name: "Restore points", file: "Stored on the server",
      what: "Previous versions of UmbrelOS and the installed kit, saved before each update. Does not include app data.",
      get: "Created before each update, or with Backup > Create restore point.", use: "Backup > Restore points > Restore.", tab: "restore" },
    { name: "Update report", file: "Copied text",
      what: "What an update changed, with its log. Contains no secrets.",
      get: "Updates > Update history > Details > Copy report.", use: "Export a diagnostic report for troubleshooting.", tab: "updates" },
    { name: "Contabo snapshot", file: "Stored by Contabo",
      what: "A copy of the whole server disk, including app data and Ubuntu. The only way to undo app and Ubuntu updates.",
      get: "Contabo panel > VPS > Snapshots.", use: "Contabo panel > VPS > Snapshots > Restore." }
  ];
  function renderHelp(body) {
    body.appendChild(el("div", { class: "studio-section-head" }, [
      el("div", {}, [el("div", { class: "studio-h", text: "Your files: what is what" }),
        el("div", { class: "studio-sub", text: "Keep a copy off the server, such as on a USB drive or in cloud storage." })])
    ]));
    HELP_ITEMS.forEach(function (h) {
      body.appendChild(el("div", { class: "studio-help-item" }, [
        el("div", { class: "studio-help-top" }, [
          el("div", { class: "studio-label", text: h.name }),
          h.tab ? el("button", { type: "button", class: "studio-link", text: "Open " + (TAB_NAME[tabOf(h.tab)] || "Updates"),
            onclick: function () { openStudio(h.tab); } }) : null
        ]),
        el("div", { class: "studio-help-file", text: h.file }),
        el("div", { class: "studio-sub", text: h.what }),
        el("div", { class: "studio-sub" }, [el("b", { text: "Get it: " }), h.get]),
        el("div", { class: "studio-sub" }, [el("b", { text: "Use it: " }), h.use])
      ]));
    });
  }

  // ---- AI Access tab: the AI Access Console lets an AI (Claude or any other) work on this server while you allow it.
  // Switching it on needs your 8-digit PIN; it switches itself off after the time you pick; off never needs the PIN.
  var aiState = menuCacheGet("ai-status", null), aiLog = menuCacheGet("ai-log", []), aiAt = 0, aiTimer = null, aiPinForm = false, aiCmds = false, aiOnForm = false;
  // the console's own command on the server: works with the server's root login, so it is the way back in
  // when the PIN is forgotten (shown in the tab under "Server commands")
  var AI_CMDS = [
    ["ai-console", "Is it on, until when, is a PIN set?"],
    ["ai-console set-pin", "New PIN without the old one (forgot it)."],
    ["ai-console off", "Switch off now (stops anything running)."],
    ["ai-console unlock", "Clear the lock after too many wrong PINs."],
    ["ai-console reset", "Remove the PIN and switch off."],
    ["ai-console on 60", "Switch on for 60 minutes."],
    ["ai-console log 30", "The last 30 things done through it."]
  ];
  function aiCmdBox(ip, status) {
    var row = function (cmd, what) {
      return el("div", { class: "studio-ai-cmd" }, [
        el("code", { text: cmd }), el("span", { class: "studio-sub", text: what }),
        el("button", { type: "button", class: "studio-btn studio-btn-xs", text: "Copy", onclick: function () { copyPlain(cmd, status, "Copied: " + cmd); } })]);
    };
    return el("div", { class: "studio-ai-cmds" }, [
      el("div", { class: "studio-label", text: "Commands for the server" }),
      el("div", { class: "studio-sub", text: "Run on the server with its root login (not the PIN): connect from Windows PowerShell with the first command, enter the root password, then type a command." })
    ].concat([el("div", { class: "studio-log studio-log-short studio-ai-cmdlist" }, [row("ssh root@" + ip, "Connect from Windows PowerShell (type yes the first time).")]
       .concat(AI_CMDS.map(function (c) { return row(c[0], c[1]); })))])
     .concat([el("div", { class: "studio-sub", text: "Type exit to leave the server." })]));
  }
  function aiApi(method, path, body) { return api(method, "/ai" + path, body ? JSON.stringify(body) : undefined, body ? "application/json" : undefined); }
  function aiLoad(rerender) {
    aiAt = Date.now();
    var had = aiState && !aiState.error ? JSON.stringify([aiState, aiLog]) : "";
    return Promise.all([aiApi("GET", "/status"), aiApi("GET", "/log?n=25").catch(function () { return { log: aiLog || [] }; })]).then(function (r) {
      aiState = r[0]; aiLog = r[1].log || []; aiAt = Date.now();
      menuCacheSet("ai-status", aiState); menuCacheSet("ai-log", aiLog);
      if (rerender !== false && JSON.stringify([aiState, aiLog]) !== had && ((panel && activeTab === "ai") || (aiEmbed && aiEmbed.body.isConnected))) openStudio();
    }).catch(function (err) {
      if (!had || studioOnline) {
        aiState = { error: err.message };
        if ((panel && activeTab === "ai") || (aiEmbed && aiEmbed.body.isConnected)) openStudio();
      }
    });
  }
  function aiLeft(sec) {
    var m = Math.max(1, Math.round(sec / 60)), h = Math.floor(m / 60);
    return h ? h + " h " + (m % 60) + " min" : m + " min";
  }
  function aiClock(t) { var d = new Date(t * 1000), p2 = function (n) { return (n < 10 ? "0" : "") + n; }; return p2(d.getHours()) + ":" + p2(d.getMinutes()); }
  // kit 2.30: the Android signing key as a zip (key store, password, README); the owner's PIN is asked every time
  function keyWin(status) {
    var pin = pinInput("PIN", "current-password"), msg = el("div", { class: "studio-status" });
    var go = el("button", { type: "button", class: "studio-btn studio-key-go", text: "Download key", onclick: function () {
      if (pin.value.length !== 8) return say(msg, "Enter your 8-digit PIN.", true);
      go.disabled = true; say(msg, "Checking...");
      var tok = ""; try { tok = localStorage.getItem("umbrel-auth-token") || ""; } catch (e) {}
      fetch("/studio/api/ai/android-key", { method: "POST", headers: { "Content-Type": "application/json", Authorization: "Bearer " + tok }, body: JSON.stringify({ pin: pin.value }) })
        .then(function (r) {
          pin.value = "";
          if (!r.ok) return r.json().catch(function () { return {}; }).then(function (j) { throw new Error(j.error || "could not download (" + r.status + ")"); });
          return r.blob().then(function (b) {
            var a = el("a", { href: URL.createObjectURL(b), download: "harrbor-android-signing-key.zip" });
            document.body.appendChild(a); a.click(); a.remove();
            setTimeout(function () { URL.revokeObjectURL(a.href); }, 60000);
            go.disabled = false; say(msg, "Downloaded harrbor-android-signing-key.zip. Keep it private: anyone with it can sign apps as Harrbor.");
          });
        }).catch(function (e) { go.disabled = false; say(msg, e.message, true); });
    } });
    pin.addEventListener("keydown", function (e) { if (e.key === "Enter") go.click(); });
    smallWindow("Android signing key", "The key store, its password and a README, in one zip. Your PIN (the one for Supercharge) is needed. The off-site backup also keeps a copy.",
      el("div", { class: "studio-keywin" }, [el("div", { class: "studio-actions" }, [pin, go]), msg]));
    setTimeout(function () { if (pin.isConnected) pin.focus(); }, 30);
  }
  function pinInput(label, auto) {
    var i = el("input", { type: "password", inputmode: "numeric", pattern: "[0-9]*", maxlength: "8", autocomplete: auto || "off",
      class: "studio-text studio-pin", placeholder: "8 digits", "aria-label": label });
    i.addEventListener("input", function () { var v = i.value.replace(/\D/g, "").slice(0, 8); if (v !== i.value) i.value = v; });
    return i;
  }
  function copyPlain(text, status, done) {
    function fallback() {
      var ta = el("textarea", { class: "studio-upd-copy", readonly: "readonly" }); ta.value = text;
      document.body.appendChild(ta); ta.select();
      var ok = false; try { ok = document.execCommand("copy"); } catch (e) {}
      ta.remove();
      say(status, ok ? done : "Could not copy by itself: select the text and copy it.", !ok);
    }
    if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(text).then(function () { say(status, done); }, fallback);
    else fallback();
  }
  function aiTick() {
    clearTimeout(aiTimer);
    aiTimer = setTimeout(function () {
      var host = panel && activeTab === "ai" ? panel : (aiEmbed && aiEmbed.body.isConnected ? aiEmbed.body : null);
      if (!host) return;
      var typing = document.activeElement && /INPUT|SELECT|TEXTAREA/.test(document.activeElement.tagName) && host.contains(document.activeElement);
      if (aiState && aiState.on && !aiPinForm && !typing) aiLoad(); else aiTick();
    }, 5000);
  }
  // kit 2.26: Supercharge lives only in Umbrel's AI agents window (openStudio("ai") goes there)
  function renderAI(body, status) { return renderAIEmbed(body, status); }

  // kit 2.23: Full server access inside Umbrel's AI agents (MCP) window, drawn exactly like Umbrel's Permissions card:
  // one grouped card with divided rows, Umbrel's own classes, short one-line descriptions. Forms (turning on, PIN)
  // open inside the card under their row; the activity opens in its own window, like Manage tokens.
  var CHEVRON = '<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m9 18 6-6-6-6"/></svg>';
  function umRow(title, desc, right, onclick) {
    var text = el("span", { class: "min-w-0 flex-1" }, [el("span", { class: "block truncate text-13 font-medium -tracking-2 text-white/90", text: title }),
      desc ? el("span", { class: "block text-12 leading-tight text-white/50", text: desc }) : null]);
    var kids = [text, right ? el("span", { class: "studio-umright flex shrink-0 items-center gap-1.5 text-12 text-white/60" }, [].concat(right)) : null];
    if (onclick) {
      kids.push(el("span", { class: "shrink-0 text-white/40", html: CHEVRON }));
      return el("button", { type: "button", class: "group flex w-full items-center gap-3 p-3 text-left transition-colors hover:bg-white/4", onclick: onclick }, kids);
    }
    return el("div", { class: "flex w-full items-center gap-3 p-3" }, kids);
  }
  function umSwitch(on, label, onchange) {
    var b = el("button", { type: "button", role: "switch", "aria-checked": on ? "true" : "false", "aria-label": label, "data-state": on ? "checked" : "unchecked",
      class: "studio-umswitch peer inline-flex h-[20px] w-[36px] shrink-0 items-center rounded-full border-2 border-transparent transition-[background,color,box-shadow] data-[state=checked]:bg-brand data-[state=unchecked]:bg-white/10",
      onclick: function (e) { e.stopPropagation(); onchange(!on); } },
      [el("span", { "data-state": on ? "checked" : "unchecked", class: "pointer-events-none block h-4 w-4 rounded-full bg-white shadow-lg ring-0 transition-transform data-[state=checked]:translate-x-4 data-[state=unchecked]:translate-x-0" })]);
    return b;
  }
  function umPill(text, onclick, extra) { return el("button", { type: "button", class: "studio-btn studio-btn-sm" + (extra ? " " + extra : ""), text: text, onclick: function (e) { e.stopPropagation(); onclick(e); } }); }
  function aiGuideDownload(status) {
    say(status, "Making the guide (up to half a minute the first time: it checks every module)...");
    var tok = ""; try { tok = localStorage.getItem("umbrel-auth-token") || ""; } catch (e) {}
    fetch("/studio/api/ai/guide-doc", { headers: { Authorization: "Bearer " + tok } }).then(function (r) {
      if (!r.ok) return r.json().catch(function () { return {}; }).then(function (j) { throw new Error(j.error || "could not make the guide (" + r.status + ")"); });
      return r.blob().then(function (b) {
        var a = el("a", { href: URL.createObjectURL(b), download: "harrbor-server-guide-for-ai.md" });
        document.body.appendChild(a); a.click(); a.remove();
        setTimeout(function () { URL.revokeObjectURL(a.href); }, 60000);
        say(status, "Downloaded harrbor-server-guide-for-ai.md (" + Math.round(b.size / 1024) + " KB). Give it to the AI at the start of a chat.");
      });
    }).catch(function (e) { say(status, e.message, true); });
  }
  function renderAIEmbed(body, status) {
    body.appendChild(el("p", { class: "-mt-1 text-12 leading-tight text-white/50", text: "Gives the agents above root access to the whole server, and Umbrel's Terminal a root shell if you choose. Needs your PIN, and turns itself off after the time you pick." }));
    var offAI = offlineNoteEl(); if (offAI) body.appendChild(offAI);
    var card = el("div", { class: "studio-umcard divide-y divide-white/6 overflow-hidden rounded-12 bg-white/6" });
    body.appendChild(card);
    if (!aiState || (studioOnline && Date.now() - aiAt > 10000)) {
      if (studioOnline || !aiState) aiLoad();
      if (!aiState) { card.appendChild(umRow("Loading...", null)); return; }
    }
    if (aiState.error) {
      card.appendChild(umRow("Not available", /not installed|HTTP 404/.test(aiState.error) ? "Needs Server Kit 2.5 or newer on the server." : aiState.error,
        umPill("Try again", function () { aiState = null; openStudio(); })));
      return;
    }
    var S = aiState, ip = S.server_ip || "<your server's IP>";
    var forms = function (kids) { return el("div", { class: "studio-umform flex flex-wrap items-end gap-2 p-3" }, kids); };
    if (!S.pin_set) {   // first time: make a PIN
      var n1 = pinInput("New PIN", "new-password"), n2 = pinInput("New PIN again", "new-password");
      var create = function () {
        if (n1.value.length !== 8) return say(status, "The PIN must be exactly 8 digits.", true);
        if (n1.value !== n2.value) return say(status, "The two PINs are not the same.", true);
        say(status, "Saving...");
        aiApi("POST", "/pin", { "new": n1.value }).then(function (j) { aiState = j; say(status, "PIN saved. You can switch it on now."); openStudio(); })
          .catch(function (err) { say(status, err.message, true); });
      };
      n2.addEventListener("keydown", function (e) { if (e.key === "Enter") create(); });
      card.appendChild(umRow("Create a PIN", "8 digits that switch Supercharge on. Avoid birthdays and simple patterns."));
      card.appendChild(forms([n1, n2, umPill("Save PIN", create, "studio-btn-gold")]));
      return;
    }
    if (S.locked) card.appendChild(umRow("Locked for " + aiLeft(S.locked), "Too many wrong PINs. On the server, ai-console unlock clears it."));
    // 1. the switch
    var O = S.opts || { mcp: true, terminal: false };
    var desc = S.on ? "On until " + aiClock(S.until) + " · " + aiLeft(S.left) + " left" + (S.running ? " · " + S.running + " job(s) running" : "") : "Off. Agents and Terminal have Umbrel's normal access.";
    var sw = umSwitch(!!S.on, "Supercharge", function (want) {
      if (!want) {
        say(status, "Switching off...");
        aiApi("POST", "/off").then(function (j) { say(status, "Switched off." + (j.stopped ? " Stopped " + j.stopped + " running job(s)." : "")); aiOnForm = false; aiLoad(); })
          .catch(function (err) { say(status, err.message, true); });
      } else if (!S.locked) { aiOnForm = !aiOnForm; openStudio(); }
    });
    card.appendChild(el("label", { class: "flex items-center justify-between gap-4 p-3" }, [
      el("div", { class: "min-w-0 flex-1" }, [el("div", { class: "text-13 font-medium -tracking-2 text-white/90", text: "Supercharge" }),
        el("div", { class: "text-12 leading-tight text-white/45", text: desc })]), sw]));
    if (!S.on && aiOnForm) {
      var mins = el("select", { class: "studio-select", "aria-label": "How long" }, [[30, "30 minutes"], [60, "1 hour"], [120, "2 hours"], [240, "4 hours"], [480, "8 hours"], [720, "12 hours"]].map(function (o) {
        return el("option", { value: String(o[0]), text: o[1] }); }));
      mins.value = "60";
      var pin = pinInput("PIN", "current-password");
      var on = function () {
        if (pin.value.length !== 8) return say(status, "Enter your 8-digit PIN.", true);
        say(status, "Switching on...");
        aiApi("POST", "/on", { pin: pin.value, minutes: +mins.value }).then(function (j) { aiState = j; aiOnForm = false; say(status, "On until " + aiClock(j.until) + "."); aiLoad(); })
          .catch(function (err) { pin.value = ""; say(status, err.message, true); aiLoad(false); });
      };
      pin.addEventListener("keydown", function (e) { if (e.key === "Enter") on(); });
      card.appendChild(forms([mins, pin, umPill("Turn on", on, "studio-btn-gold"), umPill("Cancel", function () { aiOnForm = false; say(status, ""); openStudio(); })]));
      setTimeout(function () { if (pin.isConnected) pin.focus(); }, 30);
    }
    // 2. what it opens up (kit 2.26: one way in for agents, Umbrel's own MCP; no separate key)
    var opt = function (k, title, sub) {
      return umRow(title, sub, umSwitch(!!O[k], title, function (want) {
        var b = {}; b[k] = want;
        aiApi("POST", "/options", b).then(function (j) { aiState = j; say(status, title + (want ? ": on." : ": off.")); openStudio(); })
          .catch(function (err) { say(status, err.message, true); });
      }));
    };
    card.appendChild(opt("mcp", "AI agents get root tools", "Run commands and edit any file on the server through this connection"));
    // kit 2.33: one document that explains the whole setup to any AI (made fresh, no passwords or keys)
    card.appendChild(umRow("Guide for any AI", "Export a sanitized architecture and system overview for AI assistants (excludes secrets)",
      umPill("Download", function () { aiGuideDownload(status); }, "studio-ai-guide")));
    card.appendChild(opt("terminal", "Terminal opens the server's shell", "Umbrel's Terminal becomes a root shell on the server itself"));
    // 3. PIN, commands, activity
    card.appendChild(umRow("PIN", "Change the 8 digits. Forgot it? ai-console set-pin on the server", null, function () { aiPinForm = !aiPinForm; openStudio(); }));
    if (aiPinForm) {
      var o = pinInput("Current PIN", "current-password"), p1 = pinInput("New PIN", "new-password"), p2 = pinInput("New PIN again", "new-password");
      var change = function () {
        if (o.value.length !== 8) return say(status, "Enter your current 8-digit PIN.", true);
        if (p1.value.length !== 8) return say(status, "The new PIN must be exactly 8 digits.", true);
        if (p1.value !== p2.value) return say(status, "The two new PINs are not the same.", true);
        say(status, "Saving...");
        aiApi("POST", "/pin", { old: o.value, "new": p1.value }).then(function () { aiPinForm = false; say(status, "New PIN saved."); aiLoad(); })
          .catch(function (err) { o.value = ""; say(status, err.message, true); });
      };
      p2.addEventListener("keydown", function (e) { if (e.key === "Enter") change(); });
      card.appendChild(forms([o, p1, p2, umPill("Save", change, "studio-btn-gold"), umPill("Cancel", function () { aiPinForm = false; say(status, ""); openStudio(); })]));
    }
    card.appendChild(umRow("Server commands", "Switch it on or off from the server itself", null, function () { aiCmds = !aiCmds; openStudio(); }));
    if (aiCmds) card.appendChild(el("div", { class: "p-3" }, [aiCmdBox(ip, status)]));
    card.appendChild(umRow("Activity", "What agents and the Terminal ran and changed", el("span", { text: aiLog.length ? aiLog.length + (aiLog.length >= 25 ? "+" : "") + " entries" : "None yet" }),
      function () { openAIActivity(); }));
    aiTick();
  }
  // kit 2.23: a small window on top of everything (Activity, Last build...), like Umbrel's Manage tokens or
  // Troubleshoot's log. It may open on top of Umbrel's own modal windows, which treat any click, focus or scroll
  // outside themselves as "close me" and switch off pointer events around them, so it keeps those events to itself.
  function smallWindow(title, sub, content, headExtra, onClose) {
    var old = document.querySelector(".studio-actwin"); if (old && old._close) old._close();
    var close = function () { ov.remove(); backDrop("actwin"); window.removeEventListener("keydown", esc, true); if (onClose) onClose(); };
    var esc = function (e) { if (e.key === "Escape") { e.stopPropagation(); close(); } };
    var box = el("div", { class: "studio-panel is-native is-dialog studio-actpanel", role: "dialog", "aria-label": title }, [
      el("div", { class: "studio-head studio-acthead" }, [el("div", { class: "studio-title", text: title }), headExtra || null,
        el("button", { type: "button", class: "studio-nx", "aria-label": "Close", html: "&times;", onclick: close })]),
      el("div", { class: "studio-body" }, [sub ? el("div", { class: "studio-sub studio-actsub", text: sub }) : null, content])]);
    var ov = el("div", { class: "studio-overlay is-native is-dialog studio-actwin", onclick: function (e) { if (e.target === ov) close(); } }, [box]);
    ov._close = close;
    ov.style.pointerEvents = "auto";
    ["pointerdown", "mousedown", "touchstart", "focusin", "focusout", "wheel", "touchmove"].forEach(function (t) { ov.addEventListener(t, function (e) { e.stopPropagation(); }); });
    document.body.appendChild(ov);
    backPush("actwin", close);
    window.addEventListener("keydown", esc, true);   // on window: before Umbrel's own Esc handler, which would close its window too
    return { close: close, box: box };
  }
  // the activity in its own window, like Umbrel's Manage tokens
  function openAIActivity() {
    var list = el("div", { class: "studio-ai-log studio-actlog" });
    function fill() {
      var prev = snapshotRows(list);
      list.innerHTML = "";
      if (!aiLog.length) { list.appendChild(el("div", { class: "studio-sub", text: "Nothing yet." })); diffRows(list, prev); return; }
      aiLog.forEach(function (e) {
        var d = new Date(e.t * 1000);
        var entry = el("div", { class: "studio-ai-entry", "data-row-key": "ai-" + e.t + "-" + (e.what || "") }, [
          el("span", { class: "studio-ai-when", text: d.getDate() + " " + MONTHS[d.getMonth()] + " " + aiClock(e.t) }),
          el("span", { class: "studio-ai-who", text: e.who || "" }),
          el("span", { class: "studio-ai-what" + (e.code ? " is-bad" : ""), text: e.what + (e.code !== undefined && e.code !== 0 ? " (exit " + e.code + ")" : "") }),
          e.detail ? el("code", { class: "studio-ai-detail", text: e.detail.length > 300 ? e.detail.slice(0, 300) + "…" : e.detail }) : null]);
        list.appendChild(entry);
      });
      diffRows(list, prev);
    }
    fill();
    smallWindow("Activity", "The last 25 things an AI ran or changed through full server access.", list, umPill("Refresh", function () { aiLoad(false).then(fill); }));
  }

  // kit 2.18.9: the opening animation lives in Visuals (on/off per device; the animation for every device)
  function renderOpening(body, status) {
    body.appendChild(el("div", { class: "studio-section-head" }, [el("div", {}, [el("div", { class: "studio-h", text: "Opening animation" }),
      el("div", { class: "studio-sub", text: "Plays for 3 seconds when the dashboard opens." })])]));
    var introOn = true; try { introOn = localStorage.getItem("umbrel-studio-intro") !== "off"; } catch (e) {}
    body.appendChild(optRow("On this device", "Turn the opening animation on or off for this device only.",
      toggle(introOn, "Opening animation", function (on) {
        try { localStorage.setItem("umbrel-studio-intro", on ? "on" : "off"); } catch (e) {}
        say(status, on ? "Opening animation on for this device." : "Opening animation off for this device.");
      })));
    // kit 2.18.8: which animation (for every device); Automatic follows the app icon chosen in Apps
    var IT = config.intro || {}, logoNow = introLogo(config);
    var autoName = (function () { var st = introStyle({ intro: { style: "auto", icon: IT.icon }, layout: config.layout }); return INTRO_ART[st].name; })();
    var aSel = el("select", { class: "studio-select", "aria-label": "Opening animation style" });
    aSel.appendChild(el("option", { value: "auto", text: "Automatic (" + autoName + ")" }));
    Object.keys(INTRO_ART).forEach(function (k) { if (k !== "logo" || logoNow) aSel.appendChild(el("option", { value: k, text: INTRO_ART[k].name })); });
    aSel.value = INTRO_ART[IT.style] ? IT.style : "auto";
    aSel.addEventListener("change", function () {
      config.intro = Object.assign({}, config.intro || {}, { style: aSel.value });
      save().then(function () { say(status, aSel.value === "auto" ? "The opening follows the app icon." : "Opening animation: " + INTRO_ART[aSel.value].name + "."); })
        .catch(function (err) { say(status, "Could not save: " + err.message, true); });
    });
    var aPlay = el("button", { type: "button", class: "studio-btn studio-btn-sm", text: "Play", onclick: function () {
      if (document.getElementById("studio-intro")) return;
      introShow(introStyle({ intro: Object.assign({}, config.intro || {}, { style: aSel.value }), layout: config.layout }), introLogo(config));
    } });
    body.appendChild(optRow("Animation", "Automatic plays the animation made for the app icon chosen in Apps. Choosing an icon there sets this back to Automatic.",
      el("div", { class: "studio-logo-row studio-anim-row" }, [aSel, aPlay])));
  }
  function renderVisuals(body, status) {
    if (adjustName) return renderWallpapers(body, status);   // framing a wallpaper takes the whole tab
    stack(body, status, [["wallpapers", renderWallpapers], ["winbg", renderWinBg], ["appearance", renderAppearance], ["themes", renderThemes], ["look", renderLookFile]]);
  }
  // ---- Network diagnostics (Optimizations): tests every hop between this device and the server, once or on repeat,
  // and keeps a log (in this browser, survives a reload) that downloads as a text file to send to Claude.
  var ND_KEY = "umbrel-studio-netdiag", ND_MAX = 400;
  var ND = { rounds: [], running: false, busy: false, loop: null, tick: null, started: 0, until: 0, every: 30, stopAfter: 1800,
             apps: null, appsAt: 0, box: null, status: null };
  try { var ndSaved = JSON.parse(localStorage.getItem(ND_KEY) || "null"); if (ndSaved && ndSaved.rounds) ND.rounds = ndSaved.rounds; } catch (e) {}
  function ndSave() { try { localStorage.setItem(ND_KEY, JSON.stringify({ rounds: ND.rounds.slice(-ND_MAX) })); } catch (e) {
    ND.rounds = ND.rounds.slice(-Math.floor(ND_MAX / 2)); try { localStorage.setItem(ND_KEY, JSON.stringify({ rounds: ND.rounds })); } catch (e2) {} } }
  var ND_CHECKS = [   // [key, label, good-ms, ok-ms]
    ["cf", "Cloudflare (nearest location, nothing behind it)", 150, 400],
    ["edge", "Cloudflare edge Worker", 150, 400],
    ["page_edge", "Dashboard page, Cloudflare's copy", 200, 500],
    ["page_server", "Dashboard page from the server", 400, 900],
    ["router", "App router on the server", 400, 900],
    ["studio", "Studio service on the server", 400, 900],
    ["login", "Umbrel: login check", 400, 900],
    ["status", "Umbrel: status (a live request)", 400, 900],
    ["apps_list", "Umbrel: list of apps", 500, 1200],
    ["asset", "Umbrel code file (cached at Cloudflare)", 250, 600],
    ["download", "Download 512 KB from the server", 1500, 4000],
    ["upload", "Upload 256 KB to the server", 1500, 4000],
    ["live_open", "Live connection: opening it", 900, 2500],
    ["live_reply", "Live connection: one request over it", 400, 900],
    ["server", "Server's own report", 600, 1500]
  ];
  function ndTimed(url, opts, limitMs) {
    var ctl = window.AbortController ? new AbortController() : null, t = performance.now();
    var timer = setTimeout(function () { if (ctl) ctl.abort(); }, limitMs || 20000);
    var o = Object.assign({ cache: "no-store" }, opts || {}); if (ctl) o.signal = ctl.signal;
    return fetch(url, o).then(function (r) {
      return (o.mode === "no-cors" ? Promise.resolve(new ArrayBuffer(0)) : r.arrayBuffer()).then(function (b) {
        clearTimeout(timer);
        var res = { ms: Math.round(performance.now() - t), status: r.status || (o.mode === "no-cors" ? "opaque" : 0), bytes: b.byteLength, ok: o.mode === "no-cors" || r.ok };
        res.body = b; res.headers = r.headers;
        var e = performance.getEntriesByName(new URL(url, location.href).href).pop();
        if (e && e.responseStart) {   // where the time went (same-address requests only)
          res.dns = Math.round(e.domainLookupEnd - e.domainLookupStart); res.connect = Math.round(e.connectEnd - e.connectStart);
          res.wait = Math.round(e.responseStart - e.requestStart); res.transfer = Math.round(e.responseEnd - e.responseStart);
          res.proto = e.nextHopProtocol || "";
        }
        return res;
      });
    }).catch(function (err) {
      clearTimeout(timer);
      return { ms: Math.round(performance.now() - t), ok: false, error: err && err.name === "AbortError" ? "no answer in " + Math.round((limitMs || 20000) / 1000) + " s" : String(err && err.message || err) };
    });
  }
  function ndU(path) { return path + (path.indexOf("?") < 0 ? "?" : "&") + "nd=" + Date.now().toString(36) + Math.random().toString(36).slice(2, 6); }
  function ndAuth(extra) { return Object.assign({ Authorization: "Bearer " + token() }, extra || {}); }
  function ndLive() {
    var t = performance.now(), out = {};
    return fetch(ndU("/trpc/user.createWebSocketTicket"), { method: "POST", cache: "no-store", headers: ndAuth({ "Content-Type": "application/json" }), body: JSON.stringify({ target: "trpc" }) })
      .then(function (r) { return r.json(); }).then(function (j) {
        out.ticket_ms = Math.round(performance.now() - t);
        var ticket = j && j.result && j.result.data;
        if (!ticket) throw new Error("no ticket (" + JSON.stringify(j).slice(0, 80) + ")");
        return new Promise(function (res) {
          var ws, done = false, t1 = performance.now();
          var finish = function (note) { if (done) return; done = true; clearTimeout(cap); if (note) out.note = note; try { ws.close(); } catch (e) {} res(out); };
          var cap = setTimeout(function () { finish(out.open_ms ? "no reply in 8 s" : "did not open in 20 s"); }, 20000);
          try { ws = new WebSocket((location.protocol === "https:" ? "wss://" : "ws://") + location.host + "/trpc?ticket=" + encodeURIComponent(ticket)); }
          catch (e) { return finish("could not start: " + e.message); }
          ws.onopen = function () {
            out.open_ms = Math.round(performance.now() - t); var t2 = performance.now();
            clearTimeout(cap); cap = setTimeout(function () { finish("no reply in 8 s"); }, 8000);
            ws.onmessage = function (m) { if (/"id":\s*7/.test(String(m.data))) { out.reply_ms = Math.round(performance.now() - t2); finish(); } };
            ws.send(JSON.stringify({ id: 7, method: "query", params: { path: "system.status" } }));
          };
          ws.onerror = function () { finish("refused (" + Math.round(performance.now() - t1) + " ms)"); };
          ws.onclose = function (c) { if (!done) finish("closed " + c.code + (c.reason ? " " + c.reason : "")); };
        });
      }).catch(function (e) { out.note = String(e.message || e); return out; });
  }
  function ndAppList() {   // every app address (refreshed every 10 minutes), plus the team Nextcloud
    if (ND.apps && Date.now() - ND.appsAt < 600000) return Promise.resolve(ND.apps);
    return api("GET", "/apps").then(function (j) {
      var urls = {}, ports = j.ports || {};
      Object.keys(ports).forEach(function (p) { var u = ports[p]; if (u) { try { urls[new URL(u).host] = u; } catch (e) {} } });
      ND.apps = Object.keys(urls).slice(0, 14).map(function (h) { return urls[h]; }); ND.appsAt = Date.now(); return ND.apps;
    }).catch(function () { return ND.apps || []; });
  }
  function ndRound() {
    if (ND.busy) return Promise.resolve();
    ND.busy = true; ndPaint();
    if (performance.getEntriesByType("resource").length > 700) performance.clearResourceTimings();
    try { performance.setResourceTimingBufferSize(1500); } catch (e) {}
    var c = navigator.connection || {};
    var R = { n: (ND.rounds.length ? ND.rounds[ND.rounds.length - 1].n : 0) + 1, at: new Date().toISOString(), visible: document.visibilityState,
              online: navigator.onLine, net: { type: c.effectiveType || c.type || "", rtt: c.rtt, downlink: c.downlink, saveData: !!c.saveData }, c: {}, apps: {} };
    var keep = function (key, r) { delete r.body; delete r.headers; R.c[key] = r; };
    var asset = (document.querySelector('script[src*="/assets/"]') || {}).src || "/locales/en.json";
    var steps = [
      function () { return ndTimed(ndU("/cdn-cgi/trace")).then(function (r) {
        var t = r.body ? new TextDecoder().decode(r.body) : "";
        var g = function (k) { var m = new RegExp("^" + k + "=(.*)$", "m").exec(t); return m ? m[1] : ""; };
        R.cf = { colo: g("colo"), ipv6: g("ip").indexOf(":") >= 0, http: g("http"), tls: g("tls"), loc: g("loc"), warp: g("warp") };
        keep("cf", r); }); },
      function () { return ndTimed(ndU("/__edge/version")).then(function (r) { keep("edge", r); }); },
      function () { return ndTimed("/", { headers: { Accept: "text/html" } }).then(function (r) { r.from = r.headers && r.headers.get("x-edge"); keep("page_edge", r); }); },
      function () { return ndTimed(ndU("/"), { headers: { Accept: "text/html" } }).then(function (r) { keep("page_server", r); }); },
      function () { return ndTimed(ndU("/__studio_router_health")).then(function (r) { keep("router", r); }); },
      function () { return ndTimed(ndU("/studio/api/health")).then(function (r) { keep("studio", r); }); },
      function () { return ndTimed(ndU("/trpc/user.isLoggedIn"), { headers: ndAuth() }).then(function (r) { keep("login", r); }); },
      function () { return ndTimed(ndU("/trpc/system.status"), { headers: ndAuth() }).then(function (r) { keep("status", r); }); },
      function () { return ndTimed(ndU("/trpc/apps.list"), { headers: ndAuth() }).then(function (r) { keep("apps_list", r); }); },
      function () { return ndTimed(ndU(asset)).then(function (r) { r.from = r.headers && r.headers.get("cf-cache-status"); keep("asset", r); }); },
      function () { return ndTimed(ndU("/studio/api/diag/blob?kb=512"), { headers: ndAuth() }, 60000).then(function (r) {
        if (r.ok && r.ms) r.mbit = Math.round(r.bytes * 8 / r.ms / 100) / 10; keep("download", r); }); },
      function () { var body = new Uint8Array(256 * 1024); for (var i = 0; i < body.length; i += 4096) body[i] = i & 255;
        return ndTimed(ndU("/studio/api/diag/echo"), { method: "POST", headers: ndAuth({ "Content-Type": "application/octet-stream" }), body: body }, 60000).then(function (r) {
          if (r.ok && r.ms) r.mbit = Math.round(body.length * 8 / r.ms / 100) / 10; keep("upload", r); }); },
      function () { return ndLive().then(function (l) {
        R.c.live_open = l.open_ms ? { ms: l.open_ms, ok: true, ticket_ms: l.ticket_ms } : { ok: false, error: l.note || "failed", ticket_ms: l.ticket_ms };
        R.c.live_reply = l.reply_ms ? { ms: l.reply_ms, ok: true } : { ok: false, error: l.open_ms ? (l.note || "no reply") : "not open" }; }); },
      function () { return ndTimed(ndU("/studio/api/diag/server"), { headers: ndAuth() }).then(function (r) {
        try { R.server = JSON.parse(new TextDecoder().decode(r.body)); } catch (e) {} keep("server", r); }); },
      function () { return ndAppList().then(function (list) {
        return list.reduce(function (p, u) { return p.then(function () {
          return ndTimed(u, { mode: "no-cors", credentials: "include" }, 15000).then(function (r) { R.apps[new URL(u).host] = r.ok ? { ms: r.ms } : { ms: r.ms, error: r.error }; });
        }); }, Promise.resolve()); }); }
    ];
    return steps.reduce(function (p, f) { return p.then(function () { return f().catch(function (e) { (R.errors = R.errors || []).push(String(e)); }); }); }, Promise.resolve())
      .then(function () {
        var W = window.__studioWsLog;   // the dashboard's own live connection, when recording is on
        if (W) R.umbrel_ws = { attempts: W.length, opened: W.filter(function (w) { return w.open !== undefined; }).length,
          failed: W.filter(function (w) { return w.error !== undefined && w.open === undefined; }).length,
          open_now: W.filter(function (w) { return w.open !== undefined && !w.close; }).length,
          last: W.length ? { open: W[W.length - 1].open, error: W[W.length - 1].error, close: W[W.length - 1].close } : null };
        ND.rounds.push(R); if (ND.rounds.length > ND_MAX) ND.rounds = ND.rounds.slice(-ND_MAX);
        ndSave(); ND.busy = false; ndPaint();
      });
  }
  function ndLoop() {
    clearTimeout(ND.loop);
    if (!ND.running) return;
    if (ND.until && Date.now() >= ND.until) { ndStop("Finished: the time you set is up."); return; }
    var t = Date.now();
    ndRound().then(function () {
      if (!ND.running) return;
      ND.loop = setTimeout(ndLoop, Math.max(1000, ND.every * 1000 - (Date.now() - t)));
    });
  }
  function ndStart() {
    ND.running = true; ND.started = Date.now(); ND.until = ND.stopAfter ? Date.now() + ND.stopAfter * 1000 : 0;
    clearInterval(ND.tick); ND.tick = setInterval(ndClock, 1000);
    ndLoop(); ndPaint();
  }
  function ndStop(msg) {
    ND.running = false; clearTimeout(ND.loop); clearInterval(ND.tick); ndPaint();
    if (msg && ND.status) say(ND.status, msg);
  }
  function ndClock() {
    var el2 = ND.box && ND.box.isConnected && ND.box.querySelector(".studio-nd-clock");
    if (el2) el2.textContent = ndClockText();
  }
  function ndFmt(sec) { sec = Math.max(0, Math.round(sec)); var h = Math.floor(sec / 3600), m = Math.floor(sec % 3600 / 60), s2 = sec % 60;
    return (h ? h + ":" + (m < 10 ? "0" : "") : "") + m + ":" + (s2 < 10 ? "0" : "") + s2; }
  function ndClockText() {
    if (!ND.running) return ND.busy ? "Testing..." : "Repeats the test on the timing below.";
    var t = "Running " + ndFmt((Date.now() - ND.started) / 1000) + " · round " + (ND.rounds.length ? ND.rounds[ND.rounds.length - 1].n : 0) + (ND.busy ? " (testing now)" : "");
    if (ND.until) t += " · stops in " + ndFmt((ND.until - Date.now()) / 1000);
    return t;
  }
  function ndVal(r, key) { return r && typeof r.ms === "number" && r.ok !== false ? r.ms : null; }
  function ndStats(key) {
    var v = [], fails = 0;
    ND.rounds.forEach(function (R) { var c = R.c[key]; if (!c) return; var x = ndVal(c); if (x === null) fails++; else v.push(key === "download" || key === "upload" ? (c.mbit || 0) : x); });
    v.sort(function (a, b) { return a - b; });
    var q = function (f) { return v.length ? v[Math.min(v.length - 1, Math.floor(f * v.length))] : null; };
    return { n: v.length + fails, fails: fails, min: v[0], med: q(0.5), p95: q(0.95), max: v[v.length - 1] };
  }
  function ndShow(key, c) {
    if (!c) return ["—", ""];
    if (c.ok === false || typeof c.ms !== "number") return [c.error || ("HTTP " + c.status), "bad"];
    var def = ND_CHECKS.filter(function (d) { return d[0] === key; })[0] || [key, key, 400, 900];
    var txt = c.ms + " ms" + (c.mbit ? " · " + c.mbit + " Mbit/s" : "") + (c.from ? " · " + c.from : "");
    return [txt, c.ms <= def[2] ? "good" : c.ms <= def[3] ? "ok" : "bad"];
  }
  function ndReport() {
    var L = [], last = ND.rounds[ND.rounds.length - 1] || {};
    L.push("Network diagnostics log (Umbrel Studio " + VERSION + ")");
    L.push("Saved " + new Date().toString());
    L.push("Device: " + navigator.userAgent);
    L.push("Dashboard: " + location.host + " · rounds: " + ND.rounds.length + (ND.rounds.length ? " · from " + ND.rounds[0].at + " to " + last.at : ""));
    if (last.cf) L.push("Cloudflare location: " + last.cf.colo + " · " + (last.cf.ipv6 ? "IPv6" : "IPv4") + " · " + last.cf.http + " · " + last.cf.tls + " · country " + last.cf.loc);
    L.push("");
    L.push("SUMMARY (ms; download/upload in Mbit/s)            count  fails    min median    p95    max");
    ND_CHECKS.forEach(function (d) {
      var s = ndStats(d[0]); if (!s.n) return;
      var f = function (x) { return (x === null || x === undefined ? "-" : String(x)).padStart(7); };
      L.push((d[1]).padEnd(50).slice(0, 50) + String(s.n).padStart(6) + String(s.fails).padStart(7) + f(s.min) + f(s.med) + f(s.p95) + f(s.max));
    });
    var appHosts = {}; ND.rounds.forEach(function (R) { Object.keys(R.apps || {}).forEach(function (h) { (appHosts[h] = appHosts[h] || []).push(R.apps[h]); }); });
    Object.keys(appHosts).forEach(function (h) {
      var v = appHosts[h].filter(function (a) { return !a.error; }).map(function (a) { return a.ms; }).sort(function (a, b) { return a - b; });
      L.push(("App " + h).padEnd(50).slice(0, 50) + String(appHosts[h].length).padStart(6) + String(appHosts[h].length - v.length).padStart(7) +
        String(v[0] === undefined ? "-" : v[0]).padStart(7) + String(v.length ? v[Math.floor(v.length / 2)] : "-").padStart(7) + String(v.length ? v[Math.min(v.length - 1, Math.floor(v.length * 0.95))] : "-").padStart(7) + String(v.length ? v[v.length - 1] : "-").padStart(7));
    });
    var W = window.__studioWsLog;
    L.push("");
    if (W) {
      L.push("DASHBOARD'S OWN LIVE CONNECTION (this page, since it was opened " + Math.round(performance.now() / 1000) + " s ago): " + W.length + " attempts");
      W.forEach(function (w, i) { L.push("  " + (i + 1) + ". at " + Math.round(w.at / 1000) + " s: " + (w.open !== undefined ? "opened in " + w.open + " ms" : "never opened") +
        (w.error !== undefined ? ", error after " + w.error + " ms" : "") + (w.close ? ", closed after " + Math.round(w.close.after / 1000) + " s (code " + w.close.code + (w.close.reason ? " " + w.close.reason : "") + ")" : ", still open") +
        ", " + (w.sent || []).length + " sent / " + (w.got || []).length + " received"); });
    } else L.push("Dashboard's own live connection: not recorded (switch on \"Record the dashboard's live connection\" and reload to include it).");
    // 2.18.17: same-site checks fine but every live connection and every other site refused at once = this browser
    // blocks them (an embedded or locked-down browser, an extension), not the server or the network
    var blocked = ND.rounds.filter(function (R) {
      var hosts = Object.keys(R.apps || {});
      return R.c.page_server && R.c.page_server.ok && R.c.live_open && R.c.live_open.ok === false && /refused/.test(R.c.live_open.error || "") &&
        hosts.length && hosts.every(function (h) { return /Failed to fetch/.test(R.apps[h].error || ""); });
    }).length;
    if (blocked) L.push("NOTE: in " + blocked + " of " + ND.rounds.length + " round(s) this browser refused every live connection and every other website straight away, while the dashboard itself answered. " +
      "That pattern means the browser blocks them (an embedded or locked-down browser, or an extension), not a fault on the server or the network: try the same test in another browser.");
    var offc = ND.rounds.length && ND.rounds[ND.rounds.length - 1].server && ND.rounds[ND.rounds.length - 1].server.containers_off;
    if (offc && offc.length) L.push("Stopped on purpose by your settings (not a fault): " + offc.join(", ") + ".");
    L.push("");
    L.push("ROUNDS");
    ND.rounds.forEach(function (R) {
      var parts = ND_CHECKS.map(function (d) { var c = R.c[d[0]]; return d[0] + " " + (c ? (c.ok === false || typeof c.ms !== "number" ? "FAIL(" + (c.error || c.status) + ")" : c.ms + (c.mbit ? "/" + c.mbit + "Mb" : "")) : "-"); });
      var sv = R.server ? " | server load " + (R.server.load || []).join("/") + " mem free " + ((R.server.memory_mb || {}).available) + "MB swap used " +
        (((R.server.memory_mb || {}).swap_total || 0) - ((R.server.memory_mb || {}).swap_free || 0)) + "MB inside umbrel " + ((R.server.inside_ms || {}).umbrel || []).join(" ") +
        " router " + ((R.server.inside_ms || {}).router || []).join(" ") + (R.server.containers_not_up && R.server.containers_not_up.length ? " NOT UP: " + R.server.containers_not_up.join(",") : "") : "";
      var ap = Object.keys(R.apps || {}).map(function (h) { var a = R.apps[h]; return h.split(".")[0] + " " + (a.error ? "FAIL(" + a.error + ")" : a.ms); }).join(" ");
      if (R.umbrel_ws) ap += (ap ? " " : "") + "| dashboard-live attempts " + R.umbrel_ws.attempts + " opened " + R.umbrel_ws.opened + " failed " + R.umbrel_ws.failed + " open-now " + R.umbrel_ws.open_now;
      L.push("#" + R.n + " " + R.at + " " + R.visible + (R.online ? "" : " OFFLINE") + (R.cf ? " " + R.cf.colo : "") + (R.net && R.net.type ? " net " + R.net.type + "/" + R.net.rtt + "ms" : "") +
        " | " + parts.join(" ") + sv + (ap ? " | apps " + ap : "") + (R.errors ? " | errors " + R.errors.join("; ") : ""));
    });
    L.push("");
    L.push("FULL DATA (JSON)");
    L.push(JSON.stringify(ND.rounds));
    return L.join("\n");
  }
  function ndDownload(status) {
    if (!ND.rounds.length) return say(status, "Nothing logged yet: run a test first.", true);
    var blob = new Blob([ndReport()], { type: "text/plain" }), a = el("a", { href: URL.createObjectURL(blob),
      download: "network-diagnostics-" + location.host + "-" + new Date().toISOString().slice(0, 16).replace(/[:T]/g, "-") + ".txt", style: "display:none" });
    document.body.appendChild(a); a.click(); setTimeout(function () { URL.revokeObjectURL(a.href); a.remove(); }, 1000);
    say(status, "Log downloaded (" + ND.rounds.length + " rounds).");
  }
  function ndPaint() {
    var box = ND.box; if (!box || !box.isConnected) return;
    box.innerHTML = ""; ndFill(box);
  }
  function ndFill(box) {
    var status = ND.status;
    var everySel = el("select", { class: "studio-text studio-nd-sel", "aria-label": "Test every", disabled: ND.running ? "disabled" : null });
    [[15, "every 15 s"], [30, "every 30 s"], [60, "every minute"], [300, "every 5 min"]].forEach(function (o) {
      everySel.appendChild(el("option", { value: String(o[0]), text: o[1], selected: ND.every === o[0] ? "selected" : null })); });
    everySel.addEventListener("change", function () { ND.every = +everySel.value; });
    var stopSel = el("select", { class: "studio-text studio-nd-sel", "aria-label": "Stop after", disabled: ND.running ? "disabled" : null });
    [[600, "for 10 min"], [1800, "for 30 min"], [3600, "for 1 hour"], [10800, "for 3 hours"], [0, "until I stop it"]].forEach(function (o) {
      stopSel.appendChild(el("option", { value: String(o[0]), text: o[1], selected: ND.stopAfter === o[0] ? "selected" : null })); });
    stopSel.addEventListener("change", function () { ND.stopAfter = +stopSel.value; });
    box.appendChild(el("div", { class: "studio-look-head" }, [
      el("div", {}, [el("div", { class: "studio-label", text: "Test the connection" }),
        el("div", { class: "studio-sub", text: "Checks each step from this device to the server (Cloudflare, dashboard, apps, speed, server load) and logs the results here." })]),
      el("button", { type: "button", class: "studio-btn", disabled: ND.busy || ND.running ? "disabled" : null, text: ND.busy && !ND.running ? "Testing..." : "Test once",
        onclick: function () { say(status, "Testing (about 15 seconds)..."); ndRound().then(function () { say(status, "Diagnostics complete. Download the log to review."); }); } })]));
    box.appendChild(el("div", { class: "studio-look-head studio-nd-keep" }, [
      el("div", {}, [el("div", { class: "studio-label", text: "Keep testing" }), el("div", { class: "studio-sub studio-nd-clock", text: ndClockText() })]),
      toggle(ND.running, "Keep testing", function (on) { if (on) { ndStart(); say(status, "Testing on repeat. Keep this tab open; it carries on with Studio closed."); } else ndStop("Stopped. The log is kept."); })]));
    box.appendChild(el("div", { class: "studio-nd-repeat" }, [everySel, stopSel]));
    var last = ND.rounds[ND.rounds.length - 1];
    if (last) {
      // kit 2.23: the last test at a glance, as three small tiles (like Umbrel's Live Usage widgets)
      var cv = function (k) { return last.c && last.c[k] && !last.c[k].error ? last.c[k] : null; };
      var lat = cv("page_server") || cv("page_edge") || cv("cf"), dn = cv("download"), up = cv("upload");
      var tileOf = function (label, v, unit, good, ok, high) {
        var n = v === null || v === undefined ? null : +v, cls = n === null ? "unknown" : (high ? (n >= good ? "good" : n >= ok ? "ok" : "bad") : (n <= good ? "good" : n <= ok ? "ok" : "bad"));
        return el("div", { class: "studio-stat is-" + cls }, [el("div", { class: "studio-stat-key", text: label }),
          el("div", { class: "studio-stat-val" }, [n === null ? "–" : String(n), el("span", { class: "studio-stat-unit", text: n === null ? "" : " " + unit })])]);
      };
      box.appendChild(el("div", { class: "studio-stats" }, [
        tileOf("Latency", lat ? lat.ms : null, "ms", 400, 900, false),
        tileOf("Download", dn ? dn.mbit : null, "Mbit/s", 10, 3, true),
        tileOf("Upload", up ? up.mbit : null, "Mbit/s", 5, 1.5, true)]));
      var tbl = el("div", { class: "studio-conn" });
      tbl.appendChild(el("div", { class: "studio-conn-row is-info" }, [el("span", { text: "Last test" }),
        el("b", { text: new Date(last.at).toLocaleTimeString() + (last.cf ? " · Cloudflare " + last.cf.colo + (last.cf.ipv6 ? " (IPv6)" : " (IPv4)") : "") + (last.visible !== "visible" ? " · tab was in the background" : "") })]));
      ND_CHECKS.forEach(function (d) {
        var v = ndShow(d[0], last.c[d[0]]), s = ndStats(d[0]);
        var med = s.n > 1 ? " (typical " + s.med + (d[0] === "download" || d[0] === "upload" ? " Mbit/s" : " ms") + (s.fails ? ", " + s.fails + " failed" : "") + ")" : "";
        tbl.appendChild(el("div", { class: "studio-conn-row is-" + v[1] }, [el("span", { text: d[1] }), el("b", { text: v[0] + med })]));
      });
      Object.keys(last.apps || {}).forEach(function (h) {
        var a = last.apps[h];
        tbl.appendChild(el("div", { class: "studio-conn-row is-" + (a.error ? "bad" : a.ms <= 700 ? "good" : a.ms <= 1500 ? "ok" : "bad") }, [
          el("span", { text: "App: " + h }), el("b", { text: a.error ? a.error : a.ms + " ms" })]));
      });
      if (last.server) {
        var S = last.server, m = S.memory_mb || {};
        tbl.appendChild(el("div", { class: "studio-conn-row is-" + ((S.containers_not_up || []).length ? "bad" : "info") }, [el("span", { text: "Server" }),
          el("b", { text: "load " + (S.load || []).join(" / ") + " on " + S.cpus + " cores · " + Math.round((m.available || 0) / 102.4) / 10 + " GB memory free · swap used " +
            ((m.swap_total || 0) - (m.swap_free || 0)) + " MB · " + (S.disk_gb || {}).free + " GB disk free" + ((S.containers_not_up || []).length ? " · NOT RUNNING: " + S.containers_not_up.join(", ") : "") })]));
      }
      box.appendChild(tbl);
    }
    var wsOn = false; try { wsOn = localStorage.getItem("umbrel-studio-wsdebug") === "1"; } catch (e) {}
    box.appendChild(el("div", { class: "studio-look-head studio-nd-ws" }, [
      el("div", {}, [el("div", { class: "studio-label", text: "Record the dashboard's live connection" }),
        el("div", { class: "studio-sub", text: window.__studioWsLog ? "Recording: " + window.__studioWsLog.length + " attempts so far on this page." :
          "Logs each time the dashboard's live connection opens or drops. This browser only; starts after a reload." })]),
      toggle(wsOn, "Record the dashboard's live connection", function (on) {
        try { localStorage.setItem("umbrel-studio-wsdebug", on ? "1" : "0"); } catch (e) {}
        say(status, on ? "On: reload the dashboard (Ctrl+F5) to start recording; the log then lists every reconnect." : "Off after the next reload.");
      })]));
    box.appendChild(el("div", { class: "studio-look-head studio-nd-logrow" }, [
      el("div", {}, [el("div", { class: "studio-label", text: "The log" + (ND.rounds.length ? " (" + plural(ND.rounds.length, "test") + ")" : "") }),
        el("div", { class: "studio-sub", text: "Kept in this browser (up to " + ND_MAX + " tests). While testing on repeat, keep this tab open (Studio can be closed)." })]),
      el("div", { class: "studio-hb-actions" }, [
        el("button", { type: "button", class: "studio-btn", text: "Clear the log", disabled: ND.rounds.length && !ND.busy ? null : "disabled", onclick: function () {
          ask("Clear the " + ND.rounds.length + " logged tests?").then(function (ok) { if (!ok) return;
          ND.rounds = []; ndSave(); ndPaint(); say(status, "Log cleared.");
    });
  } }),
        el("button", { type: "button", class: "studio-btn studio-btn-gold", text: "Download the log", onclick: function () { ndDownload(status); } })])]));
  }
  function renderNetDiag(body, status) {
    body.appendChild(el("div", { class: "studio-section-head" }, [el("div", {}, [el("div", { class: "studio-h", text: "Network diagnostics" }),
      el("div", { class: "studio-sub", text: "Run network diagnostics on this device and export a log." })])]));
    var box = el("div", { class: "studio-look studio-nd" });
    body.appendChild(box);
    ND.box = box; ND.status = status;
    ndFill(box);
  }

  // Troubleshooting (Optimizations): the two saved copies to clear, then the network test
  function renderTrouble(body, status) {
    body.appendChild(el("div", { class: "studio-section-head" }, [el("div", {}, [el("div", { class: "studio-h", text: "Troubleshooting" }),
      el("div", { class: "studio-sub", text: "Use these if the dashboard looks out of date or loads slowly." })])]));
    // one button for both copies (kit 2.17): this browser's copy (the dashboard opens from it at once) and
    // Cloudflare's copy (kept close to each device); both refill by themselves
    body.appendChild(el("div", { class: "studio-row" }, [
      el("div", {}, [el("div", { class: "studio-label", text: "Clear cache" }),
        el("div", { class: "studio-sub", text: "Removes the copies of the dashboard stored in this browser and on Cloudflare, which make it open faster. They are rebuilt automatically. Settings and data are not affected." })]),
      el("button", { type: "button", class: "studio-btn", text: "Clear cache", onclick: function () {
        say(status, "Clearing...");
        Promise.all([swRemove().then(function () { swRegister(); }), clearEdge().then(function () { return true; }, function () { return false; })])
          .then(function (r) { say(status, r[1] ? "Cache cleared. Reload the page to load the latest version." : "Browser cache cleared. The Cloudflare cache could not be cleared.", !r[1]); });
      } })]));
    // kit 2.33: the speed test here too, for later checks (the same one as in Harrbor Apps)
    body.appendChild(el("div", { class: "studio-row", "data-part": "speedtest" }, [
      el("div", {}, [el("div", { class: "studio-label", text: "Speed test" }),
        el("div", { class: "studio-sub", text: "Measures loading and the opening animation, every menu (Umbrel's, Harrbor's and the hidden ones, with their sub-menus), apps opening in windows and drawing, then compares engines and devices. Run it here, or in every open Harrbor app at once." })]),
      el("div", { class: "studio-hb-actions" }, [el("button", { type: "button", class: "studio-btn studio-speed-run", text: "Run", onclick: speedStart }),
        el("button", { type: "button", class: "studio-btn studio-speed-apps", text: "Run in my apps", onclick: function () { speedAskApps(status); } }),
        el("button", { type: "button", class: "studio-btn studio-speed-res", text: "Results", onclick: function () { speedResults(status); } })])]));
    // kit 2.25: safe mode, where you look when something breaks
    body.appendChild(el("div", { class: "studio-row", "data-part": "classic" }, [
      el("div", {}, [el("div", { class: "studio-label", text: "Harrbor classic" }),
        el("div", { class: "studio-sub", text: "All Harrbor settings in a single view (fallback if Umbrel Settings changes)." })]),
      el("button", { type: "button", class: "studio-btn", text: "Open", onclick: function () { openStudio("visuals", null); } })]));
    body.appendChild(el("div", { class: "studio-sub studio-tip", text: "If the dashboard misbehaves, open " + location.host + "/?studio=off to load it without Harrbor in that browser (/?studio=on brings it back)." }));
  }
  function renderOptimize(body, status) { stack(body, status, [["speed", renderSpeed], ["trouble", renderTrouble], ["network", renderNetDiag]]); }
  var RENDER = { help: renderHelp, visuals: renderVisuals, layout: renderLayout, optimize: renderOptimize, updates: renderUpdates, backup: renderBackup, ai: renderAI, apps: renderApps };

  // ------------------------------------------------------------------ keep everything applied
  // kit 2.16.6: Studio's own tooltips: a dark box with a gold outline, like the settings window, instead of the
  // browser's plain one. Any Studio part with a title (or data-studio-tip) gets it; mouse only (touch has no hover).
  // The dial's icons show theirs at once, above the icon; the rest after a moment.
  var tipBox = null, tipFor = null, tipTimer = 0;
  function tipHide() { clearTimeout(tipTimer); tipFor = null; if (tipBox) tipBox.classList.remove("is-on"); }
  function tipShow(t) {
    var text = t.getAttribute("data-studio-tip");
    if (!text || !t.isConnected) return;
    if (!tipBox) { tipBox = el("div", { class: "studio-tooltip", role: "tooltip" }); document.body.appendChild(tipBox); }
    tipBox.textContent = text;
    tipBox.classList.add("is-on");
    var r = t.getBoundingClientRect(), w = tipBox.offsetWidth, h = tipBox.offsetHeight;
    var top = r.top - h - 8; if (top < 6) top = r.bottom + 8;
    var left = Math.max(6, Math.min(innerWidth - w - 6, r.left + r.width / 2 - w / 2));
    tipBox.style.left = Math.round(left) + "px"; tipBox.style.top = Math.round(top) + "px";
  }
  document.addEventListener("pointerover", function (e) {
    if (e.pointerType !== "mouse" || !e.target || !e.target.closest) return;
    var t = e.target.closest("[title], [data-studio-tip]");
    if (!t || t === tipFor) return;
    if (t.hasAttribute("title")) {
      var mine = (typeof t.className === "string" && /(^|\s)studio-/.test(t.className)) || t.closest(".studio-overlay, .studio-dial, .studio-pop, .studio-wm, .studio-notices");
      if (!mine) return;
      t.setAttribute("data-studio-tip", t.getAttribute("title")); t.removeAttribute("title");
    }
    tipHide(); tipFor = t;
    if (e.buttons) return;          // not while dragging or turning the dial
    if (t.hasAttribute("data-studio-tip-now")) tipShow(t); else tipTimer = setTimeout(function () { if (tipFor === t) tipShow(t); }, 350);
  }, true);
  document.addEventListener("pointerout", function (e) {
    if (tipFor && (!e.relatedTarget || !tipFor.contains(e.relatedTarget))) tipHide();
  }, true);
  ["pointerdown", "wheel", "keydown"].forEach(function (k) { document.addEventListener(k, tipHide, true); });
  window.addEventListener("scroll", tipHide, true);

  function markRoute() {
    var home = location.pathname === "/";
    if (home !== document.documentElement.hasAttribute("data-studio-home")) {
      if (home) origSetAttr.call(document.documentElement, "data-studio-home", ""); else document.documentElement.removeAttribute("data-studio-home");
    }
    var login = location.pathname.indexOf("/login") === 0;
    if (login !== document.documentElement.hasAttribute("data-studio-login")) {
      if (login) origSetAttr.call(document.documentElement, "data-studio-login", ""); else document.documentElement.removeAttribute("data-studio-login");
    }
  }
  function applyShape() {
    var round = config.iconShape === "round", de = document.documentElement;
    if (round !== de.hasAttribute("data-studio-round")) { if (round) origSetAttr.call(de, "data-studio-round", ""); else de.removeAttribute("data-studio-round"); }
  }
  function applyAll() {
    markRoute();
    applyShape();
    applyWallCss();
    applyLayout();
    applyImages();
    applyStyles();
    applyLook();
    if (location.pathname.indexOf("/settings") === 0) decorateSettings();
    if (IN_HARRBOR && shownWall && hbBarsFor !== shownWall) { hbBarsFor = shownWall; setTimeout(hbBars, 1200); }
    dialSync();
  }
  // ------------------------------------------------------------------ the dock and app dial (kit 2.16)
  // With the dial on, the dock is a single round button. Pressing it opens everything on a half dial above it: the
  // dock's own buttons (Files, Photos, App Store, Settings...) on the inner ring, your apps on one to three rings
  // around them. Drag the dial round (or scroll, or use the arrow keys) and the apps turn, starting again from the
  // first after the last. Tap to open; hold and drag to move an icon to another place; hold and let go for its menu
  // (Umbrel's app menu: open, restart, uninstall...). Customizations > Dock and app dial.
  var DIAL_APPS_KEY = "umbrel-studio-dial-apps";
  var dialBtn = null, dialRoot = null, dialApps = null, dialAppsAt = 0, dialGapStyle = null, dialPop = null, dialUpdateFn = null, dialRevalInFlight = null;
  try {
    var savedDialApps = JSON.parse(localStorage.getItem(DIAL_APPS_KEY) || "null");
    if (Array.isArray(savedDialApps) && savedDialApps.length) dialApps = savedDialApps;
  } catch (e) {}
  var DIAL_LINE = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256"><g fill="none" stroke="#fff" stroke-width="16" stroke-linecap="round">' +
    '<path d="M52 176 a76 76 0 0 1 152 0"/><path d="M92 176 a36 36 0 0 1 72 0"/><path d="M44 190 h168"/></g><g fill="#fff">' +
    '<circle cx="70" cy="132" r="12"/><circle cx="104" cy="98" r="12"/><circle cx="152" cy="98" r="12"/><circle cx="186" cy="132" r="12"/></g></svg>';
  function dialCfg() { return (config && config.dial) || normDial({}); }
  function dialIcon(style) {
    var st = style || dialCfg().style;
    if (st === "auto") st = dockPack();
    var p = findPack(st);
    return svgUrl(p && p.icons.dial ? p.icons.dial : DIAL_LINE);
  }
  function dialGlass(node) {      // the dock's own glass: same blur as Umbrel draws it (or as Studio set it)
    var g = document.querySelector(".shadow-dock-drop > div[aria-hidden]:first-child");
    var bf = g ? getComputedStyle(g).backdropFilter || getComputedStyle(g).webkitBackdropFilter : "";
    node.appendChild(el("div", { "aria-hidden": "true", class: "studio-dial-glass", style: bf && bf !== "none" ? "backdrop-filter:" + bf + ";-webkit-backdrop-filter:" + bf : "" }));
    node.appendChild(el("div", { "aria-hidden": "true", class: "studio-dial-edge" }));
  }
  function dialDock() { var d = document.querySelector(".shadow-dock-drop"); return d && d.offsetParent !== null ? d : null; }
  function dockLinks() {          // the dock's buttons as Umbrel has them: id -> its link
    var out = {};
    document.querySelectorAll('.shadow-dock-drop a[href]').forEach(function (a) {
      var h = a.closest("[data-studio-dock]"); if (h) out[h.getAttribute("data-studio-dock")] = a;
    });
    return out;
  }
  function dialItems(d) {         // the dock's icons that are showing, left to right
    return Array.prototype.filter.call(d.children, function (c) {
      return c.tagName === "DIV" && /\baspect-square\b/.test(c.getAttribute("class") || "") && c.offsetWidth > 0;
    });
  }
  function dialHome() { return location.pathname === "/" && !!token() && !document.documentElement.hasAttribute("data-studio-login"); }
  function dialGap(css) {
    if (!dialGapStyle) { dialGapStyle = el("style", { id: "studio-dial-gap" }); document.head.appendChild(dialGapStyle); }
    if (dialGapStyle.textContent !== css) dialGapStyle.textContent = css;
  }
  // what the dial changes on the page: the dock becomes the one button; the home screen's app icons go (if chosen)
  function dialCss(c) {
    if (!c.on) return "";
    var css = [".shadow-dock-drop > div.aspect-square{display:none !important}",
      "html:not([data-studio-home]) .shadow-dock-drop{display:none !important}",      // settings and other pages: no empty round dock
      ".shadow-dock-drop{width:var(--studio-dial-dock,62px) !important;height:var(--studio-dial-dock,62px) !important;min-width:0 !important;padding:0 !important;justify-content:center !important;border-radius:9999px !important}"];
    if (c.home === "hide") css.push("html:not([data-studio-login]) div.flex.w-full.grow.overflow-hidden:has(button.group){opacity:0 !important;pointer-events:none !important}");
    if (c.bx || c.by) css.push(".shadow-dock-drop{translate:" + c.bx + "vw " + (-c.by) + "vh !important}");
    // (kit 2.18.12: the greeting's place is set in layoutCss, per device and style)
    // Umbrel's Search button sits where the dial opens: off unless switched on here (Ctrl+K still opens search)
    if (!c.search) css.push("div.flex.h-full.w-full.flex-col.items-center.justify-between > button.umbrel-material-context-menu:has(canvas){display:none !important}");
    return css.join("\n");
  }
  function dialSync() {
    if (!DIAL_LINE) return;          // early in the start, before this part of Studio has run
    markRoute();
    var c = dialCfg(), d = dialDock();
    dialGap(dialCss(c));
    if (!c.on || !dialHome() || !d) { if (dialBtn) { dialBtn.remove(); dialBtn = null; } dialClose(); return; }
    if (!dialBtn || !dialBtn.isConnected || dialBtn.parentNode !== d) {
      if (dialBtn) dialBtn.remove();
      // the dock itself is the round, see-through button (Umbrel's own glass); this only carries the icon and the tap
      dialBtn = el("button", { type: "button", class: "studio-dial-btn", "aria-label": "Apps and dock", "data-studio-tip": "Apps", onclick: function (e) { e.stopPropagation(); dialRoot ? dialClose() : dialOpen(); } });
      dialBtn.addEventListener("pointerdown", function () { dialRevalidate(); }, { passive: true });
      dialBtn.addEventListener("touchstart", function () { dialRevalidate(); }, { passive: true });
      dialBtn.appendChild(el("img", { class: "studio-dial-btn-icon", alt: "", draggable: "false" }));
      d.appendChild(dialBtn);          // last in the dock (it takes no room itself; the dock is sized round it)
    }
    var img = dialBtn.querySelector("img"), want = dialIcon();
    if (img.getAttribute("src") !== want) origSetAttr.call(img, "src", want);
    var size = Math.round(62 * (c.button / 100));          // the round dock's size
    d.style.setProperty("--studio-dial-dock", size + "px");
    dialBtn.style.width = dialBtn.style.height = size + "px";
    dialBtn.style.left = "0px"; dialBtn.style.bottom = "0px";
  }
  setInterval(function () { if (document.visibilityState === "visible") dialSync(); }, 1000);
  // kit 2.18.20: checked 5 times a second and freed after 0.4 s (was up to 2.5 s), so a click right after a menu closes still lands
  setInterval(function () { if (document.visibilityState === "visible") unstickPage(); }, 200);
  // kit 2.18.19: Umbrel's menus and dialogs make the page ignore the mouse while they are open (pointer-events: none
  // on <body>). If one goes away without undoing that (an app menu opened from the dial for an app Umbrel no longer
  // knows), every click is lost, the dial button included. Nothing open and the page still deaf: hear the mouse again.
  var stuckSince = 0;
  function unstickPage() {
    var b = document.body;
    if (!b || b.style.pointerEvents !== "none") { stuckSince = 0; return; }
    var open = document.querySelector('[role="menu"], [role="dialog"], [role="alertdialog"], [data-radix-popper-content-wrapper], [data-state="open"][role]');
    if (open) { stuckSince = 0; return; }
    if (!stuckSince) { stuckSince = Date.now(); return; }
    if (Date.now() - stuckSince >= 400) { b.style.pointerEvents = ""; stuckSince = 0; }
  }

  window.addEventListener("resize", function () { dialSync(); dialClose(); });

  // ---- what the dial shows: zero-wait local cache, revalidated asynchronously in the background
  function dialSaveApps(list) {
    list = (list || []).filter(function (a) { return a && /^[a-z0-9._-]+$/i.test(a.id); })
      .map(function (a) { return { id: a.id, name: a.name || appName(a.id), icon: a.icon }; });
    list.forEach(function (a) { if (a.name && seenApps[a.id] !== a.name) { seenApps[a.id] = a.name; try { localStorage.setItem(APPS_KEY, JSON.stringify(seenApps)); } catch (e) {} } });
    var iconsChanged = false;
    list.forEach(function (a) {
      if (typeof a.icon === "string" && /^https?:\/\//i.test(a.icon) && appIcons[a.id] !== a.icon) { appIcons[a.id] = a.icon; iconsChanged = true; }
    });
    if (iconsChanged) { try { localStorage.setItem(ICONS_KEY, JSON.stringify(appIcons)); } catch (e) {} }
    dialApps = list; dialAppsAt = Date.now();
    knownAppIds = list.map(function (a) { return String(a.id).toLowerCase(); });
    try { localStorage.setItem(DIAL_APPS_KEY, JSON.stringify(list)); localStorage.setItem(KNOWN_APPS_KEY, JSON.stringify(knownAppIds)); } catch (e) {}
    return list;
  }
  function dialApplyList(list) {
    var prevJson = dialApps ? JSON.stringify(dialApps.map(function (a) { return [a.id, a.name, a.icon || ""]; })) : "";
    var clean = dialSaveApps(list);
    var nextJson = JSON.stringify(clean.map(function (a) { return [a.id, a.name, a.icon || ""]; }));
    if (dialRoot && dialUpdateFn && nextJson !== prevJson) dialUpdateFn(clean);
    return clean;
  }
  function dialRevalidate() {
    if (!studioOnline || !token()) return Promise.resolve(dialApps || []);
    if (dialRevalInFlight) return dialRevalInFlight;
    dialRevalInFlight = fetch("/trpc/apps.list", { headers: { Authorization: "Bearer " + token() }, cache: "no-store" })
      .then(function (r) { return r.json(); })
      .then(function (j) {
        dialRevalInFlight = null;
        var raw = (j && j.result && j.result.data) || [];
        return dialApplyList(raw.map(function (a) { return { id: a.id, name: a.name || appName(a.id), icon: a.icon }; }));
      })
      .catch(function () { dialRevalInFlight = null; return dialApps || []; });
    return dialRevalInFlight;
  }
  function dialLoadAppsSync() {
    if (dialApps && dialApps.length) return dialApps;
    var home = homeOrder();
    if (home.length) return home.map(function (id) { return { id: id, name: seenApps[id] || appName(id), icon: appIcons[id] }; });
    var keys = Object.keys(seenApps);
    if (keys.length) return keys.map(function (id) { return { id: id, name: seenApps[id], icon: appIcons[id] }; });
    return [];
  }
  function dialLoadApps() {
    var cached = dialLoadAppsSync();
    if (!studioOnline || (dialApps && Date.now() - dialAppsAt < 15000)) return Promise.resolve(cached);
    if (cached.length) { dialRevalidate(); return Promise.resolve(cached); }
    return dialRevalidate();
  }
  function homeOrder() {
    var seen = [];
    document.querySelectorAll('button.group[class*="--app-w"] img').forEach(function (im) {
      var m = APP_RE.exec(im.getAttribute("data-studio-orig") || im.getAttribute("src") || ""); if (m) seen.push(m[1].toLowerCase());
    });
    return seen;
  }
  // every item, in order: [{key: "dock:files" | "app:immich", id, name, base, hidden}]
  function dialEverything(apps) {
    var c = dialCfg(), L = config.layout, links = dockLinks();
    var base = DOCK_ITEMS.filter(function (d) { return links[d[0]] || !Object.keys(links).length; }).map(function (d) {
      return { key: "dock:" + d[0], id: d[0], name: d[1], base: true, hidden: d[0] !== "settings" && L.hiddenDock.indexOf(d[0]) >= 0 };
    });
    var ap = apps.map(function (a) { return { key: "app:" + a.id, id: a.id, name: a.name, base: false, hidden: L.hiddenApps.indexOf(a.id) >= 0 }; });
    if (c.sort === "az") ap.sort(function (a, b) { return a.name.localeCompare(b.name); });
    else {
      var home = homeOrder(), mine = c.order;
      var rank = function (it) { var i = mine.indexOf(it.key); if (i >= 0) return i; var h = home.indexOf(it.id); return 1000 + (h < 0 ? 999 : h); };
      ap.sort(function (a, b) { return rank(a) - rank(b); });
      base.sort(function (a, b) { var x = mine.indexOf(a.key), y = mine.indexOf(b.key); return (x < 0 ? 1e4 : x) - (y < 0 ? 1e4 : y); });
    }
    return base.concat(ap);
  }
  function dialSetOrder(items) {      // remember the order of everything (switches the order to "mine")
    var c = config.dial;
    c.order = items.map(function (it) { return it.key; }).slice(0, 300);
    c.sort = "mine";
  }
  function dialLaunch(it) {
    if (!it.base && !studioOnline) { dialClose(); needsConnection(it.name || it.id); return; }
    if (!it.base && Array.isArray(knownAppIds) && knownAppIds.length && knownAppIds.indexOf(String(it.id).toLowerCase()) < 0) {
      if (dialApps) { dialApps = dialApps.filter(function (a) { return a.id !== it.id; }); try { localStorage.setItem(DIAL_APPS_KEY, JSON.stringify(dialApps)); } catch (e) {} }
      if (dialRoot && dialUpdateFn) dialUpdateFn(dialApps || []);
      if (typeof umToast === "function") { try { umToast.warning(it.name + " was uninstalled", { description: "Removed it from your dial.", duration: 4000 }); return; } catch (e) {} }
      if (typeof ask === "function") ask(it.name + " was uninstalled\n\nIt is no longer installed on your server and has been removed from the dial.", "OK").catch(function () {});
      return;
    }
    dialClose();
    if (it.base) {
      var a = dockLinks()[it.id];
      if (a) a.click(); else location.href = it.id === "live-usage" ? "/?dialog=live-usage" : "/" + it.id;
      return;
    }
    var b = homeButton(it.id);
    if (b) { b.click(); return; }
    window.open("https://" + it.id + "." + location.hostname + "/", "_blank");     // not on the home screen: its own address
  }
  function homeButton(id) {
    var im = document.querySelector('button.group img[data-studio-orig*="/' + id + '/icon."], button.group img[src*="/' + id + '/icon."]');
    return im && im.closest("button");
  }
  function dialIconOf(it) {
    if (!it.base) return appIcon(it.id);
    var ov = (live().icons || {})["dock:" + it.id];
    return ov && ov.url ? ov.url : dockOriginal(it.id);
  }
  function popClose() { if (dialPop) { dialPop.remove(); dialPop = null; } }
  function dialClose() {
    popClose();
    dialUpdateFn = null;
    if (!dialRoot) return;
    var r = dialRoot, sh = r._shade; dialRoot = null;
    r.classList.add("is-closing");
    if (sh) sh.classList.add("is-closing");
    setTimeout(function () { r.remove(); if (sh) sh.remove(); }, 180);
    document.removeEventListener("keydown", dialKey, true);
    if (dialBtn) dialBtn.classList.remove("is-open");
  }
  var dialKeyFn = null;
  function dialKey(e) { if (dialKeyFn) dialKeyFn(e); }
  // the size of the home screen's app icons here (Customizations > Layout > Icon size included)
  function homeIconPx() {
    var base = innerWidth >= 768 ? 64 : 48, v = config.layout && config.layout[innerWidth <= PHONE_MAX ? "phone" : "computer"];
    return base * (v && v.on ? v.icon / 100 : 1);
  }
  // the rings, inside out: the dock's buttons first, then the apps. Each ring holds as many icons as fit (at most
  // "apps per ring"); apps fill the rings in order and nothing repeats. Only the outer ring turns, and only when
  // it has more apps than room.
  // the rings, inside out: the dock's buttons, then the apps. Every icon sits in the middle of its ring, and icons
  // are one "pitch" apart along a ring and from ring to ring, so a few icons gather at the top instead of being
  // spread to the ends; apps fill the rings from the inside out (shared evenly when they all fit) and only the
  // outer ring turns, when it has more apps than room
  function dialRings(c, s, nBase, nApps, maxR, btn) {
    var pitch = s * (c.labels === "all" ? 1.6 : 1.36) * c.gap / 100, band = pitch;
    // kit 2.16.5: with names "at the top", the inner ring has a name bubble at its top, the dock's buttons either side
    var pill = c.labels === "center" && nBase > 0, pw = pill ? Math.max(s * 2.3, 104) : 0;
    var hole = Math.max(s * 0.8, btn / 2 + (c.labels === "center" && !pill ? 24 : 6));     // round the button (and the name above it)
    var rings = [], r = hole + band / 2;
    var extra = ((c.inner || 100) - 100) / 100 * band, least = btn / 2 + s * 0.55 + 4;   // kit 2.18.13: Button spacing
    if (nBase) {
      r = Math.max(least, Math.max(r, (nBase * pitch + pw) / Math.PI) + extra);
      rings.push({ base: true, r: r, n: nBase, m: nBase });
      r += band;
    }
    else r = Math.max(least, r + extra);
    var cap = [], need = 0, sum = 0;
    for (var j = 0; j < c.rows; j++) cap.push(Math.max(2, Math.min(c.perRing, Math.floor(Math.PI * (r + j * band) / pitch))));
    while (need < c.rows && sum < nApps) sum += cap[need++];
    var used = cap.slice(0, need), room = used.reduce(function (a, b) { return a + b; }, 0), left = nApps;
    used.forEach(function (fits, j) {
      var last = j === used.length - 1;
      var m = last ? left : (nApps <= room ? Math.round(nApps * fits / room) : fits);
      m = Math.max(0, Math.min(m, left));
      rings.push({ base: false, r: r + j * band, n: Math.min(fits, m), m: m, scroll: m > fits });
      left -= m;
    });
    rings = rings.filter(function (o) { return o.m > 0; });
    var inner = rings.length ? rings[0].r - band / 2 : hole, outer = rings.length ? rings[rings.length - 1].r + band / 2 : hole + band;
    var k = Math.min(1, maxR / outer);
    rings.forEach(function (o) {
      o.r *= k;
      if (o.base && pill) { o.gap = pw * k / o.r / 2; o.step = Math.min(pitch * k / o.r, (Math.PI - 2 * o.gap) / o.m); }
      else o.step = o.scroll ? Math.PI / o.n : Math.min(pitch * k / o.r, Math.PI / o.m);
    });
    return { R: Math.round(outer * k), s: s * k, hole: inner * k, band: band * k, pitch: pitch * k, rings: rings,
      pill: pill ? { w: Math.round(pw * k), h: Math.round(Math.max(26, s * k * 0.58)) } : null };
  }
  function dialOpen() {
    var d = dialDock(); if (!d || dialRoot) return;
    if (!dialApps || Date.now() - dialAppsAt > 15000) dialRevalidate();
    var apps = dialLoadAppsSync();
    var c = dialCfg(), all = dialEverything(apps);
    var base = all.filter(function (it) { return it.base && !it.hidden; }), list = all.filter(function (it) { return !it.base && !it.hidden; });
    if (!base.length && !list.length) return;
    var dr = d.getBoundingClientRect(), g, R, s, cx, cy, root, layer, label, disc;
    var spin = 0, target = 0, vel = 0, anim = 0, nodes = {}, lastSlot = null, maxSpin = 0, scrollRing = null, hovered = null, lastCentre = null;
    function build() {
      g = dialRings(c, homeIconPx() * c.icon / 100, base.length, list.length, Math.min(innerWidth / 2 - 8, dr.top + dr.height / 2 - 16), dr.height);
      R = g.R; s = Math.round(g.s); cx = R; cy = R;
      // which apps go on which ring
      var at = 0;
      g.rings.forEach(function (ring) { if (ring.base) ring.items = base; else { ring.items = list.slice(at, at + ring.m); at += ring.m; } });
      scrollRing = g.rings.filter(function (x) { return x.scroll; })[0] || null;
      maxSpin = scrollRing ? scrollRing.m - scrollRing.n : 0;
      spin = target = Math.max(0, Math.min(maxSpin, target));
    }
    build();
    root = el("div", { class: "studio-dial" + (config.iconShape === "round" ? " is-round" : ""), role: "dialog", "aria-label": "Apps and dock" });
    function frame() {
      // the dial's centre is the button's centre; its dark ring goes on below that, round the button, down to
      // the bottom of the screen, so the dial and the button are one shape
      // kit 2.18.13: it reaches 80 px past the bottom of the screen, so the little bounce as it opens never shows its end
      var pad = 80, ext = Math.max(0, Math.round(innerHeight - (dr.top + dr.height / 2))) + pad;
      root.style.width = 2 * R + "px"; root.style.height = (R + ext) + "px";
      root.style.left = Math.round(dr.left + dr.width / 2 - R) + "px";
      root.style.bottom = -pad + "px";
      var h = Math.round(g.hole), m = "radial-gradient(circle at 50% " + R + "px, transparent " + h + "px, #000 " + (h + 1) + "px, #000 " + (R - 1) + "px, transparent " + R + "px)";
      disc.style.webkitMask = disc.style.mask = m;
      // kit 2.18.16: a raised dock button would leave the round dark area ending above the screen's bottom edge.
      // Then it carries on straight down to the edge (an arch), leaving the hole round the button clear.
      disc.style.webkitMaskSize = disc.style.maskSize = disc.style.webkitMaskPosition = disc.style.maskPosition = disc.style.webkitMaskRepeat = disc.style.maskRepeat = "";
      if (ext - pad > R * 0.6) {
        var sq = "linear-gradient(#000,#000)", below = ext - h;
        disc.style.webkitMaskImage = disc.style.maskImage = [m, sq, sq, sq].join(",");
        disc.style.webkitMaskSize = disc.style.maskSize = [2 * R + "px " + (R + ext) + "px", (R - h) + "px " + h + "px", (R - h) + "px " + h + "px", 2 * R + "px " + below + "px"].join(",");
        disc.style.webkitMaskPosition = disc.style.maskPosition = ["0 0", "0 " + R + "px", (R + h) + "px " + R + "px", "0 " + (R + h) + "px"].join(",");
        disc.style.webkitMaskRepeat = disc.style.maskRepeat = "no-repeat";
      }
      label.style.maxWidth = Math.max(60, 2 * h - 10) + "px";
      root.querySelectorAll(".studio-dial-sep").forEach(function (x) { x.remove(); });
      // fine lines between the rings and round the edge: whole circles round the dial's centre, running on down
      // to the bottom of the screen like the dark ring
      var seps = g.rings.slice(0, -1).map(function (ring) { return Math.round(ring.r + g.band / 2); }).concat([R - 1]);
      seps.forEach(function (rr, i) {
        root.insertBefore(el("div", { class: "studio-dial-sep" + (i === seps.length - 1 ? " is-outer" : ""),
          style: "width:" + 2 * rr + "px;height:" + 2 * rr + "px;left:" + (R - rr) + "px;top:" + (R - rr) + "px" }), layer);
      });
      root._ext = ext;
    }
    disc = el("div", { class: "studio-dial-disc" }); dialGlass(disc); root.appendChild(disc);
    layer = el("div", { class: "studio-dial-icons" }); root.appendChild(layer);
    label = el("div", { class: "studio-dial-name" });
    if (c.labels === "center") root.appendChild(label);
    frame();
    function placeLabel() {
      var b = g.rings[0];
      if (g.pill && b && b.base) {           // the name bubble at the top of the inner ring
        label.classList.add("is-pill");
        label.style.width = g.pill.w + "px"; label.style.height = g.pill.h + "px"; label.style.lineHeight = g.pill.h + "px";
        label.style.maxWidth = "none";
        label.style.bottom = Math.round(root._ext + b.r - g.pill.h / 2) + "px";
      } else {
        label.classList.remove("is-pill");
        label.style.width = label.style.height = label.style.lineHeight = "";
        label.style.bottom = Math.round(root._ext + dr.height / 2 + 6) + "px";
      }
    }
    placeLabel();
    var shade = el("div", { class: "studio-dial-shade", onclick: dialClose });
    document.body.appendChild(shade);
    root._shade = shade;
    document.body.appendChild(root);
    dialRoot = root;
    if (dialBtn) dialBtn.classList.add("is-open");
    function place(node, x, y, sc, op) {
      node.style.width = node.style.height = s + "px";
      node.style.transform = "translate(" + (x - s / 2).toFixed(1) + "px," + (y - s / 2).toFixed(1) + "px) scale(" + sc.toFixed(3) + ")";
      node.style.opacity = op.toFixed(3);
      node.style.pointerEvents = op < 0.35 ? "none" : "";
    }
    function make(it, animateIn) {
      var node = nodes[it.key];
      if (node) return node;
      node = el("button", { type: "button", class: "studio-dial-app" + (it.base ? " is-base" : "") + (animateIn ? " is-entering" : ""), "data-key": it.key, "aria-label": it.name }, [el("img", { alt: "", draggable: "false" })]);
      origSetAttr.call(node.firstChild, "src", dialIconOf(it));
      if (!it.base) node.firstChild.onerror = function () { this.onerror = null; var r = remoteGalleryIcon(it.id); if (srcDesc && srcDesc.set && this.getAttribute("src") !== r) srcDesc.set.call(this, r); };
      if (c.labels === "all") node.appendChild(el("span", { text: it.name }));
      node._it = it;
      node.setAttribute("data-studio-tip", it.name); node.setAttribute("data-studio-tip-now", "");
      // the name bubble shows the icon under the pointer (or the one at the top of the turning ring)
      node.addEventListener("pointerenter", function () { hovered = it; if (label.isConnected) label.textContent = it.name; });
      node.addEventListener("pointerleave", function () { if (hovered === it) hovered = null; if (label.isConnected) label.textContent = lastCentre ? lastCentre.name : ""; });
      layer.appendChild(node); nodes[it.key] = node;
      if (animateIn) setTimeout(function () { if (node.isConnected) node.classList.remove("is-entering"); }, 280);
      return node;
    }
    function paint(animateDiff) {
      var keep = {}, centre = null, best = 9;
      g.rings.forEach(function (ring) {
        var scroll = ring === scrollRing, step = ring.step, m = ring.items.length, nl = Math.ceil(m / 2);
        ring.items.forEach(function (it, i) {
          // 0 = left end, PI = right end; still rings gather round the top, the turning one fills the half circle;
          // with the name bubble, the inner ring's buttons sit either side of it (first half left, the rest right)
          var th = scroll ? (i - spin + 0.5) * step
            : ring.gap ? (i < nl ? Math.PI / 2 - ring.gap - (nl - 1 - i + 0.5) * step : Math.PI / 2 + ring.gap + (i - nl + 0.5) * step)
            : Math.PI / 2 - ((m - 1) / 2 - i) * step;
          var node = make(it, animateDiff && !nodes[it.key]); keep[it.key] = 1;
          var mid = Math.abs(th - Math.PI / 2);
          if (!ring.base && mid < best && th > 0 && th < Math.PI) { best = mid; centre = it; }
          if (node === liftNode) return;
          var edge = scroll ? Math.min(1, Math.max(0, Math.min(th, Math.PI - th) / (step * 0.85))) : 1;
          place(node, cx - ring.r * Math.cos(th), cy - ring.r * Math.sin(th), 1, edge);
        });
      });
      Object.keys(nodes).forEach(function (k) {
        if (!keep[k] && nodes[k] !== liftNode) {
          var gone = nodes[k]; delete nodes[k];
          if (animateDiff) {
            gone.classList.add("is-leaving"); gone.style.pointerEvents = "none";
            setTimeout(function () { if (gone.parentNode) gone.remove(); }, 260);
          } else { gone.remove(); }
        }
      });
      lastCentre = centre;
      if (label.isConnected) label.textContent = hovered ? hovered.name : centre ? centre.name : "";
      var slot = Math.round(spin);
      if (lastSlot !== null && slot !== lastSlot && c.haptics && navigator.vibrate) try { navigator.vibrate(4); } catch (e) {}
      lastSlot = slot;
    }
    dialUpdateFn = function (nextApps) {
      if (!root.isConnected || root !== dialRoot) return;
      var prevKeys = base.concat(list).map(function (it) { return it.key + ":" + it.name; }).join("|");
      all = dialEverything(nextApps || []);
      base = all.filter(function (it) { return it.base && !it.hidden; });
      list = all.filter(function (it) { return !it.base && !it.hidden; });
      var nextKeys = base.concat(list).map(function (it) { return it.key + ":" + it.name; }).join("|");
      if (nextKeys === prevKeys) return;
      root.classList.add("is-reflowing");
      build(); frame(); placeLabel(); paint(true);
      setTimeout(function () { if (root.isConnected) root.classList.remove("is-reflowing"); }, 340);
    };
    // turning: the ring eases towards a target (scroll wheel, keys) or follows the finger, coasts after a flick,
    // and always comes to rest with an app in each place; it stops at the first and the last app
    function animate() {
      cancelAnimationFrame(anim);
      var t0 = performance.now();
      (function tick() {
        var t = performance.now(), dt = Math.max(0, Math.min(48, t - t0)); t0 = t;
        if (Math.abs(vel) > 0.0004) {
          target = spin + vel * dt; vel *= Math.pow(0.992, dt);
          if (target < 0 || target > maxSpin) vel *= 0.6;
        } else { vel = 0; }
        if (!vel) target = Math.max(0, Math.min(maxSpin, Math.round(target)));
        var diff = target - spin;
        if (!vel && Math.abs(diff) < 0.002) { spin = target; paint(); return; }
        spin += vel ? (target - spin) : diff * Math.min(1, dt / 110);
        paint(); anim = requestAnimationFrame(tick);
      })();
    }
    function turn(by) { if (!maxSpin) return; vel = 0; target = Math.max(0, Math.min(maxSpin, Math.round(target) + by)); animate(); }
    function reorder(from, to) {          // moves one item to another's place; the dock's buttons stay among themselves
      if (!from || !to || from.key === to.key || from.base !== to.base) return;
      var order = all.slice(), i = order.indexOf(from), j = order.indexOf(to);
      order.splice(i, 1); order.splice(j, 0, from);
      dialSetOrder(order);
      all = order;
      base = all.filter(function (it) { return it.base && !it.hidden; }); list = all.filter(function (it) { return !it.base && !it.hidden; });
      build(); frame(); placeLabel(); paint();
      save().catch(function () {});
    }
    function menu(node) {                 // hold and let go: the app's own menu (Umbrel's), or Studio's
      popClose();
      var it = node._it, b = node.getBoundingClientRect(), x = b.left + b.width / 2;
      var acts = [];
      if (!it.base) {
        // Umbrel's own menu for the app (open, settings, restart, uninstall...), opened at the icon; hiding it
        // from the dial is in Customizations > Dock and app dial
        var hb = homeButton(it.id);
        if (hb) { setTimeout(function () { hb.dispatchEvent(new MouseEvent("contextmenu", { bubbles: true, cancelable: true, clientX: x, clientY: b.bottom + 4, button: 2 })); }, 0); return; }
      }
      acts.push(["Open", function () { dialLaunch(it); }]);
      if (!(it.base && it.id === "settings")) acts.push(["Hide from the dial", function () {
        var L = config.layout, arr = it.base ? L.hiddenDock : L.hiddenApps;
        if (arr.indexOf(it.id) < 0) arr.push(it.id);
        applyLayout(); save().catch(function () {}); dialClose(); setTimeout(dialOpen, 200);
      }]);
      dialPop = el("div", { class: "studio-dial-pop" }, acts.map(function (a) {
        return el("button", { type: "button", text: a[0], onclick: function (e) { e.stopPropagation(); popClose(); a[1](); } });
      }));
      document.body.appendChild(dialPop);
      var pw = dialPop.offsetWidth;
      dialPop.style.left = Math.round(Math.max(8, Math.min(innerWidth - pw - 8, x - pw / 2))) + "px";
      dialPop.style.bottom = Math.round(innerHeight - b.top + 6) + "px";
    }
    // pointer: a quick tap opens; a drag (before the hold) turns the outer ring; holding lifts the icon: move it
    // to put it somewhere else, or let go without moving for its menu
    var drag = null, liftNode = null, ghost = null, HOLD = 450;
    function angle(e) { var bb = root.getBoundingClientRect(); return Math.atan2(bb.top + cy - e.clientY, e.clientX - (bb.left + cx)); }     // cy: R from the top
    root.addEventListener("pointerdown", function (e) {
      if (e.button !== undefined && e.button !== 0) return;
      popClose();
      cancelAnimationFrame(anim); vel = 0; target = spin;
      var n = e.target.closest(".studio-dial-app");
      drag = { a: angle(e), x: e.clientX, y: e.clientY, moved: 0, t: performance.now(), node: n, mode: "press" };
      if (n) drag.hold = setTimeout(function () {
        if (!drag || drag.mode !== "press") return;
        drag.mode = "lift"; liftNode = n; n.classList.add("is-lifted");
        if (c.haptics && navigator.vibrate) try { navigator.vibrate(12); } catch (er) {}
      }, HOLD);
      try { root.setPointerCapture(e.pointerId); } catch (er) {}
    });
    root.addEventListener("pointermove", function (e) {
      if (!drag) return;
      var dist = Math.hypot(e.clientX - drag.x, e.clientY - drag.y);
      drag.moved = Math.max(drag.moved, dist);
      if (drag.mode === "press" && dist > 8) { clearTimeout(drag.hold); drag.mode = "turn"; drag.a = angle(e); drag.t = performance.now(); }
      if (drag.mode === "turn") {
        var a = angle(e), da = a - drag.a;
        if (da > Math.PI) da -= 2 * Math.PI; else if (da < -Math.PI) da += 2 * Math.PI;
        var t = performance.now();
        if (maxSpin) {
          var by = -da / (Math.PI / scrollRing.n);             // the ring follows the finger round
          var over = spin < 0 || spin > maxSpin;                // past the ends it gives, but less
          spin += over ? by * 0.35 : by; target = spin;
          vel = vel * 0.6 + (by / Math.max(8, t - drag.t)) * 0.4;
          paint();
        }
        drag.a = a; drag.t = t;
      } else if (drag.mode === "lift" && dist > 6) {
        drag.mode = "move";
        ghost = el("div", { class: "studio-dial-ghost" }, [el("img", { alt: "", src: liftNode.firstChild.src })]);
        ghost.style.width = ghost.style.height = s + "px";
        document.body.appendChild(ghost);
        liftNode.classList.add("is-moving");
      }
      if (drag.mode === "move") {
        ghost.style.transform = "translate(" + (e.clientX - s / 2) + "px," + (e.clientY - s / 2) + "px) scale(1.15)";
        var over2 = dialNear(e, liftNode);
        layer.querySelectorAll(".is-target").forEach(function (x) { if (x !== over2) x.classList.remove("is-target"); });
        if (over2) over2.classList.add("is-target");
      }
    });
    function dialNear(e, not) {
      var best = null, bd = s * 0.9;
      layer.querySelectorAll(".studio-dial-app").forEach(function (n) {
        if (n === not || n._it.base !== not._it.base || n.style.pointerEvents === "none") return;
        var r = n.getBoundingClientRect(), dd = Math.hypot(e.clientX - (r.left + r.width / 2), e.clientY - (r.top + r.height / 2));
        if (dd < bd) { bd = dd; best = n; }
      });
      return best;
    }
    function up(e) {
      if (!drag) return;
      var d0 = drag; drag = null; clearTimeout(d0.hold);
      var lifted = liftNode;
      if (d0.mode === "press") { if (d0.node) dialLaunch(d0.node._it); return; }
      if (d0.mode === "lift") { lifted.classList.remove("is-lifted"); liftNode = null; menu(lifted); paint(); return; }
      if (d0.mode === "move") {
        var over = e && e.type === "pointerup" ? dialNear(e, lifted) : null;
        if (ghost) { ghost.remove(); ghost = null; }
        lifted.classList.remove("is-lifted", "is-moving"); liftNode = null;
        layer.querySelectorAll(".is-target").forEach(function (x) { x.classList.remove("is-target"); });
        if (over) reorder(lifted._it, over._it); else paint();
        return;
      }
      if (performance.now() - d0.t > 80) vel = 0;
      animate();
    }
    root.addEventListener("pointerup", up);
    root.addEventListener("pointercancel", up);
    root.addEventListener("contextmenu", function (e) { e.preventDefault(); var n = e.target.closest(".studio-dial-app"); if (n) menu(n); });
    var wheelAcc = 0;
    root.addEventListener("wheel", function (e) {      // each notch eases one app along (fast scrolling: several)
      e.preventDefault();
      wheelAcc += Math.abs(e.deltaY) > Math.abs(e.deltaX) ? e.deltaY : e.deltaX;
      var steps = wheelAcc > 0 ? Math.floor(wheelAcc / 60) : Math.ceil(wheelAcc / 60);
      if (steps) { wheelAcc -= steps * 60; turn(steps); }
    }, { passive: false });
    dialKeyFn = function (e) {
      if (!dialRoot) return;
      if (e.key === "Escape") { e.preventDefault(); dialClose(); }
      else if (e.key === "ArrowRight" || e.key === "ArrowDown") { e.preventDefault(); turn(1); }
      else if (e.key === "ArrowLeft" || e.key === "ArrowUp") { e.preventDefault(); turn(-1); }
    };
    document.addEventListener("keydown", dialKey, true);
    paint();
  }

  // rotation: when the next picture is due, download it first, then swap, so there is no blank moment
  var lastShown = null;
  setInterval(function () {
    if (!rotating()) { lastShown = null; return; }
    var im = shownImage();
    if (!im || im.url === lastShown) return;
    if (lastShown === null) { lastShown = im.url; return; }
    var pre = new Image();
    pre.onload = pre.onerror = function () {
      lastShown = im.url; applyAll();
      if (panel && activeTab === tabOf("wallpapers")) openStudio();
    };
    srcDesc.set.call(pre, fitOf(im.url));
  }, 5000);
  var lastSched = (scheduledTheme() || {}).id;
  setInterval(function () {
    var now = (scheduledTheme() || {}).id;
    if (now === lastSched) return;
    lastSched = now; applyAll();
    if (panel) openStudio();
  }, 30000);
  var pending = false;
  function schedule() { if (pending) return; pending = true; requestAnimationFrame(function () { pending = false; applyAll(); }); }
  var WATCH = "img,picture,source,.settings-list-row";
  function settingsPending() { return location.pathname.indexOf("/settings") === 0 && !!document.querySelector(".settings-list-row") && (document.querySelectorAll("[data-studio-row]").length < NATIVE_ROWS.length || !!document.querySelector('[data-studio-at="fallback"]') || rowsMoved()); }
  function rowsMoved() {
    return [].some.call(document.querySelectorAll('[data-studio-at="native"]'), function (row) {
      var p = row.previousElementSibling, spec = nativeRow(row.getAttribute("data-studio-row"));
      return !p || !spec || (textSpans(p)[0] && firstText(textSpans(p)[0]) !== spec.after && textSpans(p)[0].textContent.trim() !== spec.after);
    });
  }
  setInterval(function () { markRoute(); if (settingsPending()) decorateSettings(); if (location.pathname.indexOf("/settings") === 0) embedAI(); }, 1500);
  document.addEventListener("click", function () { if (location.pathname.indexOf("/settings") === 0) { setTimeout(embedAI, 350); setTimeout(embedAI, 900); } }, true);
  // safe mode: the full Studio window, whatever Umbrel's Settings look like after an update
  function safeMode() { if (location.hash === "#harrbor-safe") { openStudio(undefined, null); try { history.replaceState(history.state, "", location.pathname + location.search); } catch (e) {} } }
  window.addEventListener("hashchange", safeMode); setTimeout(safeMode, 300);
  setInterval(function () { if (document.visibilityState === "visible") refreshAppLinks(true).catch(function () {}); }, 600000);
  // and straight away, and whenever the dashboard comes back to the front (phones keep old tabs for days)
  refreshAppLinks().catch(function () {});
  document.addEventListener("visibilitychange", function () { if (document.visibilityState === "visible") refreshAppLinks().catch(function () {}); });
  window.addEventListener("popstate", markRoute);
  // kit 2.16.6: back on the home screen (closing Settings and the like), the dial button is there at once: Studio
  // follows Umbrel's page changes as they happen and fills in the dock the moment Umbrel draws it, before the browser
  // paints, instead of on its once-a-second check
  ["pushState", "replaceState"].forEach(function (k) {
    var orig = history[k];
    if (typeof orig !== "function") return;
    history[k] = function () { var r = orig.apply(this, arguments); try { dialSync(); } catch (e) {} return r; };
  });
  window.addEventListener("popstate", function () { try { dialSync(); } catch (e) {} });
  function start() {
    new MutationObserver(function (muts) {
      var need = false, settingsNow = false;
      if (DIAL_LINE && dialHome() && (!dialBtn || !dialBtn.isConnected) && dialDock()) try { dialSync(); } catch (e) {}
      for (var i = 0; i < muts.length; i++) {
        var m = muts[i];
        if (m.type !== "attributes") {
          // new parts of the page: swap their pictures right now, before the browser draws (and downloads) them
          for (var j = 0; j < m.addedNodes.length; j++) {
            var n = m.addedNodes[j];
            if (n.nodeType !== 1) continue;
            if (n.hasAttribute("style")) fixStyle(n);
            if (n.getAttribute("role") === "menu" || (n.querySelector && n.querySelector('[role="menu"]'))) backupsMenu(n.getAttribute("role") === "menu" ? n : n.querySelector('[role="menu"]'));
            if (!settingsNow && ((n.matches && n.matches(".settings-list-row")) || (n.querySelector && n.querySelector(".settings-list-row")))) settingsNow = true;
            var inner = n.querySelectorAll('[style*="url("]');
            for (var q = 0; q < inner.length; q++) fixStyle(inner[q]);
            // only pictures and settings rows need Studio's attention; text and other updates are skipped
            if (!need && (n.matches(WATCH) || n.querySelector(WATCH)) && !n.closest(".studio-overlay")) need = true;
          }
        }
        else if (m.attributeName === "style") fixStyle(m.target);
        else need = true;
      }
      // on Settings, decorate immediately before first paint to avoid row pop-in
      if (settingsNow && location.pathname.indexOf("/settings") === 0) { try { decorateSettings(); } catch (e) {} }
      if (!need && settingsPending()) need = true;
      if (need) schedule();
    }).observe(document.documentElement, { childList: true, subtree: true, attributes: true, attributeFilter: ["style", "src"] });
    applyAll();
    syncOfflinePill();
    swRegister();
    checkFrames();
    wmFromAddress();
    startTitleBar();
    setTimeout(function () { if (studioOnline) dialRevalidate(); }, 800);
    // refresh settings from the server (another device may have changed them)
    var editsAtStart = localEdits;
    fetch(API + "/config", { cache: "no-store" }).then(function (r) { return r.ok ? r.json() : null; }).then(function (c) {
      if (!c) return;
      if (localEdits !== editsAtStart) { setTimeout(backfillSmall, 4000); refreshAppLinks().catch(function () {}); return; }
      var fresh = normalize(c);
      if (JSON.stringify(fresh) !== JSON.stringify(config)) { config = fresh; cacheConfig(); applyAll(); }
      setTimeout(backfillSmall, 4000);
      refreshAppLinks().catch(function () {});
    }).catch(function () {}).then(hbReady);
    // kit 2.18.5: settings changed on another device reach this one without a reload. A page kept open for hours
    // (the Android app keeps running in the background) used to keep the look it started with: a wallpaper picked
    // in the browser never showed in the app. Now Studio asks again whenever the page comes back into view, and
    // every 2 minutes while it is in view.
    var syncAt = Date.now();
    function syncConfig() {
      if (document.hidden || Date.now() - syncAt < 15000) return;
      syncAt = Date.now();
      var edits = localEdits;
      fetch(API + "/config", { cache: "no-store" }).then(function (r) { return r.ok ? r.json() : null; }).then(function (c) {
        if (!c || localEdits !== edits || panel) return;      // not while Studio is open here (you may be editing)
        var fresh = normalize(c);
        if (JSON.stringify(fresh) === JSON.stringify(config)) return;
        config = fresh; cacheConfig(); applyAll();
      }).catch(function () {});
    }
    document.addEventListener("visibilitychange", function () { if (!document.hidden) syncConfig(); });
    window.addEventListener("focus", function () { if (!studioSyntheticFocus) syncConfig(); });
    window.addEventListener("online", syncConfig);
    setInterval(syncConfig, 120000);
  }
  // kit 2.18.8: the opening now always lasts 3 seconds, so nothing waits for the wallpaper any more
  function hbReady() {}
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", start); else start();
  (function () { var p = speedPlan(); if (p && Date.now() - p.at < 600000) speedRound(p); else if (p) speedSave(null); })();   // kit 2.33
  if (IN_HARRBOR) { setTimeout(speedCheckAsk, 4000); setInterval(speedCheckAsk, 30000); }

  window.UmbrelStudio = { version: VERSION, mcpFix: mcpFix, unstickPage: unstickPage, open: openStudio, openRow: openNative, rows: NATIVE_ROWS, close: closeStudio,
    dialOpen: dialOpen, dialClose: dialClose, setOnline: setStudioOnline, animateGreeting: animateGreetingName, speedTables: speedTables, SPEED_ROWS: SPEED_ROWS,
    get config() { return clone(config); }, netReport: ndReport,
    openWindow: function (id, url) { return wmOpen({ id: id, url: url }); }, closeWindow: wmClose, homeWindow: wmHomeClick, get wmState() { return { open: wmRoot ? !wmRoot.hidden : false, count: wins.length }; } };
})();

/* @harrbor-escape-back (kit 2.18.22): in Harrbor for Windows, Escape goes back one step, like Android's back button.
   Only when Escape has nothing else to do: no dialog, menu, Studio panel or dial open, no full screen, not typing in
   a box, and the page did not use the key itself (a connected noVNC view, a game). Nothing to go back to: nothing
   happens. The app router puts this same block into every app page (it reads it from here, between the markers). */
(function () {
  if (window.__hbEscBack || !/Harrbor\//.test(navigator.userAgent) || /Android/i.test(navigator.userAgent)) return;
  window.__hbEscBack = 1;
  var OPEN = '[role="dialog"],[role="alertdialog"],[role="menu"],[role="listbox"],[aria-modal="true"],dialog[open],' +
             '[data-radix-popper-content-wrapper],.studio-panel';
  var TEXT = /^(text|search|email|url|tel|password|number|date|datetime-local|month|week|time)$/i;
  var busy = false;
  function typing(n) {
    if (!n) return false;
    if (n.isContentEditable) return true;
    var t = (n.tagName || "").toLowerCase();
    return t === "textarea" || t === "select" || (t === "input" && TEXT.test(n.type || "text"));
  }
  function shown(n) { return n.getClientRects().length > 0; }
  // first look (before the page): was there anything for Escape to close?
  window.addEventListener("keydown", function (e) {
    if (e.key !== "Escape") return;
    busy = !!(document.fullscreenElement || typing(document.activeElement) ||
              Array.prototype.some.call(document.querySelectorAll(OPEN), shown));
  }, true);
  // last look (after the page): nothing was open and the page left the key alone
  window.addEventListener("keydown", function (e) {
    if (e.key !== "Escape" || busy || e.defaultPrevented || e.repeat || e.altKey || e.ctrlKey || e.metaKey || e.shiftKey) return;
    if (history.length > 1) { e.preventDefault(); history.back(); }
  });
})();
/* @end-harrbor-escape-back */

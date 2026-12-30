// Compare: a button in Immich's own viewer for pictures that are in a stack.
// Added by Harrbor when Immich starts (add.sh). Immich's files are not replaced, so
// updates come as usual. If a new version moves its buttons, this one stays away.
(function () {
  'use strict';
  if (window.__harrborCompare) return;
  window.__harrborCompare = true;

  var BAR = '[data-testid="asset-viewer-navbar-actions"]';
  var ID = /\/photos\/([0-9a-f]{8}-[0-9a-f-]{27})/;
  // Material Design Icons, which Immich uses too.
  var ICON = {
    compare: 'M19,3H14V5H19V18L14,12V21H19A2,2 0 0,0 21,19V5C21,3.89 20.1,3 19,3M10,18H5L10,12M10,3H5C3.89,3 3,3.89 3,5V19A2,2 0 0,0 5,21H10V23H12V1H10V3Z',
    beside: 'M3,5H11V19H3V5M5,7V17H9V7H5M13,5H21V19H13V5M15,7V17H19V7H15Z',
    one: 'M19,19H5V5H19M19,3H5A2,2 0 0,0 3,5V19A2,2 0 0,0 5,21H19A2,2 0 0,0 21,19V5A2,2 0 0,0 19,3Z',
    back: 'M20,11V13H8L13.5,18.5L12.08,19.92L4.16,12L12.08,4.08L13.5,5.5L8,11H20Z',
    swap: 'M21,9L17,5V8H10V10H17V13M7,11L3,15L7,19V16H14V14H7V11Z',
    fit: 'M17 4H20C21.1 4 22 4.9 22 6V8H20V6H17V4M4 8V6H7V4H4C2.9 4 2 4.9 2 6V8H4M20 16V18H17V20H20C21.1 20 22 19.1 22 18V16H20M7 18H4V16H2V18C2 19.1 2.9 20 4 20H7V18M16 10V14H8V10H16M18 8H6V16H18V8Z'
  };
  var CSS =
    '.hc{position:fixed;inset:0;z-index:10000;background:#000;color:#fff;display:flex;flex-direction:column;font:inherit;user-select:none;-webkit-user-select:none}' +
    '.hc button{color:inherit;background:none;border:0;cursor:pointer;font:inherit}' +
    '.hc-bar{height:64px;flex:none;display:flex;align-items:center;gap:8px;padding:0 12px}' +
    '.hc-title{font-size:16px;margin-inline-end:auto;padding-inline-start:4px}' +
    '.hc-icon{width:40px;height:40px;border-radius:9999px;display:inline-flex;align-items:center;justify-content:center;flex:none}' +
    '.hc-icon svg{width:24px;height:24px;fill:currentColor}' +
    '@media (hover:hover){.hc-icon:hover{background:rgba(255,255,255,.12)}}' +
    '.hc-icon[aria-pressed=true]{background:rgba(255,255,255,.2)}' +
    '.hc button:focus-visible{outline:2px solid #fff;outline-offset:-2px}' +
    '.hc-view{position:relative;flex:1;min-height:0;overflow:hidden;touch-action:none;cursor:grab}' +
    '.hc-pane{position:absolute;top:0;bottom:0;overflow:hidden}' +
    '.hc-pane img{position:absolute;left:0;top:0;transform-origin:0 0;max-width:none;object-fit:contain;pointer-events:none}' +
    '.hc-label{position:absolute;top:12px;max-width:calc(50% - 40px);padding:6px 12px;border-radius:8px;background:rgba(24,24,24,.8);font-size:13px;line-height:1.35;pointer-events:none}' +
    '.hc-label b{display:block;font-weight:500;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}' +
    '.hc-label span{opacity:.75}' +
    '.hc-line{position:absolute;top:0;bottom:0;width:44px;margin-left:-22px;cursor:ew-resize;touch-action:none}' +
    '.hc-line:before{content:"";position:absolute;left:21px;top:0;bottom:0;width:2px;background:#fff;box-shadow:0 0 4px rgba(0,0,0,.6)}' +
    '.hc-line:after{content:"";position:absolute;left:8px;top:50%;width:28px;height:28px;margin-top:-14px;border-radius:50%;background:#fff;box-shadow:0 1px 6px rgba(0,0,0,.5)}' +
    '.hc-strip{flex:none;display:flex;align-items:center;gap:10px;padding:10px 12px;overflow-x:auto;background:#111}' +
    '.hc-side{padding:8px 14px!important;border-radius:9999px;flex:none;font-size:14px}' +
    '.hc-side[aria-pressed=true]{background:#fff!important;color:#000!important}' +
    '.hc-pic{position:relative;flex:none;width:64px;height:64px;padding:0!important;border-radius:8px;overflow:hidden}' +
    '.hc-pic img{width:100%;height:100%;object-fit:contain;background:#222}' +
    '.hc-pic i{position:absolute;left:4px;top:4px;display:flex;gap:3px;font-style:normal;font-size:11px;font-weight:600}' +
    '.hc-pic u{text-decoration:none;background:#fff;color:#000;border-radius:4px;padding:0 5px}' +
    '.hc [hidden]{display:none!important}' +
    '@media (max-width:600px){.hc-bar{height:56px;gap:2px;padding:0 6px}.hc-label{font-size:12px;top:8px}}';

  function el(tag, attrs, kids) {
    var e = document.createElement(tag);
    Object.keys(attrs || {}).forEach(function (k) {
      if (k === 'text') e.textContent = attrs[k];
      else if (k === 'on') e.addEventListener('click', attrs[k]);
      else e.setAttribute(k, attrs[k]);
    });
    (kids || []).forEach(function (c) { e.appendChild(c); });
    return e;
  }
  function svg(path) {
    var s = document.createElementNS('http://www.w3.org/2000/svg', 'svg'), p = document.createElementNS('http://www.w3.org/2000/svg', 'path');
    s.setAttribute('viewBox', '0 0 24 24'); s.setAttribute('aria-hidden', 'true'); p.setAttribute('d', path); s.appendChild(p);
    return s;
  }
  function icon(name, title, on) {
    return el('button', { type: 'button', class: 'hc-icon', title: title, 'aria-label': title, on: on }, [svg(ICON[name])]);
  }
  function get(path) {
    return fetch('/api' + path, { credentials: 'same-origin', headers: { Accept: 'application/json' } }).then(function (r) {
      if (!r.ok) throw new Error(r.status);
      return r.json();
    });
  }
  // As Immich does for its own zoom: the original where a browser can show it.
  function original(p) {
    return /^image\/(png|jpe?g|webp|avif|gif)$/.test(p.originalMimeType || '') ? '/api/assets/' + p.id + '/original' : picture(p.id, 'fullsize');
  }
  function picture(id, size) { return '/api/assets/' + id + '/thumbnail?size=' + size; }

  // -- the button
  var known = {}, asked = {}, shown = null, off = false;
  // Switched off in Harrbor, under Settings > Apps.
  function ask() {
    fetch('/harrbor-features.json', { cache: 'no-store' }).then(function (r) { return r.json(); }).then(function (f) {
      off = Array.isArray(f.off) && f.off.indexOf('compare') >= 0;
    }).catch(function () {});
  }
  ask();
  document.addEventListener('visibilitychange', function () { if (document.visibilityState === 'visible') ask(); });
  function stackOf(id) {
    if (id in known || asked[id]) return known[id];
    asked[id] = true;
    get('/assets/' + id).then(function (a) {
      return a.stack && a.stack.assetCount > 1 ? get('/stacks/' + a.stack.id) : null;
    }).then(function (s) {
      var pics = s ? s.assets.filter(function (a) { return a.type === 'IMAGE' && !a.isTrashed; }) : [];
      known[id] = pics.length > 1 ? { primary: s.primaryAssetId, pics: pics } : null;
    }).catch(function () { known[id] = null; }).then(function () {
      asked[id] = false;
      // Stacks change. The next visit asks again.
      setTimeout(function () { delete known[id]; }, 60000);
      look();
    });
    return undefined;
  }
  function look() {
    var m = !off && ID.exec(location.pathname), bar = m && document.querySelector(BAR), old = document.getElementById('harrbor-compare');
    if (!bar) { if (old) old.remove(); return; }
    var stack = stackOf(m[1]);
    // Not known yet: what is there stays, so nothing jumps.
    if (stack === undefined) return;
    shown = stack && { id: m[1], stack: stack };
    if (!stack) { if (old) old.remove(); return; }
    if (old && bar.contains(old)) return;
    if (old) old.remove();
    // Looks like the button beside it, whatever Immich's buttons look like now.
    var like = Array.prototype.filter.call(bar.querySelectorAll('button'), function (b) { return b.querySelector('svg'); })[0];
    if (!like) return;
    var button = like.cloneNode(false);
    Array.prototype.slice.call(button.attributes).forEach(function (a) { if (a.name !== 'class') button.removeAttribute(a.name); });
    button.id = 'harrbor-compare';
    button.type = 'button';
    button.title = 'Compare'; button.setAttribute('aria-label', 'Compare');
    var s = like.querySelector('svg').cloneNode(false);
    ['id', 'aria-labelledby', 'aria-label'].forEach(function (n) { s.removeAttribute(n); });
    s.setAttribute('viewBox', '0 0 24 24');
    var p = svg(ICON.compare).firstChild;
    var theirs = like.querySelector('svg path');
    if (theirs && theirs.getAttribute('fill')) p.setAttribute('fill', theirs.getAttribute('fill')); else p.setAttribute('fill', 'currentColor');
    s.appendChild(p); button.appendChild(s);
    button.addEventListener('click', function (e) { e.stopPropagation(); if (shown) open(shown.stack, shown.id); });
    // After the buttons Immich always has, before its menu.
    var holder = like; while (holder.parentNode !== bar) holder = holder.parentNode;
    bar.insertBefore(button, holder);
  }
  setInterval(look, 400);

  // -- the page
  function open(stack, current) {
    if (document.querySelector('.hc')) return;
    if (!document.getElementById('hc-css')) document.head.appendChild(el('style', { id: 'hc-css', text: CSS }));
    var pics = stack.pics, byId = {};
    pics.forEach(function (p) { byId[p.id] = p; });
    // The finished picture lies on top of the stack. It goes on the right, the one
    // you were looking at, or the first other one, on the left.
    var b = byId[stack.primary] ? stack.primary : pics[0].id;
    var a = current !== b && byId[current] ? current : pics.filter(function (p) { return p.id !== b; })[0].id;
    var on = { a: a, b: b }, side = 'a', mode = 'slide', split = 0.5, single = 'b';
    var zoom = 1, x = 0, y = 0, base = { w: 1, h: 1, W: 1, H: 1 }, ended = false;
    var eager = matchMedia('(pointer:fine)').matches;

    var view = el('div', { class: 'hc-view' }), panes = {}, labels = {};
    ['a', 'b'].forEach(function (s) {
      panes[s] = el('div', { class: 'hc-pane', 'data-side': s }, [el('img', { alt: '', draggable: 'false' })]);
      labels[s] = el('div', { class: 'hc-label', 'data-label': s });
      view.appendChild(panes[s]);
    });
    var line = el('div', { class: 'hc-line', role: 'slider', tabindex: '0', 'aria-label': 'Compare', 'aria-valuemin': '0', 'aria-valuemax': '100' });
    view.appendChild(line); view.appendChild(labels.a); view.appendChild(labels.b);

    var modes = {
      beside: icon('beside', 'Side by side', function () { setMode('beside'); }),
      slide: icon('compare', 'Slider', function () { setMode('slide'); }),
      one: icon('one', 'One at a time', function () { if (mode === 'one') { single = single === 'a' ? 'b' : 'a'; place(); } else setMode('one'); })
    };
    var bar = el('div', { class: 'hc-bar' }, [
      icon('back', 'Go back', close), el('div', { class: 'hc-title', text: 'Compare' }),
      modes.beside, modes.slide, modes.one,
      icon('swap', 'Swap left and right', function () { on = { a: on.b, b: on.a }; fill(); }),
      icon('fit', 'Fit to screen', reset)
    ]);
    var strip = el('div', { class: 'hc-strip' }), sides = {}, thumbs = {};
    ['a', 'b'].forEach(function (s) {
      sides[s] = el('button', { type: 'button', class: 'hc-side', text: s === 'a' ? 'Left' : 'Right', on: function () { side = s; marks(); } });
      strip.appendChild(sides[s]);
    });
    pics.forEach(function (p) {
      thumbs[p.id] = el('button', { type: 'button', class: 'hc-pic', title: p.originalFileName, 'aria-label': p.originalFileName, on: function () {
        // The other side's picture: they change places.
        var other = side === 'a' ? 'b' : 'a';
        if (on[other] === p.id) on[other] = on[side];
        on[side] = p.id;
        side = other;
        fill();
      } }, [el('img', { alt: '', src: picture(p.id, 'thumbnail'), loading: 'lazy' }), el('i')]);
      strip.appendChild(thumbs[p.id]);
    });
    strip.hidden = pics.length < 3;
    var root = el('div', { class: 'hc dark', role: 'dialog', 'aria-modal': 'true', 'aria-label': 'Compare' }, [bar, view, strip]);

    function marks() {
      ['a', 'b'].forEach(function (s) { sides[s].setAttribute('aria-pressed', side === s); });
      pics.forEach(function (p) {
        var i = thumbs[p.id].querySelector('i'); i.textContent = '';
        if (on.a === p.id) i.appendChild(el('u', { text: 'Left' }));
        if (on.b === p.id) i.appendChild(el('u', { text: 'Right' }));
      });
    }
    function size(p) {
      var e = p.exifInfo || {}, w = p.width || e.exifImageWidth, h = p.height || e.exifImageHeight, mb = e.fileSizeInByte;
      return (w && h ? w + ' × ' + h : '') + (mb ? (w ? ', ' : '') + (mb / 1048576).toFixed(1) + ' MB' : '');
    }
    var full = {};
    function sharpen(s) {
      var id = on[s], img = panes[s].firstChild;
      if (full[id] === 'ready') { if (img.getAttribute('src') !== original(byId[id])) img.src = original(byId[id]); return; }
      if (full[id]) return;
      full[id] = 'coming';
      var big = new Image();
      big.onload = function () {
        full[id] = 'ready';
        ['a', 'b'].forEach(function (t) { if (!ended && on[t] === id) panes[t].firstChild.src = original(byId[id]); });
      };
      big.onerror = function () { full[id] = 'none'; };       // the preview stays
      big.src = original(byId[id]);
    }
    function fill() {
      ['a', 'b'].forEach(function (s) {
        var p = byId[on[s]], img = panes[s].firstChild;
        img.onload = place;
        img.src = full[p.id] === 'ready' ? original(p) : picture(p.id, 'preview');
        labels[s].textContent = '';
        labels[s].appendChild(el('b', { text: p.originalFileName }));
        labels[s].appendChild(el('span', { text: size(p) }));
        if (eager || zoom > 1.2) sharpen(s);
      });
      marks(); place();
    }
    function setMode(m) { mode = m; zoom = 1; x = y = 0; place(); }
    function reset() { zoom = 1; x = y = 0; split = 0.5; place(); }
    function place() {
      if (ended) return;
      var W = view.clientWidth, H = view.clientHeight, two = mode === 'beside', w = two ? W / 2 : W;
      // Both get the frame of the right one, so the same spot is at the same place.
      var img = panes.b.firstChild, nw = img.naturalWidth || 1, nh = img.naturalHeight || 1, fit = Math.min(w / nw, H / nh);
      base = { w: nw * fit, h: nh * fit, W: w, H: H };
      // Never pulled out of sight.
      var bw = base.w * zoom, bh = base.h * zoom;
      x = bw <= w ? (w - bw) / 2 : Math.min(0, Math.max(w - bw, x));
      y = bh <= H ? (H - bh) / 2 : Math.min(0, Math.max(H - bh, y));
      ['a', 'b'].forEach(function (s) {
        var pane = panes[s], i = pane.firstChild;
        pane.style.left = two && s === 'b' ? w + 'px' : '0'; pane.style.width = w + 'px';
        i.style.width = base.w + 'px'; i.style.height = base.h + 'px';
        i.style.transform = 'translate(' + x + 'px,' + y + 'px) scale(' + zoom + ')';
        pane.style.clipPath = mode !== 'slide' ? '' : s === 'a' ? 'inset(0 ' + (1 - split) * 100 + '% 0 0)' : 'inset(0 0 0 ' + split * 100 + '%)';
        pane.hidden = labels[s].hidden = mode === 'one' && single !== s;
        labels[s].style.left = s === 'a' || mode === 'one' ? '12px' : two ? w + 12 + 'px' : 'auto';
        labels[s].style.right = s === 'b' && mode === 'slide' ? '12px' : 'auto';
        modes.beside.setAttribute('aria-pressed', two); modes.slide.setAttribute('aria-pressed', mode === 'slide'); modes.one.setAttribute('aria-pressed', mode === 'one');
      });
      line.hidden = mode !== 'slide';
      line.style.left = split * 100 + '%';
      line.setAttribute('aria-valuenow', Math.round(split * 100));
      if (zoom > 1.2) { sharpen('a'); sharpen('b'); }
    }
    function zoomAt(px, py, by) {
      var next = Math.min(40, Math.max(1, zoom * by)); by = next / zoom;
      x = px - (px - x) * by; y = py - (py - y) * by; zoom = next; place();
    }
    // Where a finger or the mouse is, inside the pane it is over.
    function spot(e) {
      var r = view.getBoundingClientRect(), px = e.clientX - r.left;
      return { x: mode === 'beside' && px > base.W ? px - base.W : px, y: e.clientY - r.top, all: px };
    }
    var down = {}, sliding = false, moved = 0, pinch = 0;
    function points() { return Object.keys(down).map(function (k) { return down[k]; }); }
    view.addEventListener('pointerdown', function (e) {
      if (e.button) return;
      view.setPointerCapture(e.pointerId);
      down[e.pointerId] = spot(e); moved = 0;
      var n = points().length;
      if (n === 1) {
        sliding = mode === 'slide' && (zoom === 1 || e.target === line);
        if (sliding && e.target !== line) { split = Math.min(1, Math.max(0, down[e.pointerId].all / view.clientWidth)); place(); }
      } else { sliding = false; pinch = 0; }
    });
    view.addEventListener('pointermove', function (e) {
      var was = down[e.pointerId]; if (!was) return;
      var at = spot(e); down[e.pointerId] = at; moved += Math.abs(at.all - was.all) + Math.abs(at.y - was.y);
      var p = points();
      if (p.length === 2) {
        var d = Math.hypot(p[0].x - p[1].x, p[0].y - p[1].y), mx = (p[0].x + p[1].x) / 2, my = (p[0].y + p[1].y) / 2;
        x += (at.all - was.all) / 2; y += (at.y - was.y) / 2;
        if (pinch) zoomAt(mx, my, d / pinch); else place();
        pinch = d;
      } else if (sliding) { split = Math.min(1, Math.max(0, at.all / view.clientWidth)); place(); }
      else { x += at.all - was.all; y += at.y - was.y; place(); }
    });
    function up(e) {
      if (!down[e.pointerId]) return;
      delete down[e.pointerId]; pinch = 0; sliding = false;
      if (e.type === 'pointerup' && mode === 'one' && moved < 6 && !points().length) { single = single === 'a' ? 'b' : 'a'; place(); }
    }
    view.addEventListener('pointerup', up); view.addEventListener('pointercancel', up);
    view.addEventListener('wheel', function (e) { e.preventDefault(); var p = spot(e); zoomAt(p.x, p.y, Math.exp(-Math.max(-120, Math.min(120, e.deltaY)) / 400)); }, { passive: false });
    view.addEventListener('dblclick', function (e) { if (mode === 'one') return; var p = spot(e); if (zoom > 1) { zoom = 1; place(); } else zoomAt(p.x, p.y, 4); });

    // Immich listens for keys as well. While this is open, they are for this.
    function keys(e) {
      e.stopImmediatePropagation();
      if (e.type !== 'keydown') return;
      if (e.key === 'Escape') { e.preventDefault(); close(); }
      else if (e.key === 'ArrowLeft' || e.key === 'ArrowRight') {
        e.preventDefault();
        if (mode === 'one') single = single === 'a' ? 'b' : 'a';
        else split = Math.min(1, Math.max(0, split + (e.key === 'ArrowLeft' ? -0.02 : 0.02)));
        place();
      } else if (e.key === 'Tab') {
        var all = Array.prototype.filter.call(root.querySelectorAll('button,[tabindex]'), function (n) { return n.offsetParent; });
        var i = all.indexOf(document.activeElement);
        e.preventDefault(); all[(i + (e.shiftKey ? -1 : 1) + all.length) % all.length].focus();
      }
    }
    // The phone's back button closes this, not the picture behind it.
    // For that it is a step of its own in the browser's history, the same for Immich.
    var step = true;
    function back(e) { e.stopImmediatePropagation(); step = false; window.removeEventListener('popstate', back, true); close(); }
    function close() {
      if (ended) return;
      ended = true;
      ['keydown', 'keyup', 'keypress'].forEach(function (t) { window.removeEventListener(t, keys, true); });
      window.removeEventListener('resize', place);
      root.remove();
      if (step) history.back();
      ['a', 'b'].forEach(function (s) { panes[s].firstChild.removeAttribute('src'); });
      var button = document.getElementById('harrbor-compare'); if (button) button.focus({ preventScroll: true });
    }
    ['keydown', 'keyup', 'keypress'].forEach(function (t) { window.addEventListener(t, keys, true); });
    window.addEventListener('resize', place);
    window.addEventListener('popstate', back, true);
    history.pushState(history.state, '', location.href);
    document.body.appendChild(root);
    fill();
    line.focus({ preventScroll: true });
  }
})();

/* Harrbor Portfolio Companion unified in-app workspace for Wealthfolio */
(function () {
  "use strict";
  if (window.__hbPortfolioMounted) return;
  window.__hbPortfolioMounted = true;

  var API_BASE = "/__studio_router/portfolio";
  var state = {
    open: false,
    tab: "planner",
    overview: null,
    plan: null,
    news: null,
    newsFilter: "All",
    planAmount: null,
    planMode: "monthly",
    rebalanceWeighted: false,
    toast: ""
  };

  function fmtPkr(n) {
    var v = Number(n || 0);
    return "PKR " + Math.round(v).toLocaleString("en-US");
  }

  function fmtNum(n, dec) {
    var v = Number(n || 0);
    return v.toLocaleString("en-US", {
      minimumFractionDigits: dec === undefined ? 2 : dec,
      maximumFractionDigits: dec === undefined ? 2 : dec
    });
  }

  function esc(s) {
    return String(s == null ? "" : s)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }

  async function apiFetch(path, opts) {
    var o = Object.assign({ credentials: "same-origin", headers: {} }, opts || {});
    if (o.body && typeof o.body === "object") {
      o.headers["Content-Type"] = "application/json";
      o.body = JSON.stringify(o.body);
    }
    var r = await fetch(API_BASE + path, o);
    var txt = await r.text();
    var data = {};
    try { data = txt ? JSON.parse(txt) : {}; } catch (e) { data = { detail: txt }; }
    if (!r.ok) {
      var msg = data.detail || data.error || ("HTTP " + r.status);
      if (Array.isArray(msg)) msg = msg.map(function (x) { return (x.loc || []).join(".") + ": " + x.msg; }).join("; ");
      throw new Error(msg);
    }
    return data;
  }

  function setToast(msg) {
    state.toast = msg || "";
    var el = document.getElementById("hb-wf-toast");
    if (el) el.textContent = state.toast;
    if (msg) {
      setTimeout(function () {
        if (state.toast === msg) {
          state.toast = "";
          var cur = document.getElementById("hb-wf-toast");
          if (cur) cur.textContent = "";
        }
      }, 4500);
    }
  }

  function updateBadge() {
    var badge = document.getElementById("hb-wf-fab-badge");
    if (!badge || !state.overview) return;
    var ov = state.overview;
    var activeDips = (ov.drawdowns || []).filter(function (d) { return d.active_tier > 0; });
    var drifts = (ov.allocation && ov.allocation.drift_alerts) || [];
    var resCap = ov.allocation && ov.allocation.dip_reserve_status === "cap_exceeded" ? 1 : 0;
    var healthErr = ov.health && ov.health.overall === "error" ? 1 : 0;
    var count = activeDips.length + drifts.length + resCap + healthErr;
    if (count > 0) {
      badge.textContent = String(count);
      badge.style.display = "inline-flex";
      badge.className = (activeDips.some(function (d) { return d.active_tier === 2; }) || healthErr) ? "is-high" : "";
    } else {
      badge.style.display = "none";
    }
  }

  async function loadOverview() {
    var ov = await apiFetch("/overview");
    state.overview = ov;
    if (state.planAmount === null) {
      state.planAmount = ov.settings.monthly_budget_pkr;
    }
    state.plan = ov.default_plan;
    updateBadge();
    if (state.open) renderBody();
  }

  async function computePlan() {
    var amt = Number(state.planAmount || 0);
    state.plan = await apiFetch("/plan", {
      method: "POST",
      body: {
        amount_pkr: amt,
        mode: state.planMode,
        rebalance_weighted: state.rebalanceWeighted
      }
    });
    renderBody();
  }

  async function loadNews(forceRefresh) {
    state.news = await apiFetch(forceRefresh ? "/news/refresh" : "/news", {
      method: forceRefresh ? "POST" : "GET"
    });
    renderBody();
  }

  function buildUiShell() {
    if (document.getElementById("hb-wf-fab")) return;

    var fab = document.createElement("button");
    fab.id = "hb-wf-fab";
    fab.type = "button";
    fab.innerHTML = '<span>Strategy &amp; Alerts</span><span id="hb-wf-fab-badge"></span>';
    fab.addEventListener("click", function () {
      state.open = true;
      document.getElementById("hb-wf-backdrop").classList.add("is-open");
      loadOverview().catch(function (e) { setToast(e.message); });
      if (!state.news) loadNews(false).catch(function () {});
      renderBody();
    });
    document.body.appendChild(fab);

    var backdrop = document.createElement("div");
    backdrop.id = "hb-wf-backdrop";
    backdrop.innerHTML =
      '<div id="hb-wf-modal" role="dialog" aria-label="Portfolio Strategy and Alerts">' +
      '  <div class="hb-wf-header">' +
      '    <div class="hb-wf-title-wrap">' +
      '      <div class="hb-wf-title">Portfolio Strategy, Planner &amp; Live Intelligence</div>' +
      '      <div class="hb-wf-sub" id="hb-wf-subtitle">Loading portfolio rules and live feeds...</div>' +
      '    </div>' +
      '    <div class="hb-wf-row">' +
      '      <span id="hb-wf-toast" class="hb-wf-toast"></span>' +
      '      <button class="hb-wf-btn" type="button" id="hb-wf-refresh-btn">Refresh Live Data</button>' +
      '      <button class="hb-wf-btn" type="button" id="hb-wf-close-btn">Close</button>' +
      '    </div>' +
      '  </div>' +
      '  <div class="hb-wf-tabs" id="hb-wf-tabs">' +
      '    <button class="hb-wf-tab is-active" data-tab="planner">Action Planner</button>' +
      '    <button class="hb-wf-tab" data-tab="radar">Dip Radar &amp; Allocation</button>' +
      '    <button class="hb-wf-tab" data-tab="news">News &amp; Brief</button>' +
      '    <button class="hb-wf-tab" data-tab="settings">Settings</button>' +
      '    <button class="hb-wf-tab" data-tab="health">System Health</button>' +
      '  </div>' +
      '  <div class="hb-wf-body" id="hb-wf-body">Loading...</div>' +
      '</div>';

    document.body.appendChild(backdrop);

    backdrop.addEventListener("click", function (e) {
      if (e.target === backdrop) closeModal();
    });
    document.getElementById("hb-wf-close-btn").addEventListener("click", closeModal);
    document.getElementById("hb-wf-refresh-btn").addEventListener("click", async function () {
      setToast("Refreshing PSX, BTC, Gold, FX & News...");
      try {
        await apiFetch("/monitor/run", { method: "POST" });
        await loadOverview();
        await loadNews(false);
        setToast("Live feeds updated.");
      } catch (e) {
        setToast("Refresh error: " + e.message);
      }
    });
    document.getElementById("hb-wf-tabs").addEventListener("click", function (e) {
      var btn = e.target.closest("[data-tab]");
      if (!btn) return;
      state.tab = btn.getAttribute("data-tab");
      document.querySelectorAll("#hb-wf-tabs .hb-wf-tab").forEach(function (t) {
        t.classList.toggle("is-active", t === btn);
      });
      if (state.tab === "news" && !state.news) {
        loadNews(false).catch(function (err) { setToast(err.message); });
      }
      renderBody();
    });

    document.addEventListener("keydown", function (e) {
      if (e.key === "Escape" && state.open) {
        e.stopPropagation();
        closeModal();
      }
    }, true);
  }

  function closeModal() {
    state.open = false;
    var bd = document.getElementById("hb-wf-backdrop");
    if (bd) bd.classList.remove("is-open");
  }

  function renderPlannerTab(ov) {
    var cfg = ov.settings;
    var plan = state.plan || ov.default_plan;
    var alloc = ov.allocation;

    var presetBtns = [cfg.monthly_budget_pkr, 50000, 100000, 250000, 500000].filter(function (v, idx, a) {
      return v > 0 && a.indexOf(v) === idx;
    });

    var warningsHtml = (plan.warnings || []).map(function (w) {
      return '<div class="hb-wf-alert-box ' + esc(w.severity) + '">' +
        '<strong>' + esc(w.title) + '</strong><div class="hb-wf-kpi-sub">' + esc(w.detail) + '</div></div>';
    }).join("");

    var actionsHtml = (plan.actions || []).map(function (a) {
      return '<div class="hb-wf-step">' +
        '<div><strong>Step ' + a.step + ':</strong> ' + esc(a.title) + '</div>' +
        '<button class="hb-wf-btn" data-log-buy="' + esc(a.sleeve_id) + '" data-amt="' + a.amount_pkr + '">Log Completed</button>' +
        '</div>';
    }).join("") || '<div class="hb-wf-kpi-sub">Enter an investment amount above to calculate exact steps.</div>';

    var cardsHtml = (plan.allocations || []).map(function (a) {
      return '<div class="hb-wf-card">' +
        '<div class="hb-wf-kpi-lbl">' + esc(a.name) + '</div>' +
        '<div class="hb-wf-kpi-val">' + fmtPkr(a.amount_pkr) + '</div>' +
        '<div class="hb-wf-kpi-sub">Target ' + a.target_pct + '% · ' + a.pct_of_input + '% of input · Drift ' + (a.current_drift_pct >= 0 ? '+' : '') + a.current_drift_pct + 'pp</div>' +
        '</div>';
    }).join("");

    if (plan.dip_reserve_add_pkr > 0) {
      cardsHtml += '<div class="hb-wf-card">' +
        '<div class="hb-wf-kpi-lbl">Dip Reserve (Cash Fund)</div>' +
        '<div class="hb-wf-kpi-val">' + fmtPkr(plan.dip_reserve_add_pkr) + '</div>' +
        '<div class="hb-wf-kpi-sub">' + cfg.dip_reserve_pct + '% Reserve Share · Current ' + fmtPkr(alloc.dip_reserve_pkr) + '</div>' +
        '</div>';
    }

    var balanceOptions = cfg.sleeves.map(function (s) {
      return '<option value="' + esc(s.id) + '">' + esc(s.name) + '</option>';
    }).join("") + '<option value="dip_reserve">Dip Reserve (PKR Cash)</option>';

    return '' +
      '<div class="hb-wf-card" style="margin-bottom:14px">' +
      '  <h3>How much are you investing or deploying right now?</h3>' +
      '  <div class="hb-wf-row">' +
      '    <input id="hb-wf-amt" class="hb-wf-input hb-wf-input-lg" type="number" min="0" step="1000" value="' + esc(state.planAmount) + '" />' +
      '    <select id="hb-wf-mode" class="hb-wf-select">' +
      '      <option value="monthly"' + (state.planMode === "monthly" ? " selected" : "") + '>Monthly Payday (' + cfg.dca_pct + '/' + cfg.dip_reserve_pct + ' Split)</option>' +
      '      <option value="invest_only"' + (state.planMode === "invest_only" ? " selected" : "") + '>Invest 100% Across Sleeves</option>' +
      '      <option value="dividend"' + (state.planMode === "dividend" ? " selected" : "") + '>Recycle Cash Dividend</option>' +
      '    </select>' +
      '    <label class="hb-wf-row" style="font-size:12.5px;cursor:pointer">' +
      '      <input id="hb-wf-reb-chk" type="checkbox"' + (state.rebalanceWeighted ? " checked" : "") + ' /> Rebalance-Weighted' +
      '    </label>' +
      '    <button class="hb-wf-btn hb-wf-btn-primary" id="hb-wf-calc-btn">Calculate Plan</button>' +
      '  </div>' +
      '  <div class="hb-wf-row" style="margin-top:10px">' +
      presetBtns.map(function (v) {
        return '<button class="hb-wf-btn" data-preset="' + v + '">' + fmtPkr(v) + '</button>';
      }).join("") +
      '  </div>' +
      '</div>' +
      (warningsHtml ? '<div style="margin-bottom:14px">' + warningsHtml + '</div>' : '') +
      '<div class="hb-wf-grid">' + cardsHtml + '</div>' +
      '<div class="hb-wf-card" style="margin-bottom:14px"><h3>Step-by-Step Instructions</h3>' + actionsHtml + '</div>' +
      '<div class="hb-wf-card">' +
      '  <h3>Quick Balance Update / Manual Log (Synced Alongside Wealthfolio)</h3>' +
      '  <div class="hb-wf-row">' +
      '    <select id="hb-wf-log-type" class="hb-wf-select"><option value="buy">Add Deposit / Buy (+PKR)</option><option value="sleeve_set">Set Exact Sleeve Balance (PKR)</option><option value="dividend">Log Cash Dividend (PKR)</option></select>' +
      '    <select id="hb-wf-log-sleeve" class="hb-wf-select">' + balanceOptions + '</select>' +
      '    <input id="hb-wf-log-amt" class="hb-wf-input" type="number" min="0" placeholder="Amount PKR" />' +
      '    <input id="hb-wf-log-sym" class="hb-wf-input" type="text" placeholder="Ticker (optional e.g. MEBL)" style="width:160px" />' +
      '    <input id="hb-wf-log-bin" class="hb-wf-input" type="number" step="0.0001" placeholder="Binance BTC qty (optional)" style="width:170px" />' +
      '    <button class="hb-wf-btn hb-wf-btn-primary" id="hb-wf-log-submit">Save Entry</button>' +
      '  </div>' +
      '</div>';
  }

  function renderRadarTab(ov) {
    var alloc = ov.allocation;
    var q = ov.quotes || {};
    var kpis = '' +
      '<div class="hb-wf-grid">' +
      '  <div class="hb-wf-card"><div class="hb-wf-kpi-lbl">Total Net Worth</div><div class="hb-wf-kpi-val">' + fmtPkr(alloc.net_worth_pkr) + '</div><div class="hb-wf-kpi-sub">Invested ' + fmtPkr(alloc.invested_total_pkr) + '</div></div>' +
      '  <div class="hb-wf-card"><div class="hb-wf-kpi-lbl">Dip Reserve</div><div class="hb-wf-kpi-val">' + fmtPkr(alloc.dip_reserve_pkr) + '</div><div class="hb-wf-kpi-sub">' + alloc.dip_reserve_share_pct + '% of Net Worth (Cap ' + alloc.dip_reserve_cap_pct + '%)</div></div>' +
      '  <div class="hb-wf-card"><div class="hb-wf-kpi-lbl">Gold (24K PKR)</div><div class="hb-wf-kpi-val">' + fmtPkr(q["GOLD-TOLA-PKR"] && q["GOLD-TOLA-PKR"].price) + ' / tola</div><div class="hb-wf-kpi-sub">' + fmtPkr(q["GOLD-GRAM-PKR"] && q["GOLD-GRAM-PKR"].price) + ' / g · USD/PKR ' + fmtNum(q["USD-PKR"] && q["USD-PKR"].price, 2) + '</div></div>' +
      '  <div class="hb-wf-card"><div class="hb-wf-kpi-lbl">Bitcoin (Spot)</div><div class="hb-wf-kpi-val">$' + fmtNum(q["BTC-USD"] && q["BTC-USD"].price, 0) + '</div><div class="hb-wf-kpi-sub">' + fmtPkr(q["BTC-PKR"] && q["BTC-PKR"].price) + '</div></div>' +
      '</div>';

    var sleevesHtml = (alloc.sleeves || []).map(function (s) {
      var pill = s.drifted ? '<span class="hb-wf-pill warn">' + esc(s.status) + '</span>' : '<span class="hb-wf-pill ok">On Target</span>';
      return '<div style="margin-bottom:12px">' +
        '  <div class="hb-wf-row" style="justify-content:space-between;margin-bottom:4px">' +
        '    <span><strong>' + esc(s.name) + '</strong> (' + fmtPkr(s.value_pkr) + ')</span>' +
        '    <span>' + s.actual_pct + '% vs ' + s.target_pct + '% (' + (s.drift_pct >= 0 ? '+' : '') + s.drift_pct + 'pp) ' + pill + '</span>' +
        '  </div>' +
        '  <div class="hb-wf-bar-wrap"><div class="hb-wf-bar-fill" style="width:' + Math.min(100, s.actual_pct) + '%"></div></div>' +
        '</div>';
    }).join("");

    var dipRows = (ov.drawdowns || []).map(function (d) {
      var cls = d.active_tier === 2 ? "high" : (d.active_tier === 1 ? "warn" : "ok");
      var staleTag = d.is_stale ? ' <span class="hb-wf-pill warn">Stale</span>' : "";
      var divTag = d.ex_dividend_note ? '<div class="hb-wf-kpi-sub" title="' + esc(d.ex_dividend_note) + '">Div notice in past 14d</div>' : "";
      return '<tr>' +
        '<td><strong>' + esc(d.symbol) + '</strong>' + staleTag + divTag + '</td>' +
        '<td>' + fmtNum(d.current_price, 2) + ' ' + esc(d.currency) + '</td>' +
        '<td>' + fmtNum(d.rolling_high, 2) + '</td>' +
        '<td>' + fmtNum(d.high_52w, 2) + '</td>' +
        '<td><strong>-' + d.drawdown_pct + '%</strong></td>' +
        '<td>T1: -' + d.tier1_pct + '% / T2: -' + d.tier2_pct + '%</td>' +
        '<td><span class="hb-wf-pill ' + cls + '">' + esc(d.status_label) + '</span></td>' +
        '</tr>';
    }).join("");

    return kpis +
      '<div class="hb-wf-card" style="margin-bottom:14px"><h3>Allocation vs. Targets (±' + ov.settings.rebalance.drift_band_pct + ' pp Drift Band)</h3>' + sleevesHtml + '</div>' +
      '<div class="hb-wf-card">' +
      '  <div class="hb-wf-row" style="justify-content:space-between;margin-bottom:8px">' +
      '    <h3>Rolling Peak Drawdown Radar (' + ov.settings.drawdown.lookback_days + '-Day Window)</h3>' +
      '    <button class="hb-wf-btn" id="hb-wf-refresh-dips">Refresh Prices</button>' +
      '  </div>' +
      '  <table class="hb-wf-table"><thead><tr><th>Asset</th><th>Current</th><th>' + ov.settings.drawdown.lookback_days + 'd High</th><th>52w High</th><th>Drop</th><th>Triggers</th><th>Status</th></tr></thead><tbody>' + dipRows + '</tbody></table>' +
      '</div>';
  }

  function renderNewsTab() {
    var payload = state.news;
    if (!payload) return '<div class="hb-wf-card">Loading live news and PSX announcements...</div>';
    var brief = payload.brief || {};
    var cats = ["All", "PSX Announcements", "Pakistan Markets", "Gold & FX", "Bitcoin"];
    var items = (payload.items || []).filter(function (it) {
      return state.newsFilter === "All" || it.category === state.newsFilter;
    });

    var briefHtml = '' +
      '<div class="hb-wf-card" style="margin-bottom:14px;border-color:rgba(56,189,248,0.35)">' +
      '  <div class="hb-wf-row" style="justify-content:space-between">' +
      '    <h3>Portfolio Market Brief &amp; Suggestions</h3>' +
      '    <span class="hb-wf-pill info">' + esc(brief.mode || "deterministic") + '</span>' +
      '  </div>' +
      '  <div class="hb-wf-kpi-sub" style="margin-bottom:8px">' + esc(brief.headline) + '</div>' +
      (brief.ai_summary ? '<div class="hb-wf-alert-box info">' + esc(brief.ai_summary) + '</div>' : '') +
      '  <ul style="margin:6px 0 10px 18px;padding:0;font-size:13px">' +
      (brief.bullets || []).map(function (b) { return '<li style="margin-bottom:4px">' + esc(b) + '</li>'; }).join("") +
      '  </ul>' +
      (brief.suggestions || []).map(function (s) {
        return '<div class="hb-wf-alert-box ' + (s.severity === "high" ? "high" : "info") + '">' +
          '<strong>' + esc(s.title) + '</strong><div class="hb-wf-kpi-sub">' + esc(s.detail) + '</div></div>';
      }).join("") +
      '  <div class="hb-wf-kpi-sub">' + esc(brief.disclaimer) + '</div>' +
      '</div>';

    var filterBar = '<div class="hb-wf-row" style="justify-content:space-between;margin-bottom:10px">' +
      '<div class="hb-wf-row">' + cats.map(function (c) {
        return '<button class="hb-wf-btn ' + (state.newsFilter === c ? "hb-wf-btn-primary" : "") + '" data-news-cat="' + esc(c) + '">' + esc(c) + '</button>';
      }).join("") + '</div>' +
      '<button class="hb-wf-btn" id="hb-wf-refresh-news">Refresh News &amp; PSX Notices</button>' +
      '</div>';

    var listHtml = items.map(function (n) {
      var pCls = n.sentiment === "Positive" || n.sentiment === "Actionable" ? "ok" : (n.sentiment === "Caution" ? "high" : "");
      return '<div class="hb-wf-news-item">' +
        '  <div class="hb-wf-row" style="justify-content:space-between;margin-bottom:4px">' +
        '    <div class="hb-wf-row">' +
        (n.symbol ? '<span class="hb-wf-pill info">' + esc(n.symbol) + '</span>' : '') +
        '      <span class="hb-wf-pill">' + esc(n.category) + '</span>' +
        '      <span class="hb-wf-pill ' + pCls + '">' + esc(n.sentiment) + '</span>' +
        '    </div>' +
        '    <span class="hb-wf-kpi-sub">' + esc(n.source) + ' · ' + esc((n.published_at || "").slice(0, 10)) + '</span>' +
        '  </div>' +
        '  <div><a href="' + esc(n.url || "#") + '" target="_blank" rel="noopener noreferrer">' + esc(n.title) + '</a></div>' +
        (n.summary ? '<div class="hb-wf-kpi-sub">' + esc(n.summary) + '</div>' : '') +
        '</div>';
    }).join("") || '<div class="hb-wf-kpi-sub">No articles in this category yet. Click Refresh to fetch live feeds.</div>';

    return briefHtml + '<div class="hb-wf-card">' + filterBar + listHtml + '</div>';
  }

  function renderSettingsTab(ov) {
    var s = ov.settings;
    var sleeveRows = s.sleeves.map(function (sl, i) {
      return '<tr data-sleeve-idx="' + i + '">' +
        '<td><input class="hb-wf-input" data-sf="id" value="' + esc(sl.id) + '" style="width:110px" /></td>' +
        '<td><input class="hb-wf-input" data-sf="name" value="' + esc(sl.name) + '" style="width:170px" /></td>' +
        '<td><select class="hb-wf-select" data-sf="asset_class">' +
        ["psx", "gold", "btc", "cash", "other"].map(function (c) {
          return '<option value="' + c + '"' + (sl.asset_class === c ? " selected" : "") + '>' + c + '</option>';
        }).join("") +
        '</select></td>' +
        '<td><input class="hb-wf-input hb-wf-target-pct" type="number" step="0.5" data-sf="target_pct" value="' + esc(sl.target_pct) + '" style="width:78px" /></td>' +
        '<td><input class="hb-wf-input" data-sf="tickers" value="' + esc((sl.tickers || []).join(", ")) + '" style="width:150px" /></td>' +
        '<td><input class="hb-wf-input" data-sf="wealthfolio_accounts" value="' + esc((sl.wealthfolio_accounts || []).join(", ")) + '" style="width:180px" /></td>' +
        '<td><button class="hb-wf-btn hb-wf-btn-danger" type="button" data-del-sleeve="' + i + '">X</button></td>' +
        '</tr>';
    }).join("");

    var ovJson = JSON.stringify(s.drawdown.ticker_overrides || {});

    return '' +
      '<div class="hb-wf-card" style="margin-bottom:14px">' +
      '  <div class="hb-wf-row" style="justify-content:space-between;margin-bottom:8px">' +
      '    <h3>Sleeves &amp; Target Allocation (<span id="hb-wf-sleeve-sum">100.0</span>% / 100%)</h3>' +
      '    <button class="hb-wf-btn" type="button" id="hb-wf-add-sleeve">+ Add Sleeve</button>' +
      '  </div>' +
      '  <div style="overflow-x:auto"><table class="hb-wf-table" id="hb-wf-sleeves-tbl"><thead><tr><th>ID</th><th>Name</th><th>Class</th><th>Target %</th><th>Tickers</th><th>Wealthfolio Accounts</th><th></th></tr></thead><tbody>' + sleeveRows + '</tbody></table></div>' +
      '</div>' +
      '<div class="hb-wf-card" style="margin-bottom:14px">' +
      '  <h3>Monthly Budget, Dip Reserve &amp; Rebalancing</h3>' +
      '  <div class="hb-wf-form-grid">' +
      '    <div class="hb-wf-field"><label>Monthly Budget (PKR)</label><input id="cfg-budget" class="hb-wf-input" type="number" value="' + esc(s.monthly_budget_pkr) + '" /></div>' +
      '    <div class="hb-wf-field"><label>Monthly DCA %</label><input id="cfg-dca" class="hb-wf-input" type="number" step="0.5" value="' + esc(s.dca_pct) + '" /></div>' +
      '    <div class="hb-wf-field"><label>Dip Reserve %</label><input id="cfg-res" class="hb-wf-input" type="number" step="0.5" value="' + esc(s.dip_reserve_pct) + '" /></div>' +
      '    <div class="hb-wf-field"><label>Reserve Warn % Net Worth</label><input id="cfg-res-warn" class="hb-wf-input" type="number" step="0.5" value="' + esc(s.dip_reserve.warn_pct) + '" /></div>' +
      '    <div class="hb-wf-field"><label>Reserve Cap % Net Worth</label><input id="cfg-res-cap" class="hb-wf-input" type="number" step="0.5" value="' + esc(s.dip_reserve.cap_pct) + '" /></div>' +
      '    <div class="hb-wf-field"><label>Rebalance Drift Band (±pp)</label><input id="cfg-drift" class="hb-wf-input" type="number" step="0.5" value="' + esc(s.rebalance.drift_band_pct) + '" /></div>' +
      '    <div class="hb-wf-field"><label>Review Months (comma)</label><input id="cfg-rev-months" class="hb-wf-input" value="' + esc((s.rebalance.review_months || []).join(", ")) + '" /></div>' +
      '    <div class="hb-wf-field"><label>Dividend Recycle Mode</label><select id="cfg-div-mode" class="hb-wf-select"><option value="most_underweight"' + (s.rebalance.dividend_recycle_mode === "most_underweight" ? " selected" : "") + '>Most Underweight Sleeve</option><option value="proportional_underweight"' + (s.rebalance.dividend_recycle_mode === "proportional_underweight" ? " selected" : "") + '>Proportional Underweight</option></select></div>' +
      '  </div>' +
      '</div>' +
      '<div class="hb-wf-card" style="margin-bottom:14px">' +
      '  <h3>Drawdown Triggers, Gold &amp; Bitcoin</h3>' +
      '  <div class="hb-wf-form-grid">' +
      '    <div class="hb-wf-field"><label>Rolling Lookback (days)</label><input id="cfg-lookback" class="hb-wf-input" type="number" min="14" max="365" value="' + esc(s.drawdown.lookback_days) + '" /></div>' +
      '    <div class="hb-wf-field"><label>Baseline Peak</label><select id="cfg-baseline" class="hb-wf-select"><option value="rolling_high"' + (s.drawdown.baseline_mode === "rolling_high" ? " selected" : "") + '>Rolling Window High</option><option value="52w_high"' + (s.drawdown.baseline_mode === "52w_high" ? " selected" : "") + '>52-Week High</option></select></div>' +
      '    <div class="hb-wf-field"><label>Recovery Reset Buffer %</label><input id="cfg-rec-buf" class="hb-wf-input" type="number" step="0.5" value="' + esc(s.drawdown.recovery_reset_buffer_pct) + '" /></div>' +
      '    <div class="hb-wf-field"><label>PSX Tier 1 Drop % / Deploy %</label><div class="hb-wf-row"><input id="cfg-psx-t1" class="hb-wf-input" type="number" style="width:75px" value="' + esc(s.drawdown.psx.tier1_pct) + '" /><input id="cfg-psx-d1" class="hb-wf-input" type="number" style="width:75px" value="' + esc(s.drawdown.psx.tier1_deploy_pct) + '" /></div></div>' +
      '    <div class="hb-wf-field"><label>PSX Tier 2 Drop % / Deploy %</label><div class="hb-wf-row"><input id="cfg-psx-t2" class="hb-wf-input" type="number" style="width:75px" value="' + esc(s.drawdown.psx.tier2_pct) + '" /><input id="cfg-psx-d2" class="hb-wf-input" type="number" style="width:75px" value="' + esc(s.drawdown.psx.tier2_deploy_pct) + '" /></div></div>' +
      '    <div class="hb-wf-field"><label>BTC Tier 1 Drop % / Tier 2 Drop %</label><div class="hb-wf-row"><input id="cfg-btc-t1" class="hb-wf-input" type="number" style="width:75px" value="' + esc(s.drawdown.btc.tier1_pct) + '" /><input id="cfg-btc-t2" class="hb-wf-input" type="number" style="width:75px" value="' + esc(s.drawdown.btc.tier2_pct) + '" /></div></div>' +
      '    <div class="hb-wf-field"><label>Gold Unit / Sarafa Premium %</label><div class="hb-wf-row"><select id="cfg-gold-unit" class="hb-wf-select"><option value="tola"' + (s.gold_config.display_unit === "tola" ? " selected" : "") + '>Tola</option><option value="gram"' + (s.gold_config.display_unit === "gram" ? " selected" : "") + '>Gram</option></select><input id="cfg-gold-prem" class="hb-wf-input" type="number" step="0.5" style="width:80px" value="' + esc(s.gold_config.sarafa_premium_pct) + '" /></div></div>' +
      '    <div class="hb-wf-field"><label>BTC Batch Withdraw Threshold ($)</label><input id="cfg-btc-thresh" class="hb-wf-input" type="number" value="' + esc(s.btc_config.binance_withdraw_threshold_usd) + '" /></div>' +
      '    <div class="hb-wf-field"><label>PSX Watchlist (comma tickers)</label><input id="cfg-watchlist" class="hb-wf-input" value="' + esc((s.watchlist.psx_tickers || []).join(", ")) + '" /></div>' +
      '    <div class="hb-wf-field"><label>Crypto Watchlist (comma e.g. BTC, ETH, SOL)</label><input id="cfg-crypto-wl" class="hb-wf-input" value="' + esc((s.watchlist.crypto_tickers || ["BTC"]).join(", ")) + '" /></div>' +
      '    <div class="hb-wf-field"><label>Per-Ticker Drawdown Overrides (JSON)</label><input id="cfg-overrides" class="hb-wf-input" value="' + esc(ovJson) + '" /></div>' +
      '  </div>' +
      '</div>' +
      '<div class="hb-wf-card" style="margin-bottom:14px">' +
      '  <h3>Telegram Alerts, News &amp; Watchdog</h3>' +
      '  <div class="hb-wf-form-grid">' +
      '    <div class="hb-wf-field"><label>Telegram Enabled</label><select id="cfg-tg-en" class="hb-wf-select"><option value="true"' + (s.telegram.enabled ? " selected" : "") + '>Enabled</option><option value="false"' + (!s.telegram.enabled ? " selected" : "") + '>Disabled</option></select></div>' +
      '    <div class="hb-wf-field"><label>Bot Token (' + (s.telegram.bot_token_configured ? esc(s.telegram.bot_token_masked) : "Not set") + ')</label><input id="cfg-tg-tok" class="hb-wf-input" type="password" placeholder="Leave blank to keep existing" /></div>' +
      '    <div class="hb-wf-field"><label>Chat ID (' + (s.telegram.chat_id_masked ? esc(s.telegram.chat_id_masked) : "Not set") + ')</label><input id="cfg-tg-cid" class="hb-wf-input" placeholder="Leave blank to keep existing" /></div>' +
      '    <div class="hb-wf-field"><label>Watchdog Failure Threshold</label><input id="cfg-fail-th" class="hb-wf-input" type="number" value="' + esc(s.schedule.health_failure_threshold) + '" /></div>' +
      '    <div class="hb-wf-field"><label>Read-Only BTC Public Addresses</label><input id="cfg-btc-addrs" class="hb-wf-input" placeholder="Public bc1/1/3 address only" value="' + esc((s.btc_config.readonly_addresses || []).join(", ")) + '" /></div>' +
      '    <div class="hb-wf-field"><label>Optional AI Summary Key (' + (s.news.llm_key_configured ? "Configured" : "Off") + ')</label><input id="cfg-llm-key" class="hb-wf-input" type="password" placeholder="Optional Gemini/OpenAI key" /></div>' +
      '  </div>' +
      '  <div class="hb-wf-row" style="margin-top:12px">' +
      '    <button class="hb-wf-btn hb-wf-btn-primary" type="button" id="hb-wf-save-cfg">Save All Settings</button>' +
      '    <button class="hb-wf-btn" type="button" id="hb-wf-test-tg">Send Test Telegram</button>' +
      '    <button class="hb-wf-btn hb-wf-btn-danger" type="button" id="hb-wf-reset-cfg">Reset to Defaults</button>' +
      '  </div>' +
      '</div>' +
      '<div class="hb-wf-card">' +
      '  <h3>Wealthfolio Custom Market Data Provider URLs (PSX, KSE-100 &amp; Gold PKR)</h3>' +
      '  <div class="hb-wf-kpi-sub">Add a Custom Provider inside Wealthfolio Settings -&gt; Market Data pointing to the internal companion feed:</div>' +
      '  <div style="margin-top:6px;font-family:monospace;font-size:12px;color:#7dd3fc">Latest: http://harrbor-portfolio:8095/api/market/latest/{SYMBOL} &nbsp; (JSONPath: $.price)<br/>History: http://harrbor-portfolio:8095/api/market/history/{SYMBOL}?from={FROM}&amp;to={TO}</div>' +
      '</div>';
  }

  function renderHealthTab(ov) {
    var h = ov.health || {};
    var pill = h.overall === "ok" ? "ok" : (h.overall === "degraded" ? "warn" : "high");
    var provRows = (h.providers || []).map(function (p) {
      var pc = p.status === "ok" ? "ok" : (p.status === "degraded" ? "warn" : "high");
      return '<tr><td><strong>' + esc(p.provider) + '</strong></td>' +
        '<td><span class="hb-wf-pill ' + pc + '">' + esc(p.status) + '</span></td>' +
        '<td>' + esc(p.active_source) + '</td>' +
        '<td>' + p.consecutive_failures + '</td>' +
        '<td>' + p.latency_ms + ' ms</td>' +
        '<td>' + esc((p.last_success_at || "").slice(0, 19).replace("T", " ")) + '</td>' +
        '<td>' + esc(p.last_error || "-") + '</td></tr>';
    }).join("");

    var alRows = (ov.alert_history || []).map(function (a) {
      return '<tr><td>' + esc((a.created_at || "").slice(0, 19).replace("T", " ")) + '</td>' +
        '<td><span class="hb-wf-pill ' + (a.severity === "high" ? "high" : "warn") + '">' + esc(a.alert_type) + '</span></td>' +
        '<td><strong>' + esc(a.title) + '</strong><div class="hb-wf-kpi-sub">' + esc(a.message) + '</div></td>' +
        '<td>' + (a.delivered_telegram ? "Yes" : "No") + '</td></tr>';
    }).join("") || '<tr><td colspan="4">No alerts recorded yet.</td></tr>';

    return '' +
      '<div class="hb-wf-card" style="margin-bottom:14px">' +
      '  <div class="hb-wf-row" style="justify-content:space-between">' +
      '    <div><strong>System Status:</strong> <span class="hb-wf-pill ' + pill + '">' + esc((h.overall || "unknown").toUpperCase()) + '</span> &nbsp; Wealthfolio DB: <strong>' + (ov.snapshot && ov.snapshot.wealthfolio_connected ? "Connected" : "Manual Fallback Mode") + '</strong></div>' +
      '    <button class="hb-wf-btn hb-wf-btn-primary" id="hb-wf-run-wd">Run Watchdog Check</button>' +
      '  </div>' +
      '  <table class="hb-wf-table" style="margin-top:10px"><thead><tr><th>Provider</th><th>Status</th><th>Source</th><th>Failures</th><th>Latency</th><th>Last Success (UTC)</th><th>Error</th></tr></thead><tbody>' + provRows + '</tbody></table>' +
      '</div>' +
      '<div class="hb-wf-card"><h3>Recent Alerts &amp; Watchdog Events</h3>' +
      '  <table class="hb-wf-table"><thead><tr><th>Time (UTC)</th><th>Type</th><th>Alert</th><th>Telegram</th></tr></thead><tbody>' + alRows + '</tbody></table>' +
      '</div>';
  }

  function bindTabEvents() {
    var ov = state.overview;
    if (!ov) return;

    // Planner
    var calcBtn = document.getElementById("hb-wf-calc-btn");
    if (calcBtn) {
      var syncInputs = function () {
        state.planAmount = Number(document.getElementById("hb-wf-amt").value || 0);
        state.planMode = document.getElementById("hb-wf-mode").value;
        state.rebalanceWeighted = document.getElementById("hb-wf-reb-chk").checked;
      };
      calcBtn.addEventListener("click", function () {
        syncInputs();
        computePlan().catch(function (e) { setToast(e.message); });
      });
      document.getElementById("hb-wf-mode").addEventListener("change", function () {
        syncInputs();
        computePlan().catch(function (e) { setToast(e.message); });
      });
      document.getElementById("hb-wf-reb-chk").addEventListener("change", function () {
        syncInputs();
        computePlan().catch(function (e) { setToast(e.message); });
      });
      document.querySelectorAll("[data-preset]").forEach(function (b) {
        b.addEventListener("click", function () {
          state.planAmount = Number(b.getAttribute("data-preset"));
          computePlan().catch(function (e) { setToast(e.message); });
        });
      });
      document.querySelectorAll("[data-log-buy]").forEach(function (b) {
        b.addEventListener("click", async function () {
          try {
            var sl = b.getAttribute("data-log-buy");
            var amt = Number(b.getAttribute("data-amt") || 0);
            await apiFetch("/actions/log", {
              method: "POST",
              body: { action_type: "buy", sleeve_id: sl, amount_pkr: amt, notes: "Action Planner" }
            });
            setToast("Logged " + fmtPkr(amt) + " into " + sl);
            await loadOverview();
          } catch (e) { setToast(e.message); }
        });
      });
      var logBtn = document.getElementById("hb-wf-log-submit");
      if (logBtn) {
        logBtn.addEventListener("click", async function () {
          try {
            var atype = document.getElementById("hb-wf-log-type").value;
            var sleeve = document.getElementById("hb-wf-log-sleeve").value;
            var amt = Number(document.getElementById("hb-wf-log-amt").value || 0);
            var sym = document.getElementById("hb-wf-log-sym").value;
            var binRaw = document.getElementById("hb-wf-log-bin").value;
            var payload = { action_type: atype, sleeve_id: sleeve, amount_pkr: amt, symbol: sym };
            if (binRaw !== "") payload.binance_btc_qty = Number(binRaw);
            var res = await apiFetch("/actions/log", { method: "POST", body: payload });
            if (res.dividend_recommendation) {
              setToast("Dividend logged -> route to " + res.dividend_recommendation.recommended_sleeve_name);
            } else {
              setToast("Balance / entry saved.");
            }
            await loadOverview();
          } catch (e) { setToast(e.message); }
        });
      }
    }

    // Radar
    var refDips = document.getElementById("hb-wf-refresh-dips");
    if (refDips) {
      refDips.addEventListener("click", async function () {
        setToast("Refreshing market prices...");
        await apiFetch("/dips/refresh", { method: "POST" });
        await loadOverview();
        setToast("Prices updated.");
      });
    }

    // News
    document.querySelectorAll("[data-news-cat]").forEach(function (b) {
      b.addEventListener("click", function () {
        state.newsFilter = b.getAttribute("data-news-cat");
        renderBody();
      });
    });
    var refNews = document.getElementById("hb-wf-refresh-news");
    if (refNews) {
      refNews.addEventListener("click", function () {
        setToast("Fetching news and PSX announcements...");
        loadNews(true).then(function () { setToast("News updated."); }).catch(function (e) { setToast(e.message); });
      });
    }

    // Settings
    var tbl = document.getElementById("hb-wf-sleeves-tbl");
    if (tbl) {
      var updateSum = function () {
        var tot = 0;
        tbl.querySelectorAll(".hb-wf-target-pct").forEach(function (inp) { tot += Number(inp.value || 0); });
        var el = document.getElementById("hb-wf-sleeve-sum");
        if (el) el.textContent = tot.toFixed(1);
      };
      updateSum();
      tbl.addEventListener("input", updateSum);
      tbl.addEventListener("click", function (e) {
        var del = e.target.closest("[data-del-sleeve]");
        if (del) {
          var tr = del.closest("tr");
          if (tr && tbl.querySelectorAll("tbody tr").length > 1) {
            tr.remove();
            updateSum();
          }
        }
      });
      document.getElementById("hb-wf-add-sleeve").addEventListener("click", function () {
        var tb = tbl.querySelector("tbody");
        var tr = document.createElement("tr");
        tr.innerHTML = '<td><input class="hb-wf-input" data-sf="id" value="custom_sleeve" style="width:110px"/></td>' +
          '<td><input class="hb-wf-input" data-sf="name" value="Custom Sleeve" style="width:170px"/></td>' +
          '<td><select class="hb-wf-select" data-sf="asset_class"><option value="psx">psx</option><option value="gold">gold</option><option value="btc">btc</option><option value="other">other</option></select></td>' +
          '<td><input class="hb-wf-input hb-wf-target-pct" type="number" step="0.5" data-sf="target_pct" value="0" style="width:78px"/></td>' +
          '<td><input class="hb-wf-input" data-sf="tickers" value="" style="width:150px"/></td>' +
          '<td><input class="hb-wf-input" data-sf="wealthfolio_accounts" value="" style="width:180px"/></td>' +
          '<td><button class="hb-wf-btn hb-wf-btn-danger" type="button" data-del-sleeve="new">X</button></td>';
        tb.appendChild(tr);
        updateSum();
      });

      document.getElementById("hb-wf-save-cfg").addEventListener("click", async function () {
        try {
          var next = JSON.parse(JSON.stringify(ov.settings));
          var sleeves = [];
          tbl.querySelectorAll("tbody tr").forEach(function (tr) {
            var getF = function (f) { return tr.querySelector('[data-sf="' + f + '"]').value; };
            sleeves.push({
              id: getF("id").trim().toLowerCase(),
              name: getF("name").trim(),
              asset_class: getF("asset_class"),
              target_pct: Number(getF("target_pct") || 0),
              tickers: getF("tickers").split(",").map(function (x) { return x.trim().toUpperCase(); }).filter(Boolean),
              wealthfolio_accounts: getF("wealthfolio_accounts").split(",").map(function (x) { return x.trim(); }).filter(Boolean),
              note: ""
            });
          });
          next.sleeves = sleeves;
          next.monthly_budget_pkr = Number(document.getElementById("cfg-budget").value || 0);
          next.dca_pct = Number(document.getElementById("cfg-dca").value || 0);
          next.dip_reserve_pct = Number(document.getElementById("cfg-res").value || 0);
          next.dip_reserve.warn_pct = Number(document.getElementById("cfg-res-warn").value || 10);
          next.dip_reserve.cap_pct = Number(document.getElementById("cfg-res-cap").value || 15);
          next.rebalance.drift_band_pct = Number(document.getElementById("cfg-drift").value || 5);
          next.rebalance.review_months = document.getElementById("cfg-rev-months").value.split(",").map(function (x) { return parseInt(x.trim(), 10); }).filter(Boolean);
          next.rebalance.dividend_recycle_mode = document.getElementById("cfg-div-mode").value;
          next.drawdown.lookback_days = parseInt(document.getElementById("cfg-lookback").value || "90", 10);
          next.drawdown.baseline_mode = document.getElementById("cfg-baseline").value;
          next.drawdown.recovery_reset_buffer_pct = Number(document.getElementById("cfg-rec-buf").value || 3);
          next.drawdown.psx.tier1_pct = Number(document.getElementById("cfg-psx-t1").value || 10);
          next.drawdown.psx.tier1_deploy_pct = Number(document.getElementById("cfg-psx-d1").value || 50);
          next.drawdown.psx.tier2_pct = Number(document.getElementById("cfg-psx-t2").value || 20);
          next.drawdown.psx.tier2_deploy_pct = Number(document.getElementById("cfg-psx-d2").value || 100);
          next.drawdown.btc.tier1_pct = Number(document.getElementById("cfg-btc-t1").value || 15);
          next.drawdown.btc.tier2_pct = Number(document.getElementById("cfg-btc-t2").value || 30);
          next.drawdown.ticker_overrides = JSON.parse(document.getElementById("cfg-overrides").value || "{}");
          next.gold_config.display_unit = document.getElementById("cfg-gold-unit").value;
          next.gold_config.sarafa_premium_pct = Number(document.getElementById("cfg-gold-prem").value || 0);
          next.btc_config.binance_withdraw_threshold_usd = Number(document.getElementById("cfg-btc-thresh").value || 400);
          next.btc_config.readonly_addresses = document.getElementById("cfg-btc-addrs").value.split(",").map(function (x) { return x.trim(); }).filter(Boolean);
          next.watchlist.psx_tickers = document.getElementById("cfg-watchlist").value.split(",").map(function (x) { return x.trim().toUpperCase(); }).filter(Boolean);
          next.watchlist.crypto_tickers = document.getElementById("cfg-crypto-wl").value.split(",").map(function (x) { return x.trim().toUpperCase(); }).filter(Boolean);
          next.schedule.health_failure_threshold = parseInt(document.getElementById("cfg-fail-th").value || "3", 10);
          next.telegram.enabled = document.getElementById("cfg-tg-en").value === "true";

          var secrets = {};
          var tok = document.getElementById("cfg-tg-tok").value.trim();
          var cid = document.getElementById("cfg-tg-cid").value.trim();
          var llmk = document.getElementById("cfg-llm-key").value.trim();
          if (tok) secrets.telegram_bot_token = tok;
          if (cid) secrets.telegram_chat_id = cid;
          if (llmk) {
            secrets.llm_api_key = llmk;
            next.news.llm_enabled = true;
            if (next.news.llm_provider === "none") next.news.llm_provider = "gemini";
          }

          await apiFetch("/settings", { method: "PUT", body: { settings: next, secrets: secrets } });
          setToast("Settings saved.");
          await loadOverview();
        } catch (e) {
          setToast("Validation error: " + e.message);
        }
      });

      document.getElementById("hb-wf-test-tg").addEventListener("click", async function () {
        try {
          await apiFetch("/telegram/test", { method: "POST" });
          setToast("Test Telegram notification sent.");
        } catch (e) { setToast(e.message); }
      });

      document.getElementById("hb-wf-reset-cfg").addEventListener("click", async function () {
        try {
          await apiFetch("/settings/reset", { method: "POST" });
          setToast("Settings reset to defaults.");
          await loadOverview();
        } catch (e) { setToast(e.message); }
      });
    }

    // Health
    var runWd = document.getElementById("hb-wf-run-wd");
    if (runWd) {
      runWd.addEventListener("click", async function () {
        setToast("Running Watchdog check...");
        await apiFetch("/monitor/run", { method: "POST" });
        await loadOverview();
        setToast("Watchdog check complete.");
      });
    }
  }

  function renderBody() {
    var body = document.getElementById("hb-wf-body");
    var sub = document.getElementById("hb-wf-subtitle");
    if (!body || !state.overview) return;
    var ov = state.overview;
    if (sub) {
      var nw = fmtPkr(ov.allocation.net_worth_pkr);
      var hStat = (ov.health && ov.health.overall || "ok").toUpperCase();
      sub.textContent = "Net Worth " + nw + " · Dip Reserve " + fmtPkr(ov.allocation.dip_reserve_pkr) + " · Feeds " + hStat;
    }

    if (state.tab === "planner") body.innerHTML = renderPlannerTab(ov);
    else if (state.tab === "radar") body.innerHTML = renderRadarTab(ov);
    else if (state.tab === "news") body.innerHTML = renderNewsTab();
    else if (state.tab === "settings") body.innerHTML = renderSettingsTab(ov);
    else if (state.tab === "health") body.innerHTML = renderHealthTab(ov);

    bindTabEvents();
  }

  function boot() {
    buildUiShell();
    loadOverview().catch(function () {});
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", boot, { once: true });
  } else {
    boot();
  }
})();

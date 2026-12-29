// The web UI: loads once, then only fetches the data of the page being shown.
(function () {
  var MENU = [
    ["Dashboard", "dashboard", "M4 4h7v9H4zM13 4h7v5h-7zM13 11h7v9h-7zM4 15h7v5H4z"],
    ["Traffic", "traffic", "M4 20V10M10 20V4M16 20v-7M21 20H3"],
    ["Internet", null, "M3 12a9 9 0 1 0 18 0a9 9 0 1 0-18 0M3.6 9h16.8M3.6 15h16.8M12 3a17 17 0 0 0 0 18M12 3a17 17 0 0 1 0 18",
      [["Connection", "wan"], ["Dynamic DNS", "ddns"], ["IPTV", "iptv"], ["Optical signal", "optical"]]],
    ["Wireless", null, "M12 18h.01M9.2 15.2a4 4 0 0 1 5.6 0M6.3 12.3a8 8 0 0 1 11.4 0M3.5 9.5a12 12 0 0 1 17 0",
      [["Networks", "networks"], ["Guest network", "guest"], ["Clients", "wclients"], ["MAC filter", "access"], ["Nearby networks", "nearby"], ["Telekom hotspot", "hotspot"]]],
    ["LAN", null, "M9 3h6v5H9zM3 16h6v5H3zM15 16h6v5h-6zM12 8v4M6 16v-4h12v4",
      [["LAN and DHCP", "lan"], ["Devices", "clients"], ["Ports", "ports"], ["Routing", "routing"]]],
    ["NAT", null, "M4 8h13l-3-3M20 16H7l3 3",
      [["Port forwarding", "forwarding"], ["UPnP", "upnp"], ["DMZ", "dmz"], ["ALG", "alg"]]],
    ["Firewall", "firewall", "M12 3l8 3v6c0 5-3.500 8-8 9c-4.500-1-8-4-8-9V6z"],
    ["USB sharing", "sharing", "M4 7h6l2 2h8v10H4z"],
    ["Telephony", "telephony", "M5 4h4l2 5-2.500 1.500a11 11 0 0 0 5 5L15 13l5 2v4a2 2 0 0 1-2 2A16 16 0 0 1 3 6a2 2 0 0 1 2-2"],
    ["System", null, "M4 5h16v10H4zM8 20h8M12 15v5",
      [["Status", "status"], ["Administration", "admin"], ["Time and NTP", "time"], ["Backup and restart", "maintenance"], ["Log", "log"], ["Diagnostics", "diagnostics"]]]
  ];
  var REFRESH = { dashboard: 1, wclients: 1, clients: 1, traffic: 1 };
  var cache = {}, loading = {}, lists = 0, page, history = [], last, lastConns, ticks = 0;
  var root = document.getElementById("app"), menu, view, toast;

  function h(tag, attrs) {
    var e = document.createElement(tag), i;
    for (i in attrs) {
      if (i.slice(0, 2) === "on") { e[i] = attrs[i]; } else if (attrs[i] !== undefined && attrs[i] !== null) { e.setAttribute(i, attrs[i]); }
    }
    for (i = 2; i < arguments.length; i++) {
      [].concat(arguments[i]).forEach(function (c) { if (c !== null && c !== undefined) { e.append(c); } });
    }
    return e;
  }

  function icon(path) {
    var s = document.createElementNS("http://www.w3.org/2000/svg", "svg"), p = document.createElementNS("http://www.w3.org/2000/svg", "path");
    s.setAttribute("viewBox", "0 0 24 24"); p.setAttribute("d", path); s.append(p);
    return s;
  }

  function say(text, bad) {
    toast.textContent = text;
    toast.className = "x-toast show" + (bad ? " bad" : "");
    clearTimeout(say.timer);
    say.timer = setTimeout(function () { toast.className = "x-toast"; }, 5000);
  }

  // Signed out: the login page comes instead of the data. Any other answer is a failure, reloading would only repeat it.
  function answer(r) {
    var json = (r.headers.get("content-type") || "").indexOf("json") >= 0;
    if (r.ok && json && !r.redirected) { return r.json(); }
    if (r.redirected || r.ok || r.status === 401 || r.status === 403) { location.reload(); throw new Error("signed out"); }
    throw new Error("error " + r.status);
  }

  // The card around an element has unsaved input
  function touch(e) { var c = e.closest(".x-card"); if (c) { c.dirty = true; } }

  // Sends one change of a card; resolves with the error text, if there is one.
  // keep: something else is still being typed in this card
  function post(card, what, data, keep) {
    var body = { CSRFtoken: token(), _page: page, _card: card.title, _do: what }, id = page;
    Object.keys(data || {}).forEach(function (k) { body[k] = data[k]; });
    say(card.busy_text || "Saving");
    return fetch("/ajax/app.lua", { method: "POST", body: new URLSearchParams(body) }).then(answer).then(function (r) {
      if (r.error) { say(r.error, true); return r.error; }
      say("Saved");
      if (r.move) { say("The router moves to " + r.move); setTimeout(function () { location.href = "https://" + r.move + "/"; }, 12000); return; }
      if (!keep) { card.box.dirty = false; }
      cache = {};
      [300, 4000].forEach(function (ms) { setTimeout(function () { if (page === id) { load(id, true); } }, ms); });
    }).catch(function () { say("The router did not answer. Check the setting again in a few seconds.", true); return "No answer"; });
  }

  function token() { return document.querySelector("meta[name=CSRFtoken]").content; }

  // ---- drawing
  function cell(v) {
    if (v === null || typeof v !== "object") { return String(v === undefined || v === null || v === "" ? "-" : v); }
    if (v.at) { return when(v.at); }
    var e = h(v.go ? "a" : "span", { "class": v.go ? "x-link" : "" }, h("i", { "class": "x-dot " + v.s }), v.t);
    if (v.go) { e.onclick = function () { show(v.go); }; }
    return e;
  }

  function toggle(on, changed) {
    var b = h("button", { type: "button", "class": "x-switch" + (on ? " on" : ""), role: "switch", "aria-checked": !!on });
    b.flip = function () { on = !on; b.classList.toggle("on", on); b.setAttribute("aria-checked", on); };
    b.onclick = function () {
      b.flip();
      if (changed) { changed(on, b); }
    };
    b.value2 = function () { return on ? "1" : "0"; };
    return b;
  }

  function button(text, click, cls) { return h("button", { type: "button", "class": cls || "x-btn", onclick: click }, text); }

  // A button that asks first, in place
  function ask(text, question, click, cls) {
    var box = h("span", { "class": "x-ask" });
    function first() { box.replaceChildren(button(text, function () { if (question) { second(); } else { click(); } }, cls)); }
    function second() {
      box.replaceChildren(h("em", {}, question), button("Cancel", first), button(text, function () { first(); click(); }, "x-btn bad"));
    }
    first();
    return box;
  }

  function input(f, value) {
    var e, id;
    if (f.type === "switch") { e = toggle(value === "1", function () { touch(e); if (e.changed) { e.changed(); } }); return e; }
    if (f.type === "select") {
      e = h("select", {}, f.options.map(function (o) { return h("option", { value: o[0] }, o[1]); }));
      if (!f.options.some(function (o) { return o[0] === value; })) { e.prepend(h("option", { value: value }, value || "Not set")); }
      e.value = value;
    } else {
      if (f.options && f.options.length) { id = "x-list" + (++lists); }
      e = h("input", { type: f.type, value: value, list: id, autocomplete: f.type === "password" ? "new-password" : "off", spellcheck: "false" });
      // a stored password: dots in its place, the real one stays on the router
      if (f.set) { e.placeholder = "\u2022\u2022\u2022\u2022\u2022\u2022\u2022\u2022"; e.className = "x-set"; }
    }
    e.oninput = function () { touch(e); if (e.changed) { e.changed(); } };
    e.value2 = function () { return e.value; };
    if (id) { e.after2 = h("datalist", { id: id }, f.options.map(function (o) { return h("option", { value: o[0], label: o[1] }); })); }
    if (f.reveal) { e.after2 = button("Show", function () { e.type = e.type === "password" ? "text" : "password"; this.textContent = e.type === "password" ? "Show" : "Hide"; }, "x-eye"); }
    return e;
  }

  // Rows of fields; read() gives their values
  function fields(list, values) {
    var inputs = {}, rows = [], more = [];
    list.forEach(function (f) {
      var e, row;
      if (f["static"]) { return; }
      e = inputs[f.name] = input(f, (values ? values[f.name] : f.value) || "");
      row = h("tr", { "class": f.type === "switch" ? "x-sw" : "" }, h("td", {}, f.label), h("td", { "class": f.reveal ? "x-reveal" : "" }, e, e.after2, f.hint || f.set ? h("small", {}, f.hint || "Leave empty to keep the current one") : null));
      row.when = f.when; (f.more ? more : rows).push(row);
    });
    function update() {
      rows.concat(more).forEach(function (r) { if (r.when && inputs[r.when[0]]) { r.hidden = inputs[r.when[0]].value2() !== r.when[1] || inputs[r.when[0]].closest("tr").hidden; } });
    }
    var box = h("div", {}, h("table", { "class": "x-kv x-form" }, rows));
    if (more.length) { box.append(h("details", {}, h("summary", {}, "Advanced"), h("table", { "class": "x-kv x-form" }, more))); }
    Object.keys(inputs).forEach(function (n) { inputs[n].changed = update; });
    update();
    box.inputs = inputs;
    box.read = function () { var d = {}; Object.keys(inputs).forEach(function (n) { d[n] = inputs[n].value2(); }); return d; };
    return box;
  }

  function editor(card, list, values, label, send, cancel) {
    var box = fields(list, values), error = h("em", { "class": "x-error" }), save;
    save = button(label, function () {
      save.disabled = true; error.textContent = "";
      send(box.read()).then(function (err) { save.disabled = false; error.textContent = err || ""; });
    }, "x-save");
    box.append(h("div", { "class": "x-foot" }, error, cancel ? button("Cancel", cancel) : null, save));
    return box;
  }

  function form(card) {
    var box;
    if (!card.auto) { return editor(card, card.form, null, card.submit || "Save", function (d) { return post(card, "form", d); }); }
    box = fields(card.form);
    Object.keys(box.inputs).forEach(function (n) { box.inputs[n].changed = function () { card.box.dirty = false; post(card, "form", box.read()); }; });
    return box;
  }

  // Table with rows to add, edit and delete
  function rows(card) {
    var cols = card.list.filter(function (f) { return f.type !== "password"; }), canEdit = !card.noedit;
    var body = h("tbody", {}), span = cols.length + 1, open;
    function close() { if (open) { open.remove(); open = null; card.box.dirty = false; } }
    function edit(item, after) {
      close();
      var values = item ? item.v : {}, list = card.list.map(function (f) { return item && item.set && item.set[f.name] ? Object.assign({}, f, { set: true }) : f; });
      var e = editor(card, list, item ? values : null, "Save", function (d) {
        d._row = item ? item.id : "";
        return post(card, "row", d);
      }, close);
      open = h("tr", { "class": "x-editor" }, h("td", { colspan: span }, e));
      if (after) { after.after(open); } else { body.prepend(open); }
      open.row = after; card.box.dirty = true;
      var first = e.querySelector("input, select"); if (first) { first.focus(); }
    }
    card.items = Array.isArray(card.items) ? card.items : [];
    card.items.forEach(function (item) {
      var tr = h("tr", {}, cols.map(function (f) {
        var v = item.v[f.name], o;
        if (f.type === "switch") {
          return h("td", {}, toggle(v === "1", function (on, b) {
            var d = { _row: item.id }; d[f.name] = on ? "1" : "0"; b.disabled = true;
            post(card, "row", d, open).then(function (err) { b.disabled = false; if (err) { b.flip(); } });
          }));
        }
        if (f.type === "select") { o = f.options.filter(function (x) { return x[0] === v; })[0]; v = o ? o[1] : v; }
        return h("td", {}, cell(v));
      }));
      tr.append(h("td", { "class": "x-tools" }, canEdit ? button("Edit", function () { edit(item, tr); }) : null,
        card.fixed && !card.candel ? null : ask("Delete", "Delete it?", function () {
          if (open && open.row === tr) { close(); }
          post(card, "delete", { _row: item.id }, open).then(function (err) { if (!err) { tr.remove(); } });
        })));
      body.append(tr);
    });
    if (!card.items.length) { body.append(h("tr", {}, h("td", { colspan: span, "class": "x-empty" }, "Nothing here yet"))); }
    card.head = card.fixed ? null : button("Add", function () { edit(null); }, "x-link");
    return h("div", { "class": "x-scroll" }, h("table", {}, h("thead", {}, h("tr", {}, cols.map(function (f) { return h("th", {}, f.label); }), h("th", {}))), body));
  }

  function save_as(card, a) {
    say("Preparing the file");
    fetch(a.download, { method: "POST", body: new URLSearchParams({ action: a.post, CSRFtoken: token() }) }).then(function (r) {
      if (!r.ok || (r.headers.get("content-type") || "").indexOf("html") > 0) { throw new Error("no file"); }
      return r.blob();
    }).then(function (b) {
      var link = h("a", { href: URL.createObjectURL(b), download: a.file });
      link.click(); setTimeout(function () { URL.revokeObjectURL(link.href); }, 10000); say("Downloaded");
    }).catch(function () { say("The router gave no file", true); });
  }

  // The router restarts: wait until it answers again
  function away() {
    clearTimeout(say.timer); toast.textContent = "The router restarts. This page comes back by itself."; toast.className = "x-toast show";
    page = null;
    setTimeout(function () { setInterval(function () { fetch("/login.lp", { cache: "no-store" }).then(function () { location.reload(); }).catch(function () {}); }, 5000); }, 45000);
  }

  function upload(card) {
    var u = card.upload, file = h("input", { type: "file" });
    file.onchange = function () { touch(file); };
    return h("div", { "class": "x-foot x-upload" }, file, ask(u.label, u.confirm, function () {
      if (!file.files[0]) { say("Choose a file first", true); return; }
      var d = new FormData(); d.append("CSRFtoken", token()); d.append(u.field, file.files[0]);
      say("Sending the file");
      fetch(u.url, { method: "POST", body: d }).then(function (r) { return r.text(); }).then(function (t) {
        if (t.indexOf('"success":"true"') < 0) { say("The router refused the file", true); } else { away(); }
      }).catch(function () { say("The file could not be sent", true); });
    }));
  }

  // The password itself never leaves the browser: SRP proves the old one and sends a verifier of the new one
  function login(card) {
    var list = [{ name: "a", label: "Current password", type: "password" }, { name: "b", label: "New password", type: "password", hint: "At least 12 characters with upper and lower case, a number and a symbol" },
      { name: "c", label: "New password again", type: "password" }];
    return editor(card, list, {}, "Change", function (d) {
      if (d.b !== d.c) { return Promise.resolve("The two new passwords are different"); }
      if (d.b.length < 12 || !/[a-z]/.test(d.b) || !/[A-Z]/.test(d.b) || !/\d/.test(d.b) || !/[^\w]|_/.test(d.b)) { return Promise.resolve("The new password is too simple"); }
      return new Promise(function (done) {
        $.getScript("/js/srp-min.js").done(function () {
          var srp = new SRP();
          srp.success = function () { srp.generateSaltAndVerifier("/password.lp", card.login, d.b); };
          srp.passwordchanged = function () { card.box.dirty = false; done(); say("Password changed, sign in again"); setTimeout(function () { location.reload(); }, 2500); };
          srp.error_message = function () { done("The current password is wrong or the router refused the new one"); };
          srp.identify("/password.lp", card.login, d.a);
        }).fail(function () { done("The router did not answer"); });
      });
    });
  }

  function table(cols, rows, empty) {
    return h("div", { "class": "x-scroll" }, h("table", {},
      cols.length ? h("tr", {}, cols.map(function (c) { return h("th", {}, c); })) : null,
      rows.length ? rows.map(function (r) { return h("tr", {}, r.map(function (v) { return h("td", {}, cell(v)); })); })
        : h("tr", {}, h("td", { colspan: cols.length || 1, "class": "x-empty" }, empty || "Nothing here yet"))));
  }

  function speed(b) { return (Math.max(b, 0) * 8 / 1e6).toFixed(1) + " Mbit/s"; }
  function size(b) { return b >= 1073741824 ? (b / 1073741824).toFixed(2) + " GB" : (b / 1048576).toFixed(1) + " MB"; }

  // "mac ip name tcp udp other down up" per line
  function conns(text) {
    var now = Date.now() / 1000, cur = { t: now, dev: {} }, dt = lastConns ? now - lastConns.t : 0;
    var rows = text.split("\n").filter(Boolean).map(function (l) {
      var f = l.split(" "), o = lastConns && lastConns.dev[f[0]], d = +f[6], u = +f[7];
      cur.dev[f[0]] = [d, u];
      var vd = o && dt > 1 ? (d - o[0]) / dt : 0, vu = o && dt > 1 ? (u - o[1]) / dt : 0;
      return { sort: vd + vu + (d + u) / 1e9, cells: [f[2] === "*" ? f[0] : f[2], f[1], f[3], f[4], speed(vd), speed(vu), size(d), size(u)] };
    }).sort(function (a, b) { return b.sort - a.sort; });
    lastConns = cur;
    return table(["Device", "IP address", "TCP", "UDP", "Down", "Up", "Down total", "Up total"], rows.map(function (r) { return r.cells; }));
  }

  // ---- charts. Points come from the live counters (five minutes) or from the history of the router
  var CHARTS = {
    speed: { label: "Internet speed", keys: ["down", "up"], unit: "Mbit/s", span: 1, zero: true, digits: 1 },
    rx: { label: "RX power", keys: ["rx"], unit: "dBm", span: 2, digits: 2 },
    temp: { label: "Module temperature", keys: ["temp"], unit: "\u00b0C", span: 10, digits: 1 }
  };
  var COLORS = ["#5b8fc7", "#2fae66"], RANGES = [["5 min", 0], ["24 hours", 1], ["7 days", 7]];
  var range = { traffic: 0, optical: 1 }, past = {};

  function two(n) { return (n < 10 ? "0" : "") + n; }
  function when(t, short) {
    var d = new Date(t * 1000), time = two(d.getHours()) + ":" + two(d.getMinutes());
    return short === "time" ? time : (short ? "" : d.getFullYear() + "-") + two(d.getMonth() + 1) + "-" + two(d.getDate()) + " " + time;
  }

  function loadPast() {
    var days = range[page], p = past[days];
    if (!days || (p && (p.busy || Date.now() - p.at < days * 60000))) { return; }
    p = past[days] = p || {}; p.busy = true;
    fetch("/ajax/app.lua?page=history&days=" + days + "&auto_update=true").then(answer).then(function (data) { p.data = data; p.bad = false; })
      .catch(function () { p.bad = true; }).then(function () { p.busy = false; p.at = Date.now(); drawCharts(); });
  }

  // Buttons for the time shown; all charts of a page share it
  function rangeButtons(card) {
    var id = page, box = h("span", { "class": "x-range" }, RANGES.filter(function (r) { return r[1] || card.live; }).map(function (r) {
      return button(r[0], function () { range[id] = r[1]; mark(); loadPast(); drawCharts(); }, "x-pick");
    }));
    function mark() { [].forEach.call(box.children, function (b) { b.setAttribute("aria-pressed", RANGES.some(function (r) { return r[0] === b.textContent && r[1] === range[id]; })); }); }
    mark();
    return box;
  }

  function chart(kind, live) {
    var k = CHARTS[kind], canvas = h("canvas", { role: "img", "aria-label": k.label });
    var legend = h("p", { "class": "x-legend" }, k.keys.length > 1 ? k.keys.map(function (n, i) { return h("span", {}, h("i", { "class": "x-key", style: "background:" + COLORS[i] }), n); }) : h("span", {}, k.label));
    var box = h("div", { "class": "x-plot" + (k.keys.length > 1 ? "" : " low") }, canvas, legend);
    box.offline = h("span", { hidden: "" }, h("i", { "class": "x-key off" }), "offline"); box.text = h("b", {});
    legend.append(box.offline, box.text);
    box.kind = k; box.live = live;
    canvas.onpointermove = canvas.onpointerdown = function (e) { box.at = e.offsetX; drawPlot(box); };
    canvas.onpointerleave = function () { box.at = null; drawPlot(box); };
    return box;
  }

  function drawPlot(box) {
    var k = box.kind, c = box.querySelector("canvas"), scale = window.devicePixelRatio || 1, w = c.clientWidth, ht = c.clientHeight;
    var days = box.live ? 0 : range[page], p = days ? (past[days] || {}).data : null;
    c.width = w * scale; c.height = ht * scale;
    var g = c.getContext("2d"), L = 44, R = w - 4, T = 8, B = ht - (days ? 24 : 10), i, x, y;
    g.scale(scale, scale); g.font = "13px sans-serif";
    if (days && !p) { box.text.textContent = (past[days] || {}).bad ? "The history could not be loaded" : "Loading..."; return; }
    var series = days ? k.keys.map(function (n) { return p[n]; }) : [0, 1].map(function (s) { return history.map(function (v) { return v[s]; }); });
    var count = days ? series[0].length : 60, all = [].concat.apply([], series).filter(function (v) { return v !== false; });
    function px(n) { return L + n * (R - L) / (count - 1); }
    // scale: speed starts at zero, the others show at least "span" so that noise does not look like a change
    var min = k.zero ? 0 : Math.min.apply(null, all), max = Math.max.apply(null, all.concat(k.zero ? k.span : []));
    if (k.zero) { max *= 1.1; } else if (all.length) { var mid = (min + max) / 2, half = Math.max((max - min) * 0.6, k.span / 2); min = mid - half; max = mid + half; } else { min = 0; max = k.span; }
    function py(v) { return B - (v - min) / (max - min) * (B - T); }
    // outages under everything
    var offline = days ? p.out : [];
    box.offline.hidden = !offline.length;
    g.fillStyle = "rgba(239,68,68,.3)";
    offline.forEach(function (o) {
      var a = Math.max(L, px((o[0] - p.from) / p.step)), b = Math.min(R, px((o[1] - p.from) / p.step));
      g.fillRect(Math.min(a, R - 2), T, Math.max(b - a, 2), B - T);
    });
    g.strokeStyle = "#2b3035"; g.fillStyle = "#9aa3ab"; g.lineWidth = 1;
    for (i = 0; i <= 3; i++) {
      y = T + i * (B - T) / 3;
      g.beginPath(); g.moveTo(L, y); g.lineTo(R, y); g.stroke();
      g.fillText((max - i * (max - min) / 3).toFixed(max - min < 10 ? 1 : 0), 0, y + 4);
    }
    if (days) {
      g.textAlign = "center";
      var every = w < 500 ? 6 : 3;
      for (i = Math.ceil(p.from / 3600) * 3600; i < p.from + count * p.step; i += 3600) {
        var d = new Date(i * 1000), hour = d.getHours();
        if (days === 7 ? hour : hour % every) { continue; }
        x = px((i - p.from) / p.step);
        g.beginPath(); g.moveTo(x, B); g.lineTo(x, B + 4); g.stroke();
        if (x > L + 14 && x < R - 18) { g.fillText(days === 7 ? d.toLocaleDateString("en", { weekday: "short" }) + (w < 500 ? "" : " " + d.getDate()) : two(hour) + ":00", x, B + 18); }
      }
      g.textAlign = "left";
    }
    g.lineWidth = 2; g.lineJoin = g.lineCap = "round";
    series.forEach(function (list, s) {
      var gap = true;
      g.strokeStyle = COLORS[s]; g.beginPath();
      list.forEach(function (v, n) {
        if (v === false) { gap = true; return; }
        if (gap) { g.moveTo(px(n) - 0.1, py(v)); }
        g.lineTo(px(n), py(v)); gap = false;
      });
      g.stroke();
    });
    // pointer: a line at the nearest point and its values in the legend
    var n = box.at === null || box.at === undefined ? -1 : Math.max(0, Math.min(count - 1, Math.round((box.at - L) / (R - L) * (count - 1))));
    if (n >= 0 && (days || n < history.length)) {
      g.lineWidth = 1; g.strokeStyle = "#9aa3ab"; g.beginPath(); g.moveTo(px(n), T); g.lineTo(px(n), B); g.stroke();
      box.text.textContent = (days ? when(p.from + n * p.step, days === 7 || "time") : (history.length - 1 - n) * 5 + " s ago") + "  " + values(k, series.map(function (l) { return l[n]; }));
    } else if (!all.length) { box.text.textContent = days ? "No data for this time yet" : "";
    } else if (!days) { box.text.textContent = values(k, series.map(function (l) { return l[l.length - 1]; }));
    } else if (k.zero) { box.text.textContent = "Total down " + size(p.total[0]) + ", up " + size(p.total[1]) + ". Peak down " + p.peak[0].toFixed(0) + ", up " + p.peak[1].toFixed(0) + " Mbit/s";
    } else { box.text.textContent = "Lowest " + Math.min.apply(null, all).toFixed(k.digits) + ", highest " + Math.max.apply(null, all).toFixed(k.digits) + " " + k.unit; }
  }

  function values(k, list) {
    if (list[0] === false) { return "no data"; }
    return list.map(function (v, i) { return (list.length > 1 ? (i ? "up " : "Down ") : "") + v.toFixed(k.digits); }).join(", ") + " " + k.unit;
  }

  function drawCharts() { [].forEach.call(document.querySelectorAll(".x-plot"), drawPlot); }

  function draw(card) {
    var body = [], foot = h("div", { "class": "x-foot" }), t, find;
    if (card.kv) { body.push(h("table", { "class": "x-kv" }, card.kv.map(function (r) { return h("tr", {}, h("td", {}, r[0]), h("td", {}, cell(r[1]))); }))); }
    if (card.ports) { body.push(h("div", { "class": "x-ports" }, card.ports.map(function (p) { return h("div", { "class": p[2] ? "up" : "" }, h("b", {}, p[0]), p[1]); }))); }
    if (card.chart) { body.push(chart("speed", true)); }
    if (card.charts) { card.head = rangeButtons(card); body = body.concat(card.charts.map(function (k) { return chart(k); })); }
    if (card.conns !== undefined) { body.push(conns(card.conns)); }
    if (card.form) { body.push(form(card)); }
    if (card.login) { body.push(login(card)); }
    if (card.list) { body.push(rows(card)); }
    if (card.cols) {
      t = table(card.cols, card.rows, card.empty);
      if (card.search) {
        t.classList.add("x-log");
        find = h("input", { type: "search", placeholder: "Search", "class": "x-search" });
        find.oninput = function () {
          var q = find.value.toLowerCase();
          t.querySelectorAll("tr").forEach(function (r, i) { if (i) { r.hidden = r.textContent.toLowerCase().indexOf(q) < 0; } });
        };
        body.push(find);
      }
      body.push(t);
    }
    if (card.note) { body.push(h("p", { "class": "x-note" }, card.note)); }
    (card.actions || []).forEach(function (a) {
      foot.append(ask(a.label, a.confirm, function () {
        if (a.download) { save_as(card, a); return; }
        post(card, "run", { _name: a.name }).then(function (err) { if (!err && a.away) { away(); } });
      }));
    });
    if (foot.childNodes.length) { body.push(foot); }
    if (card.upload) { body.push(upload(card)); }
    var link = card.head || (card.go ? h("a", { "class": "x-link", onclick: function () { show(card.go); } }, "Details") : null);
    card.box = h("section", { "class": "x-card" + (card.half ? " half" : "") }, h("h3", {}, card.title, link), h("div", { "class": "x-body" }, body));
    card.box.name = card.title;
    return card.box;
  }

  // Being typed in, or asking before a button does its work
  function in_use(box) { return box.dirty || box.querySelector(".x-ask em"); }

  function render(id) {
    var old = view.dataset.page === id ? [].slice.call(view.children) : [], cards = cache[id];
    view.dataset.page = id;
    if (cards && old.length === cards.length && cards.every(function (c, i) { return old[i].name === c.title; })) {
      cards.forEach(function (c, i) { if (!in_use(old[i])) { old[i].replaceWith(draw(c)); } });
    } else if (!old.some(in_use)) {
      view.replaceChildren.apply(view, cards ? cards.map(draw) : [h("p", { "class": "x-empty" }, "Loading...")]);
    }
    loadPast(); drawCharts();
  }

  // ---- data
  function load(id, silent) {
    if (loading[id]) { return; }
    loading[id] = true;
    fetch("/ajax/app.lua?page=" + id + (silent ? "&auto_update=true" : "")).then(answer).then(function (data) {
      cache[id] = data;
      if (page === id) {
        render(id);
        if (data.some(function (c) { return c.busy; })) { setTimeout(function () { if (page === id) { load(id, true); } }, 1500); }
      }
    }).catch(function () {
      if (!cache[id] && page === id) {
        view.replaceChildren(h("p", { "class": "x-empty" }, "This page could not be loaded. ", button("Try again", function () { show(id); })));
      }
    })
      .then(function () { loading[id] = false; });
  }

  function show(id) {
    page = id; view.dataset.page = "";
    sessionStorage.setItem("page", id);
    drawMenu(); render(id); load(id);
  }

  function live() {
    fetch("/ajax/app.lua?page=live&auto_update=true").then(answer).then(function (n) {
      if (last && n.t > last.t) {
        var dt = n.t - last.t, dc = n.total - last.total;
        history.push([Math.max(n.rx - last.rx, 0) * 8 / 1e6 / dt, Math.max(n.tx - last.tx, 0) * 8 / 1e6 / dt]);
        if (history.length > 60) { history.shift(); }
        window.showRings([dc > 0 ? Math.round((dc - (n.idle - last.idle)) * 100 / dc) : 0, n.ram, n.conns]);
        drawCharts();
      }
      info.textContent = [n.fw, n.board, "Up " + n.up].join(" \u00b7 ");
      last = n;
    }).catch(function () {});
  }

  function drawMenu() {
    var where = "";
    var items = MENU.map(function (m) {
      var subs = m[3] || [], sub = subs.filter(function (s) { return s[1] === page; })[0], open = m[1] === page || !!sub;
      if (open) { where = m[0] + (sub ? " / " + sub[0] : ""); }
      // on a phone the menu closes after a choice, but stays open to show the pages of a group
      function entry(id, cls) { return { type: "button", "class": cls, onclick: function () { if (cls.indexOf("x-group") < 0 || !subs.length) { menu.classList.remove("open"); } show(id); }, onmouseenter: function () { if (!cache[id] && id !== "traffic") { load(id, true); } } }; }
      var first = m[1] || subs[0][1];
      return h("div", {}, h("button", entry(first, "x-group" + (open ? " open" : "")), icon(m[2]), m[0]),
        open && subs.length ? h("div", { "class": "x-subs" }, subs.map(function (s) { return h("button", entry(s[1], s[1] === page ? "current" : ""), s[0]); })) : null);
    });
    var bar = h("button", { type: "button", "class": "x-bar", "aria-expanded": menu.classList.contains("open") }, icon("M4 7h16M4 12h16M4 17h16"), where);
    bar.onclick = function () { bar.setAttribute("aria-expanded", menu.classList.toggle("open")); };
    menu.replaceChildren.apply(menu, [bar].concat(items));
  }

  menu = h("nav", { "class": "x-menu" }); view = h("main", { "class": "x-view" }); toast = h("div", { "class": "x-toast", role: "status" });
  root.append(menu, view); document.body.append(toast);
  var info = h("span", {});
  document.body.append(h("footer", { "class": "x-footer" }, info));

  // the rings in the header lead to the status page
  var rings = document.querySelector(".topbar-rings");
  if (rings) { rings.removeAttribute("data-toggle"); rings.removeAttribute("data-remote"); rings.onclick = function () { show("status"); }; }

  // the user name opens the menu too, not only the arrow next to it
  $("#logged .btn").first().on("click", function (e) { e.stopPropagation(); $("#logged .dropdown-toggle").dropdown("toggle"); });

  var saved = sessionStorage.getItem("page");
  show(saved && MENU.some(function (m) { return m[1] === saved || (m[3] || []).some(function (s) { return s[1] === saved; }); }) ? saved : "dashboard");
  window.addEventListener("resize", drawCharts);
  live(); setTimeout(live, 1000);
  setInterval(function () {
    if (document.hidden || !page) { return; }
    live(); loadPast();
    if (++ticks % 3 === 0 && REFRESH[page]) { load(page, true); }
  }, 5000);
})();

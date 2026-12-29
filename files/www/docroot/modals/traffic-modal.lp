--pretranslated: do not change this file
-- Custom modal (added 2026-12-29)
gettext.textdomain('webui-core')

local ui_helper = require("web.ui_helper")
local post_helper = require("web.post_helper")
local message_helper = require("web.uimessage_helper")
local st = require("custom_stats")
local session = ngx.ctx.session
if not session or not session:hasAccess("/modals/traffic-modal.lp") then
  ngx.exit(ngx.HTTP_FORBIDDEN)
end
local TABLE = '<table class="table table-striped table-condensed"><tbody>'

if ngx.req.get_uri_args().data == "1" then
  local rx, tx = st.wan()
  ngx.update_time()
  -- names are already reduced to safe characters by the data source
  ngx.print(string.format("%.3f %.0f %.0f\n", ngx.now(), rx, tx), st.get("rpc.xcustom.conns"))
  ngx.exit(ngx.HTTP_OK)
end
ngx.print(ui_helper.createHeader("Traffic", false, false))
ngx.print([==[<div class="modal-body no-save update">
<legend>Internet <span id="xt-now"></span></legend>
<canvas id="xt-graph" width="780" height="180" style="width:100%"></canvas>
<p><i style="display:inline-block;width:10px;height:10px;background:#2ecc8f !important"></i> down &nbsp; <i style="display:inline-block;width:10px;height:10px;background:#f0a030 !important"></i> up &nbsp; (refreshes every 5 seconds)</p>
<legend>Devices</legend>
<table class="table table-striped table-condensed"><thead><tr><th>Device</th><th>IP address</th><th>TCP</th><th>UDP</th><th>Down</th><th>Up</th><th>Down total</th><th>Up total</th></tr></thead><tbody id="xt-dev"></tbody></table>
<p>Totals cover currently open connections only. Speeds are approximate.</p>
</div>
<script>
(function () {
  var prev = null, hist = [];
  function mbit(b) { return (Math.max(b, 0) * 8 / 1e6).toFixed(1) + " Mbit/s"; }
  function size(b) { return b >= 1073741824 ? (b / 1073741824).toFixed(2) + " GB" : (b / 1048576).toFixed(1) + " MB"; }
  function draw() {
    var c = document.getElementById("xt-graph"), g = c.getContext("2d"), max = 1, i;
    for (i = 0; i < hist.length; i++) { max = Math.max(max, hist[i][0] * 8 / 1e6, hist[i][1] * 8 / 1e6); }
    max *= 1.1;
    g.clearRect(0, 0, c.width, c.height);
    g.font = "12px sans-serif";
    for (i = 0; i <= 4; i++) {
      var y = 10 + i * 40;
      g.strokeStyle = "rgba(128,128,128,.3)"; g.lineWidth = 1;
      g.beginPath(); g.moveTo(50, y); g.lineTo(c.width, y); g.stroke();
      g.fillStyle = "#999"; g.fillText((max * (4 - i) / 4).toFixed(max < 10 ? 1 : 0), 5, y + 4);
    }
    ["#2ecc8f", "#f0a030"].forEach(function (color, s) {
      g.strokeStyle = color; g.lineWidth = 2; g.beginPath();
      hist.forEach(function (h, n) {
        var x = 50 + n * (c.width - 55) / 59, y = 170 - h[s] * 8 / 1e6 / max * 160;
        if (n) { g.lineTo(x, y); } else { g.moveTo(x, y); }
      });
      g.stroke();
    });
  }
  function show(text) {
    var lines = text.split("\n"), h = lines[0].split(" ").map(Number), cur = { t: h[0], rx: h[1], tx: h[2], dev: {} };
    if (!(cur.t > 0)) { return; }
    var dt = prev ? cur.t - prev.t : 0, body = $("#xt-dev").empty(), list = [];
    lines.slice(1).forEach(function (l) {
      var f = l.split(" ");
      if (f.length !== 8) { return; }
      var d = { ip: f[1], name: f[2] === "*" ? f[0] : f[2], tcp: f[3], udp: f[4], down: +f[6], up: +f[7] }, o = prev && prev.dev[f[0]];
      d.vd = o && dt > 0 ? Math.max(d.down - o.down, 0) / dt : 0;
      d.vu = o && dt > 0 ? Math.max(d.up - o.up, 0) / dt : 0;
      cur.dev[f[0]] = d; list.push(d);
    });
    list.sort(function (a, b) { return (b.vd + b.vu) - (a.vd + a.vu) || (b.down + b.up) - (a.down + a.up); });
    list.forEach(function (d) {
      var tr = $("<tr>");
      [d.name, d.ip, d.tcp, d.udp, mbit(d.vd), mbit(d.vu), size(d.down), size(d.up)].forEach(function (v) { $("<td>").text(v).appendTo(tr); });
      body.append(tr);
    });
    if (dt > 0) {
      var r = [Math.max(cur.rx - prev.rx, 0) / dt, Math.max(cur.tx - prev.tx, 0) / dt];
      hist.push(r);
      if (hist.length > 60) { hist.shift(); }
      $("#xt-now").text("- down " + mbit(r[0]) + ", up " + mbit(r[1]));
    }
    draw();
    prev = cur;
  }
  function poll() {
    if (!document.getElementById("xt-graph")) { return; }
    $.ajax({ url: "/modals/traffic-modal.lp?data=1&auto_update=true", dataType: "text", cache: false, timeout: 10000, global: false })
      .done(function (t) {
        if (!document.getElementById("xt-graph")) { return; }
        show(t);
        window.setTimeout(poll, prev && !hist.length ? 2000 : 5000);
      });
  }
  poll();
})();
</script>]==])
ngx.print(ui_helper.createFooter())

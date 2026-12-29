--pretranslated: do not change this file
-- Custom modal (added 2026-12-29)
gettext.textdomain('webui-core')

local ui_helper = require("web.ui_helper")
local post_helper = require("web.post_helper")
local message_helper = require("web.uimessage_helper")
local st = require("custom_stats")
local session = ngx.ctx.session
if not session or not session:hasAccess("/modals/sysstatus-modal.lp") then
  ngx.exit(ngx.HTTP_FORBIDDEN)
end
local TABLE = '<table class="table table-striped table-condensed"><tbody>'

-- numbers for the rings in the page header
if ngx.req.get_uri_args().data == "1" then
  ngx.print(table.concat({ st.load() }, " "))
  ngx.exit(ngx.HTTP_OK)
end

local cpu = st.rates().cpu
local mem = st.readfile("/proc/meminfo") or ""
local function mb(k) return (tonumber(mem:match(k .. ":%s*(%d+)")) or 0) / 1024 end
local load = (st.readfile("/proc/loadavg") or ""):match("^(%S+ %S+ %S+)") or "?"
local count = tonumber(st.readfile("/proc/sys/net/netfilter/nf_conntrack_count") or "") or 0
local max = tonumber(st.readfile("/proc/sys/net/netfilter/nf_conntrack_max") or "") or 0
local s = tonumber((st.readfile("/proc/uptime") or ""):match("^%d+")) or 0

ngx.print(ui_helper.createHeader("System Status", false, true))
ngx.print('<div class="modal-body update">' .. TABLE)
ngx.print(st.row("CPU usage", cpu .. "%"))
ngx.print(st.row("Load average (1/5/15 min)", load))
ngx.print(st.row("RAM", string.format("%.0f MB total, %.0f MB available", mb("MemTotal"), mb("MemAvailable"))))
ngx.print(st.row("RAM held by the kernel", string.format("%.0f MB", mb("SUnreclaim"))))
ngx.print(st.row("Conntrack", string.format("%.0f / %.0f (%.0f%%)", count, max, max > 0 and count * 100 / max or 0)))
ngx.print(st.row("Uptime", string.format("%dd %dh %dm", math.floor(s / 86400), math.floor(s % 86400 / 3600), math.floor(s % 3600 / 60))))
ngx.print('</tbody></table>')
ngx.print('<p>A load of about 2 is normal here: two waiting kernel tasks are always counted. Watch the CPU usage instead.</p>')
ngx.print('</div>')
ngx.print(ui_helper.createFooter())

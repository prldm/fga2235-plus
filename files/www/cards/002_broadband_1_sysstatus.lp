--pretranslated: do not change this file
-- Custom card (added 2026-12-29)
gettext.textdomain('webui-core')

local ui_helper = require("web.ui_helper")
local st = require("custom_stats")
local session = ngx.ctx.session
if not session or not session:hasAccess("/modals/sysstatus-modal.lp") then
  return
end

local rows = {}
local function row(text, light)
  rows[#rows + 1] = { "<div style=\"clear:both\">", ui_helper.createSimpleLight(nil, st.esc(text), { light = { class = light or "green" } }), "</div>" }
end

local cpu = st.rates().cpu
row(string.format("CPU: %d%%", cpu), cpu >= 90 and "red" or cpu >= 70 and "orange")

local mem = st.readfile("/proc/meminfo") or ""
local total = tonumber(mem:match("MemTotal:%s*(%d+)")) or 0
local avail = tonumber(mem:match("MemAvailable:%s*(%d+)")) or 0
local pct = total > 0 and math.floor((total - avail) * 100 / total) or 0
row(string.format("RAM: %d%% (%.0f MB available)", pct, avail / 1024), pct >= 93 and "red" or pct >= 85 and "orange")

local count = tonumber(st.readfile("/proc/sys/net/netfilter/nf_conntrack_count") or "") or 0
local max = tonumber(st.readfile("/proc/sys/net/netfilter/nf_conntrack_max") or "") or 0
local ct = max > 0 and count * 100 / max or 0
row(string.format("Conntrack: %.0f/%.0f", count, max), ct >= 90 and "red" or ct >= 70 and "orange")

local s = tonumber((st.readfile("/proc/uptime") or ""):match("^%d+")) or 0
local d, h, m = math.floor(s / 86400), math.floor(s % 86400 / 3600), math.floor(s % 3600 / 60)
row("Uptime: " .. (d > 0 and d .. "d " or "") .. h .. "h " .. m .. "m")

ngx.print('<div class="span3"><div class="smallcard">')
ngx.print(ui_helper.createCardHeader("System Status", "/modals/sysstatus-modal.lp"))
ngx.print('<div class="content">')
ngx.print(rows)
ngx.print('</div></div></div>')

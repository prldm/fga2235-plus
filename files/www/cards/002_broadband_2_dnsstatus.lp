--pretranslated: do not change this file
-- Custom card (added 2026-12-29)
gettext.textdomain('webui-core')

local ui_helper = require("web.ui_helper")
local st = require("custom_stats")
local session = ngx.ctx.session
if not session or not session:hasAccess("/modals/dnsstatus-modal.lp") then
  return
end

local rows = {}
local function row(text, light)
  rows[#rows + 1] = { "<div style=\"clear:both\">", ui_helper.createSimpleLight(nil, st.esc(text), { light = { class = light or "green" } }), "</div>" }
end

local general = st.dnsservers()
for i = 1, math.min(#general, 2) do
  local ms = st.dnstime(general[i].value)
  row(general[i].value .. (ms and ": " .. ms .. " ms" or ": no answer"), not ms and "red")
end
local own = st.get("uci.dhcp.dnsmasq.@dnsmasq.noresolv") == "1" and #general > 0
row(own and "Telekom DNS not used" or "Telekom DNS in use", not own and "orange")
local rebind = st.get("uci.dhcp.dnsmasq.@dnsmasq.rebind_protection") == "1"
row("Rebind protection " .. (rebind and "on" or "off"), not rebind and "off")

ngx.print('<div class="span3"><div class="smallcard">')
ngx.print(ui_helper.createCardHeader("DNS Status", "/modals/dnsstatus-modal.lp"))
ngx.print('<div class="content">')
ngx.print(rows)
ngx.print('</div></div></div>')

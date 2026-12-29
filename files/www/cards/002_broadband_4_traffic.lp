--pretranslated: do not change this file
-- Custom card (added 2026-12-29)
gettext.textdomain('webui-core')

local ui_helper = require("web.ui_helper")
local st = require("custom_stats")
local session = ngx.ctx.session
if not session or not session:hasAccess("/modals/traffic-modal.lp") then
  return
end

local rows = {}
local function row(text, light)
  rows[#rows + 1] = { "<div style=\"clear:both\">", ui_helper.createSimpleLight(nil, st.esc(text), { light = { class = light or "green" } }), "</div>" }
end

local r = st.rates()
local rx, tx = st.wan()
row("Down: " .. st.mbit(r.down))
row("Up: " .. st.mbit(r.up))
row("Received: " .. st.bytes(rx))
row("Sent: " .. st.bytes(tx))

ngx.print('<div class="span3"><div class="smallcard">')
ngx.print(ui_helper.createCardHeader("Traffic", "/modals/traffic-modal.lp"))
ngx.print('<div class="content">')
ngx.print(rows)
ngx.print('</div></div></div>')

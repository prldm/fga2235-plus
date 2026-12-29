--pretranslated: do not change this file
-- Custom card (added 2026-12-29)
gettext.textdomain('webui-core')

local ui_helper = require("web.ui_helper")
local st = require("custom_stats")
local session = ngx.ctx.session
if not session or not session:hasAccess("/modals/services-modal.lp") then
  return
end

local rows = {}
local function row(text, light)
  rows[#rows + 1] = { "<div style=\"clear:both\">", ui_helper.createSimpleLight(nil, st.esc(text), { light = { class = light or "green" } }), "</div>" }
end

local down, on, n = {}, 0, 0
for name, state in st.get("rpc.xcustom.running"):gmatch("(%S+)=(%d)") do
  n = n + 1
  if state ~= "1" then down[#down + 1] = name end
end
row(n == 0 and "Essential: no data" or #down == 0 and "Essential: all running" or "Stopped: " .. table.concat(down, ", "),
  (n == 0 or #down > 0) and "red")
for _, s in ipairs({ "svc_lte_doctor", "svc_datausage", "svc_datanotify", "svc_l2tp" }) do
  if st.get("rpc.xcustom." .. s) == "1" then on = on + 1 end
end
row("Optional running: " .. on .. "/4", on == 0 and "off")

ngx.print('<div class="span3"><div class="smallcard">')
ngx.print(ui_helper.createCardHeader("Services", "/modals/services-modal.lp"))
ngx.print('<div class="content">')
ngx.print(rows)
ngx.print('</div></div></div>')

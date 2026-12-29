--pretranslated: do not change this file
-- Custom card (added 2026-12-29)
gettext.textdomain('webui-core')

local ui_helper = require("web.ui_helper")
local st = require("custom_stats")
local session = ngx.ctx.session
if not session or not session:hasAccess("/modals/optical-modal.lp") then
  return
end

local rows = {}
local function row(text, light)
  rows[#rows + 1] = { "<div style=\"clear:both\">", ui_helper.createSimpleLight(nil, st.esc(text), { light = { class = light or "green" } }), "</div>" }
end

local p = "rpc.gpon.trsv.info."
local rx = tonumber(st.get(p .. "status.DS_Rx_RSSI"))
local tx = tonumber(st.get(p .. "status.US_TX_Power"))
local temp = tonumber(st.get(p .. "status.Temperature"))
local up = st.get("rpc.optical.Interface.1.Status")
row("Link: " .. (up ~= "" and up or "unknown"), up ~= "Up" and "red")
row(rx and string.format("Received: %.1f dBm", rx) or "Received: no data",
  (not rx or rx < -27 or rx > -8) and "red" or rx < -25 and "orange")
row(tx and string.format("Sent: %.1f dBm", tx) or "Sent: no data", st.get(p .. "alarms.tx_power") ~= "Normal" and "orange")
row(temp and string.format("Module: %.0f °C", temp) or "Module: no data", st.get(p .. "alarms.dev_temp") ~= "Normal" and "orange")

ngx.print('<div class="span3"><div class="smallcard">')
ngx.print(ui_helper.createCardHeader("Optical Signal", "/modals/optical-modal.lp"))
ngx.print('<div class="content">')
ngx.print(rows)
ngx.print('</div></div></div>')

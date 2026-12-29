--pretranslated: do not change this file
-- Custom modal (added 2026-12-29)
gettext.textdomain('webui-core')

local ui_helper = require("web.ui_helper")
local post_helper = require("web.post_helper")
local message_helper = require("web.uimessage_helper")
local st = require("custom_stats")
local session = ngx.ctx.session
if not session or not session:hasAccess("/modals/optical-modal.lp") then
  ngx.exit(ngx.HTTP_FORBIDDEN)
end
local TABLE = '<table class="table table-striped table-condensed"><tbody>'

local p, o = "rpc.gpon.trsv.info.", "rpc.optical.Interface.1."
local function num(path, fmt, scale)
  local n = tonumber(st.get(path))
  return n and string.format(fmt, n * (scale or 1)) or "no data"
end
ngx.print(ui_helper.createHeader("Optical Signal", false, true))
ngx.print('<div class="modal-body update"><legend>Signal</legend>' .. TABLE)
ngx.print(st.row("Link", st.get(o .. "Status")))
ngx.print(st.row("Received power", num(p .. "status.DS_Rx_RSSI", "%.2f dBm")))
ngx.print(st.row("Router limits (received)", num(o .. "LowerOpticalThreshold", "%.1f", 0.001) .. " to " .. num(o .. "UpperOpticalThreshold", "%.1f dBm", 0.001)))
ngx.print(st.row("Sent power", num(p .. "status.US_TX_Power", "%.2f dBm")))
ngx.print(st.row("Router limits (sent)", num(o .. "LowerTransmitPowerThreshold", "%.1f", 0.001) .. " to " .. num(o .. "UpperTransmitPowerThreshold", "%.1f dBm", 0.001)))
ngx.print('</tbody></table><legend>Module</legend>' .. TABLE)
ngx.print(st.row("Temperature", num(p .. "status.Temperature", "%.1f °C")))
ngx.print(st.row("Voltage", num(p .. "status.VCC", "%.2f V")))
ngx.print(st.row("Laser bias current", num(p .. "status.US_Tx_BIAS", "%.1f mA")))
ngx.print(st.row("Line rate (down / up)", num(p .. "status.DS_Bitrate", "%.0f") .. " / " .. num(p .. "status.US_Bitrate", "%.0f Mbit/s")))
ngx.print('</tbody></table><legend>Alarms and errors</legend>' .. TABLE)
for _, a in ipairs({ { "rx_rssi", "Received power" }, { "tx_power", "Sent power" }, { "dev_temp", "Temperature" }, { "dev_vcc", "Voltage" }, { "laser_bias", "Laser bias" } }) do
  ngx.print(st.row(a[2] .. " alarm", st.get(p .. "alarms." .. a[1])))
end
ngx.print(st.row("Receive errors", st.get(o .. "Stats.ErrorsReceived")))
ngx.print('</tbody></table></div>')
ngx.print(ui_helper.createFooter())

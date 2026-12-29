--pretranslated: do not change this file
-- Custom modal (added 2026-12-29)
gettext.textdomain('webui-core')

local ui_helper = require("web.ui_helper")
local post_helper = require("web.post_helper")
local message_helper = require("web.uimessage_helper")
local st = require("custom_stats")
local session = ngx.ctx.session
if not session or not session:hasAccess("/modals/services-modal.lp") then
  ngx.exit(ngx.HTTP_FORBIDDEN)
end
local TABLE = '<table class="table table-striped table-condensed"><tbody>'

local list = {
  { "svc_lte_doctor", "LTE Doctor", "Logs LTE stick signal. Not needed without an LTE stick." },
  { "svc_datausage", "Data usage monitor", "Counts data use for monthly limits." },
  { "svc_datanotify", "Data usage notifier", "Sends warnings about data limits." },
  { "svc_l2tp", "L2TP daemon", "Only needed for the built-in L2TP VPN server." },
}
local mapParams, mapValid = {}, {}
for _, s in ipairs(list) do
  mapParams[s[1]] = "rpc.xcustom." .. s[1]
  mapValid[s[1]] = post_helper.validateBoolean
end
local content = post_helper.handleQuery(mapParams, mapValid)

ngx.print(ui_helper.createHeader("Services", false, false))
ngx.print('<div class="modal-body update"><form class="form-horizontal" method="post" action="modals/services-modal.lp"><fieldset>')
ngx.print(ui_helper.createMessages(message_helper.popMessages()))
ngx.print('<legend>Optional services</legend>')
for _, s in ipairs(list) do
  ngx.print(ui_helper.createSwitch(s[2], s[1], content[s[1]]))
  ngx.print('<p style="margin:-12px 0 18px 180px">' .. s[3] .. '</p>')
end
ngx.print('<p>The setting is kept after a restart. UPnP, file sharing, DLNA and CWMP have their own cards.</p>')
ngx.print('</fieldset></form><legend>Essential services (status only)</legend>' .. TABLE)
for name, state in st.get("rpc.xcustom.running"):gmatch("(%S+)=(%d)") do
  ngx.print(st.row(st.esc(name), state == "1" and "running" or "stopped"))
end
ngx.print('</tbody></table></div>')
ngx.print(ui_helper.createFooter())

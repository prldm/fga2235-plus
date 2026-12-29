--pretranslated: do not change this file
-- Custom Telekom-Hotspot on/off modal (added 2026-12-29)
-- Writes only the admin_state of ap4 (wl0_2) and ap5 (wl1_2).
gettext.textdomain('webui-core')

local proxy = require("datamodel")
local ui_helper = require("web.ui_helper")
local post_helper = require("web.post_helper")
local message_helper = require("web.uimessage_helper")
local session = ngx.ctx.session
if not session or not session:hasAccess("/modals/hotspot-modal.lp") then
  ngx.exit(ngx.HTTP_FORBIDDEN)
end

local function get(path)
  local r = proxy.get(path)
  return r and r[1] and string.untaint(r[1].value) or ""
end

ngx.print(ui_helper.createHeader("Telekom Hotspot", false, false))
ngx.print('<div class="modal-body update">')

-- Never touch these networks if they are not the hotspot any more
if get("uci.wireless.wifi-iface.@wl0_2.network") == "hotspot" and
   get("uci.wireless.wifi-iface.@wl1_2.network") == "hotspot" then

  local mapParams = {
    hotspot_state = "rpc.wireless.ap.@ap4.admin_state",
    hotspot_state_5g = "rpc.wireless.ap.@ap5.admin_state",
  }
  local mapValid = {
    hotspot_state = post_helper.validateBoolean,
    -- 5GHz always follows the single switch
    hotspot_state_5g = function(value, object, key)
      object[key] = object.hotspot_state
      return post_helper.validateBoolean(object[key], object, key)
    end,
  }
  local content = post_helper.handleQuery(mapParams, mapValid)
  local on24 = string.untaint(content.hotspot_state) == "1"
  local on5 = string.untaint(content.hotspot_state_5g) == "1"

  ngx.print('<form class="form-horizontal" method="post" action="modals/hotspot-modal.lp"><fieldset>')
  ngx.print(ui_helper.createMessages(message_helper.popMessages()))
  ngx.print('<legend>Telekom-Hotspot network</legend>')
  ngx.print(ui_helper.createSwitch("Hotspot enabled", "hotspot_state", (on24 or on5) and "1" or "0"))
  ngx.print('<p>Switches the public Telekom-Hotspot network on both bands. ' ..
            'Your own Wi-Fi may drop for a few seconds after saving. ' ..
            'Telekom can switch it back on remotely.</p>')
  ngx.print('</fieldset></form>')
else
  ngx.print('<p>No Telekom-Hotspot network found on this router.</p>')
end

ngx.print('</div>')
ngx.print(ui_helper.createFooter())

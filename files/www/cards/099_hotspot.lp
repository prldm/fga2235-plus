--pretranslated: do not change this file
-- Custom Telekom-Hotspot card (added 2026-12-29)
gettext.textdomain('webui-core')

local proxy = require("datamodel")
local ui_helper = require("web.ui_helper")
local session = ngx.ctx.session
if not session or not session:hasAccess("/modals/hotspot-modal.lp") then
  return
end

local function get(path)
  local r = proxy.get(path)
  return r and r[1] and string.untaint(r[1].value) or ""
end

-- Only show the card while these are really the hotspot networks
if get("uci.wireless.wifi-iface.@wl0_2.network") ~= "hotspot" or
   get("uci.wireless.wifi-iface.@wl1_2.network") ~= "hotspot" then
  return
end

local function light(band, ap)
  local on = get("rpc.wireless.ap.@" .. ap .. ".admin_state") == "1"
  return ui_helper.createSimpleLight(nil, band .. (on and " enabled" or " disabled"),
    { light = { class = on and "green" or "off" } })
end

ngx.print('<div class="span3"><div class="smallcard">')
ngx.print(ui_helper.createCardHeader("Telekom Hotspot", "/modals/hotspot-modal.lp"))
ngx.print('<div class="content">')
ngx.print(light("2.4GHz", "ap4"))
ngx.print(light("5GHz", "ap5"))
ngx.print('</div></div></div>')

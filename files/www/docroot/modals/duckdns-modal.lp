--pretranslated: do not change this file
-- Custom modal (added 2026-12-29)
gettext.textdomain('webui-core')

local lp = require("web.lp")
local proxy = require("datamodel")
local ui_helper = require("web.ui_helper")
local post_helper = require("web.post_helper")
local message_helper = require("web.uimessage_helper")
local content_helper = require("web.content_helper")
local st = require("custom_stats")
local session = ngx.ctx.session
if not session or not session:hasAccess("/modals/duckdns-modal.lp") then
  ngx.exit(ngx.HTTP_FORBIDDEN)
end
local untaint = string.untaint
local V4, V6 = "uci.ddns.service.@duckdns_ipv4.", "uci.ddns.service.@duckdns_ipv6."

local function plain(value)
  return value and untaint(value) or ""
end

-- One name and one token, stored for both address families.
-- The keys with "ddns_password" in them are sent encrypted by the browser.
local mapParams = {
  duck_ipv4 = V4 .. "enabled",
  duck_ipv6 = V6 .. "enabled",
  duck_domain = V4 .. "domain",
  duck_domain6 = V6 .. "domain",
  duck_lookup = V4 .. "lookup_host",
  duck_lookup6 = V6 .. "lookup_host",
  ddns_password = V4 .. "password",
  ddns_password6 = V6 .. "password",
}

local function getName(object)
  return (plain(object.duck_domain):lower():gsub("%s", ""):gsub("%.duckdns%.org$", ""))
end

local function enabled(object)
  return plain(object.duck_ipv4) == "1" or plain(object.duck_ipv6) == "1"
end

local function copyName(suffix)
  return function(value, object, key)
    local name = getName(object)
    object[key] = name ~= "" and name .. suffix or ""
    return true
  end
end

local mapValid = {
  duck_ipv4 = post_helper.validateBoolean,
  duck_ipv6 = post_helper.validateBoolean,
  duck_domain = function(value, object, key)
    local name = getName(object)
    if (name ~= "" or enabled(object)) and
       (#name > 63 or not name:match("^%w[%w%-]*$") or name:match("%-$")) then
      return nil, "Enter your DuckDNS name, for example myhome or myhome.duckdns.org."
    end
    object[key] = name
    return true
  end,
  duck_domain6 = copyName(""),
  duck_lookup = copyName(".duckdns.org"),
  duck_lookup6 = copyName(".duckdns.org"),
  ddns_password = function(value, object, key)
    local token = plain(value)
    if token == "********" then
      object[key] = nil
      return true
    end
    if token == "" and not enabled(object) then
      return true
    end
    if not token:match("^%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x$") then
      return nil, "Enter the token shown on duckdns.org, for example 1a2b3c4d-1a2b-1a2b-1a2b-1a2b3c4d5e6f."
    end
    return true
  end,
  ddns_password6 = function(value, object, key)
    local token = plain(object.ddns_password)
    object[key] = token ~= "" and token ~= "********" and token or nil
    return true
  end,
}

-- If the token cannot be decrypted, save nothing instead of silently keeping the old one
local action
if ngx.var.request_method == "POST" then
  local postargs = ngx.req.get_post_args()
  action = plain(postargs.action)
  local value = plain(postargs.ddns_password)
  if action == "SAVE" and value ~= "" then
    local raw = #value % 32 == 0 and value:match("^%x+$") and
      value:gsub("(..)", function(h) return string.char(tonumber(h, 16)) end)
    local key = session:retrieve("session_key")
    if not raw or not key or not require("lcrypto").decrypt("AES-256-CBC", key, raw:sub(1, 16), raw:sub(17)) then
      action = "REFRESH"
      message_helper.pushMessage("Nothing was saved: the token could not be decrypted. Sign out, sign in again and save in the same tab.", "error")
      ngx.req.set_body_data("action=REFRESH&CSRFtoken=" .. untaint(ngx.escape_uri(plain(postargs.CSRFtoken))))
    end
  end
end

local content, help = post_helper.handleQuery(mapParams, mapValid)
help = help or {}

-- Result of the last update, from the end of the client's log
local function status(name, on)
  if plain(on) ~= "1" then
    return "off", "disabled"
  end
  local result = { "orange", "waiting for the first check" }
  if action == "SAVE" and not next(help) then
    return "orange", "updating, press refresh data in a few seconds"
  end
  for line in (st.readfile("/var/log/ddns/" .. name .. ".log") or ""):gmatch("[^\n]+") do
    if line:find("not accepted by DDNS Provider", 1, true) then
      result = { "red", "refused by DuckDNS, check the name and the token" }
    elseif line:find("cURL Error", 1, true) then
      result = { "red", "could not reach DuckDNS" }
    elseif line:find("pdate successful", 1, true) then
      result = { "green", "address updated" }
    elseif line:find("(Check Interval)", 1, true) and result[1] == "orange" then
      result = { "green", "address is up to date" }
    elseif line:find("last update:", 1, true) then
      result = { "orange", "updating" }
    end
  end
  return result[1], result[2]
end

local function light(label, name, on)
  local color, text = status(name, on)
  return ui_helper.createLight(label, nil, text, { light = { class = color } })
end

ngx.print(ui_helper.createHeader(T"WAN services", false, true))
ngx.print('<div class="modal-body update"><form class="form-horizontal" method="post" action="modals/duckdns-modal.lp">')
ngx.print(ui_helper.createMessages(message_helper.popMessages()))
lp.setpath("/www/snippets/")
lp.include("tabs-wanservices.lp")
ngx.print('<fieldset><legend>DuckDNS account</legend>')
ngx.print(ui_helper.createInputText("Domain", "duck_domain", content.duck_domain, { input = { placeholder = "myhome.duckdns.org" } }, help.duck_domain))
ngx.print(ui_helper.createInputPassword("Token", "ddns_password", content.ddns_password, nil, help.ddns_password))
ngx.print('</fieldset><fieldset><legend>IPv4</legend>')
ngx.print(light("Status", "duckdns_ipv4", content.duck_ipv4))
ngx.print(ui_helper.createSwitch("Enabled", "duck_ipv4", content.duck_ipv4))
ngx.print('</fieldset><fieldset><legend>IPv6</legend>')
ngx.print(light("Status", "duckdns_ipv6", content.duck_ipv6))
ngx.print(ui_helper.createSwitch("Enabled", "duck_ipv6", content.duck_ipv6))
ngx.print('<p>The IPv6 address is that of the router itself, not of the devices behind it.</p>')
ngx.print('</fieldset></form></div>')
ngx.print(ui_helper.createFooter())
ngx.print([[<script>
$("#modal-no-change").hide();
$("#modal-changes").show();
</script>]])

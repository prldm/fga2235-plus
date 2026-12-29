-- Data source of the web UI (ajax/app.lua): one small JSON answer per page.
-- GET ?page=<id> returns cards, GET ?page=live returns raw counters,
-- GET ?page=history&days=1|7 returns the points of the charts, POST changes a setting.
-- A card has a title and some of:
--   kv      label, value rows. A value is a string or { t = text, s = "on|off|warn|bad" }
--   cols    + rows: a plain table
--   form    fields with a Save button
--   list    fields of a table whose rows can be added, edited and deleted
--   charts  what to draw: speed, rx, temp; live = true: the last five minutes too
--   actions buttons { name, label, confirm }
-- A POST builds the same page again and only accepts what is on the card it names, so
-- the browser can never write a setting that is not offered here.
local proxy = require("datamodel")
local json = require("dkjson")
-- loaded together with this file, so that a change of it needs no restart either
local st = dofile("/www/lua/custom_stats.lua")
local random_key = require("web.post_helper").getRandomKey
local untaint, format = string.untaint, string.format
local get, readfile = st.get, st.readfile

-- Functions stay on the server
local function strip(t)
  for k, v in pairs(t) do
    if type(v) == "function" then t[k] = nil elseif type(v) == "table" then strip(v) end
  end
  return t
end

local function send(data)
  ngx.header.content_type = "application/json"
  ngx.print(json.encode(strip(data)))
  ngx.exit(ngx.HTTP_OK)
end

-- Object tree below a path: { ["1"] = { param = value, ["sub.param"] = value, _id = "@1" } }
local function tree(base)
  local out = {}
  for _, v in ipairs(proxy.get(base) or {}) do
    local id, key, rest = (untaint(v.path) .. untaint(v.param)):sub(#base + 1):match("^(@?([^.]+))%.(.+)$")
    if key then
      out[key] = out[key] or { _id = id }
      out[key][rest] = untaint(v.value)
    end
  end
  return out
end

local function sorted(list, key)
  local out = {}
  for _, v in pairs(list) do out[#out + 1] = v end
  table.sort(out, function(a, b) return tostring(a[key]) < tostring(b[key]) end)
  return out
end

local function state(on, yes, no)
  on = on == true or on == "1"
  return { t = on and (yes or "Enabled") or (no or "Disabled"), s = on and "on" or "off" }
end

local function duration(s)
  s = tonumber(s) or 0
  local d, h, m = math.floor(s / 86400), math.floor(s % 86400 / 3600), math.floor(s % 3600 / 60)
  return (d > 0 and d .. "d " or "") .. h .. "h " .. m .. "m"
end

local function number(path, fmt)
  local n = tonumber(get(path))
  return n and format(fmt, n) or "no data"
end

-- ---- checks: return an error text, or nil when the value is good
local function ip2num(ip)
  local a, b, c, d = (ip or ""):match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
  a, b, c, d = tonumber(a), tonumber(b), tonumber(c), tonumber(d)
  if a and a < 256 and b < 256 and c < 256 and d < 256 then return ((a * 256 + b) * 256 + c) * 256 + d end
end

local function num2ip(n)
  return format("%.0f.%.0f.%.0f.%.0f", math.floor(n / 16777216), math.floor(n / 65536) % 256, math.floor(n / 256) % 256, n % 256)
end

local function ip4(v) if not ip2num(v) then return "enter an IPv4 address" end end
local function ip6(v) if not v:match("^[%x:]+:[%x:%.]*$") then return "enter an IPv6 address" end end
local function net4(v)
  local ip, bits = v:match("^([^/]+)/?(%d*)$")
  if not ip2num(ip) or (tonumber(bits) or 0) > 32 then return "enter an IPv4 address or subnet" end
end
local function net6(v)
  local ip, bits = v:match("^([^/]+)/?(%d*)$")
  if not ip or ip6(ip) or (tonumber(bits) or 0) > 128 then return "enter an IPv6 address or subnet" end
end
local function mask(v)
  local n = ip2num(v)
  local hosts = n and 4294967296 - n
  if not n or n == 0 or 2 ^ math.floor(math.log(hosts) / math.log(2) + 0.5) ~= hosts then return "enter a subnet mask" end
end
local function mac(v) if not v:match("^%x%x:%x%x:%x%x:%x%x:%x%x:%x%x$") then return "enter it like 00:11:22:33:44:55" end end
local function ports(v)
  local a, b = v:match("^(%d+)[:%-]?(%d*)$")
  a, b = tonumber(a), tonumber(b)
  if not a or a < 1 or a > 65535 or (b and (b < a or b > 65535)) then return "enter a port or a range like 8000:8010" end
end
local function name(v) if #v > 63 or v:find("[^%w%s%-_.]") then return "use letters, numbers, spaces and - _ ." end end
local function host(v) if #v > 253 or v:find("[^%w%-%.:_]") then return "enter a name or an address" end end
local function text(v) if #v > 255 or v:find("[%c]") then return "too long or not plain text" end end
local function num(min, max)
  return function(v)
    local n = v:match("^%d+$") and tonumber(v)
    if not n or n < min or n > max then return format("enter a number from %d to %d", min, max) end
  end
end

-- ---- forms
-- F(path, label, type, extra). Types: switch, select, text, password. Extra:
--   options  choices of a select, or suggestions of a text field
--   check, need (may not be empty), also (paths that get the same value)
--   on, off  values of a switch when not 1 and 0
--   when     { field, value }: only shown then;  more = true: under "Advanced"
--   virtual  not a path: the save function of the card handles it
local function F(path, label, kind, x)
  local f = x or {}
  f.name, f.label, f.type = path, label, kind
  if f.value == nil and not f.virtual then f.value = kind == "password" and "" or get(path) end
  if kind == "switch" and f.on then f.value = f.value == f.on and "1" or "0" end
  -- the page only learns that there is a password, not what it is
  if kind == "password" and not f.virtual then f.set = get(path) ~= "" end
  return f
end

-- Column of a list: param below the row
local function C(param, label, kind, x)
  local f = x or {}
  f.name, f.label, f.type = param, label, kind
  return f
end

local function allowed(value, options)
  for _, o in ipairs(options) do
    if o[1] == value then return true end
  end
end

-- Puts checked values in set, returns an error text when one is wrong
local function collect(fields, v, base, set)
  for _, f in ipairs(fields) do
    local x = v[f.name]
    local hidden = f.when and v[f.when[1]] ~= nil and v[f.when[1]] ~= f.when[2]
    if x and not hidden and not f.static and not (f.type == "password" and x == "") then
      if f.type ~= "password" then x = x:match("^%s*(.-)%s*$") end
      v[f.name] = x
      if f.type == "switch" then
        x = x == "1" and (f.on or "1") or (f.off or "0")
      elseif f.type == "select" and not allowed(x, f.options) then
        return f.label .. ": choose from the list"
      elseif x == "" and f.need then
        return f.label .. ": may not be empty"
      elseif x ~= "" and (f.check or text)(x) then
        return f.label .. ": " .. (f.check or text)(x)
      end
      if not f.virtual then
        set[base .. f.name] = x
        for _, p in ipairs(f.also or {}) do set[base .. p] = x end
      end
    end
  end
end

-- Writes what is different, returns an error text or nil
local function write(set)
  local changed = {}
  for path, value in pairs(set) do
    if get(path) ~= value then changed[path] = value end
  end
  if not next(changed) then return end
  local ok, errs = proxy.set(changed)
  if not ok then
    local e = type(errs) == "table" and errs[1] and errs[1].errmsg
    return "The router refused it" .. (e and ": " .. untaint(tostring(e)):match("^[^\n]*"):sub(1, 160) or "")
  end
end

local function save_form(card, v)
  local set = {}
  local err = collect(card.form, v, "", set)
  if err then return err end
  if card.save then err = card.save(v, set) end
  return err or write(set)
end

-- ---- lists
-- base ends in "@." when the rows are named, like in the stock pages. Extra:
--   defaults values of a new row, named = true: a new row gets a random name
--   fill(v, set): sets more values of the row
--   filter(row), sort, fixed = true: no adding or deleting
--   add(v), change(row, v), del(row): instead of the usual way
local function L(title, base, fields, x)
  local card = x or {}
  card.title, card.list, card.base, card.candel = title, fields, base, card.del ~= nil
  if not card.items then
    card.items = {}
    for _, r in ipairs(sorted(tree((base:gsub("@%.$", ""))), card.sort or "_id")) do
      if not card.filter or card.filter(r) then
        local v, set = {}, {}
        for _, f in ipairs(fields) do
          if f.type == "password" and (r[f.name] or "") ~= "" then set[f.name] = true end
          v[f.name] = f.type ~= "password" and (r[f.name] or "") or ""
          if f.type == "switch" and f.on then v[f.name] = v[f.name] == f.on and "1" or "0" end
        end
        card.items[#card.items + 1] = { id = r._id, v = v, set = set }
      end
    end
  end
  return card
end

local function row_of(card, id)
  for _, r in ipairs(card.items) do
    if r.id == id then return r end
  end
end

local function save_row(card, id, v)
  local set, row = {}, id ~= "" and row_of(card, id)
  if id ~= "" and not row then return "This row is gone, reload the page" end
  if row and row.fixed or not row and card.fixed then return "This row can not be changed" end
  for _, f in ipairs(card.list) do
    if not row and v[f.name] == nil then v[f.name] = f.value or "" end
  end
  local err = collect(card.list, v, "", set)
  if err then return err end
  if card.unique and v[card.unique] then
    for _, r in ipairs(card.items) do
      if r.id ~= id and r.v[card.unique]:lower() == v[card.unique]:lower() then return v[card.unique] .. " is already in the list" end
    end
  end
  if card.check then err = card.check(v, row) end
  if err then return err end
  if card.fill then card.fill(v, set) end
  if row and card.change then return card.change(row, v) end
  if not row and card.add then return card.add(v) end
  local add = card.base:gsub("@%.$", "")
  local path = add .. id .. "."
  if not row then
    local new = proxy.add(add, card.named and random_key() or nil)
    if not new then return "The router refused the new row" end
    path = add .. (card.base ~= add and "@" or "") .. untaint(tostring(new)) .. "."
    for k, x in pairs(card.defaults or {}) do set[k] = x end
    for k in pairs(set) do
      local sub = k:match("^(.-%.)@%d+%.")
      if sub then proxy.add(path .. sub) end
    end
  end
  -- the switch goes last: the router fails on a new port rule that is turned off before it has a port
  local full, last = {}, {}
  for k, x in pairs(set) do (k == "enabled" and last or full)[path .. k] = x end
  err = write(full) or write(last)
  if err and not row then proxy.del(path) end
  return err
end

local function delete_row(card, id)
  local row = row_of(card, id)
  if not row or row.fixed or card.fixed and not card.del then return "This row can not be deleted" end
  if card.del then return card.del(row) end
  if not proxy.del(card.base:gsub("@%.$", "") .. id .. ".") then return "The router refused to delete it" end
end

-- ---- shared pieces
local APS = { { ap = "ap1", wl = "wl1", radio = "radio_5G" }, { ap = "ap0", wl = "wl0", radio = "radio_2G" } }
local GUESTS = { { ap = "ap3", wl = "wl1_1", radio = "radio_5G" }, { ap = "ap2", wl = "wl0_1", radio = "radio_2G" } }
local LAN, DHCP, DNSMASQ, FW = "uci.network.interface.@lan.", "uci.dhcp.dhcp.@lan.", "uci.dhcp.dnsmasq.@dnsmasq.", "rpc.network.firewall."

local function hosts(all)
  local list = {}
  for _, h in pairs(tree("sys.hosts.host.")) do
    h.num = ip2num(h.IPv4) or 0
    if h.State == "1" or all then list[#list + 1] = h end
  end
  table.sort(list, function(a, b) return a.num < b.num end)
  return list
end

local function hostname(h)
  return h.FriendlyName ~= "" and h.FriendlyName or h.HostName ~= "" and h.HostName or h.MACAddress
end

-- Known devices as suggestions for a text field
local function suggest(param)
  local list = {}
  for _, h in ipairs(hosts()) do
    local value = (h[param] or ""):match("^%S+")
    if value then list[#list + 1] = { value, hostname(h) } end
  end
  return list
end

local function suggest_ports()
  local list = {}
  for label, port in pairs(dofile("/www/lua/portslist_helper.lua")) do list[#list + 1] = { port, (label:gsub("%s*%(.*", "")) } end
  table.sort(list, function(a, b) return tonumber(a[1]) < tonumber(b[1]) end)
  return list
end

local function lan_network()
  local ip, m = ip2num(get(LAN .. "ipaddr")) or 0, ip2num(get(LAN .. "netmask")) or 4294967040
  local size = 4294967296 - m
  return ip - ip % size, size, ip
end

local function in_lan(v)
  local net, size, ip = lan_network()
  local n = ip2num(v)
  if not n or n <= net or n >= net + size - 1 then return "enter an address of your own network" end
  if n == ip then return "this is the address of the router" end
end

local function wan_card()
  local w, w6 = "rpc.network.interface.@wan.", "rpc.network.interface.@wan6."
  local dns = {}
  local general = st.dnsservers()
  for _, s in ipairs(general) do dns[#dns + 1] = s.value end
  local doh, encrypted = st.dohstate(general)
  return { title = "Internet", kv = {
    { "Status", state(get(w .. "up"), "Connected", "Down") },
    { "Protocol", get(w .. "proto"):upper() },
    { "IPv4 address", get(w .. "ipaddr") },
    { "Gateway", get(w .. "nexthop") },
    { "IPv6 address", get(w6 .. "ip6addr") },
    { "IPv6 prefix", get(w6 .. "ip6prefix") },
    { "DNS", doh and { t = doh .. (encrypted and " over HTTPS" or ", not encrypted now"), s = encrypted and "on" or "warn" } or table.concat(dns, ", ") },
    { "Online", duration(get(w .. "uptime")) } } }
end

local function radio_card(clients)
  local rows = {}
  for _, a in ipairs(APS) do
    local r, n = "rpc.wireless.radio.@" .. a.radio .. ".", 0
    for _, h in ipairs(clients) do
      if h.L2Interface == a.wl then n = n + 1 end
    end
    local ssid = get("rpc.wireless.ssid.@" .. a.wl .. ".ssid")
    rows[#rows + 1] = { state(get("rpc.wireless.ssid.@" .. a.wl .. ".oper_state"), ssid, ssid), get(r .. "band"), get(r .. "channel"), get(r .. "channel_width"), tostring(n) }
  end
  return { title = "Wireless", go = "networks", cols = { "SSID", "Band", "Channel", "Width", "Clients" }, rows = rows }
end

local function port_card()
  local list = {}
  for i = 0, 3 do
    local p = "/sys/class/net/eth" .. i .. "/"
    local up = (readfile(p .. "operstate") or ""):match("^up") ~= nil
    list[#list + 1] = { "LAN" .. i + 1, up and ((readfile(p .. "speed") or ""):match("%d+") or "?") .. " Mbit/s" or "down", up }
  end
  return { title = "LAN ports", ports = list }
end

local function notices()
  local rows = {}
  local function add(level, message, go) rows[#rows + 1] = { { t = message, s = level, go = go } } end
  if get("rpc.network.interface.@wan.up") ~= "1" then add("bad", "No internet connection", "wan") end
  local doh, encrypted = st.dohstate(st.dnsservers())
  if doh and not encrypted then add("warn", "DNS over HTTPS does not work, queries are not encrypted now", "wan") end
  if get(DNSMASQ .. "rebind_protection") ~= "1" then add("warn", "DNS rebind protection is off", "wan") end
  for _, f in ipairs(sorted(tree(FW .. "portforward."), "name")) do
    if f.enabled == "1" and f.src == "wan" then add("warn", format("Port %s is open from the internet (%s)", f.src_dport, f.name), "forwarding") end
  end
  if get(FW .. "dmz.enable") == "1" then add("warn", "DMZ is on", "dmz") end
  for _, a in ipairs(APS) do
    if get("rpc.wireless.ap.@" .. a.ap .. ".wps.admin_state") == "1" then add("warn", "WPS is on", "networks") break end
  end
  if #rows == 0 then add("on", "Nothing needs attention") end
  return { title = "Notices", cols = {}, rows = rows }
end

-- ---- wireless
local SECURITY = { { "wpa2-psk", "WPA2" }, { "wpa2-wpa3-psk", "WPA2/WPA3" }, { "wpa3-psk", "WPA3" }, { "wpa-wpa2-psk", "WPA/WPA2 (old devices)" }, { "none", "Open, no password" } }
local WIDTHS = {
  radio_2G = { { "20", "20 MHz" }, { "auto", "Auto (20/40 MHz)" } },
  radio_5G = { { "20", "20 MHz" }, { "20/40", "20/40 MHz" }, { "20/40/80", "20/40/80 MHz" }, { "auto", "Auto (up to 160 MHz)" } } }
local STANDARDS = {
  radio_2G = { { "bgn", "b/g/n (Wi-Fi 4)" }, { "bgnax", "b/g/n/ax (Wi-Fi 6)" } },
  radio_5G = { { "an", "a/n (Wi-Fi 4)" }, { "anac", "a/n/ac (Wi-Fi 5)" }, { "anacax", "a/n/ac/ax (Wi-Fi 6)" } } }
local POWER = { { "100", "100 %" }, { "80", "80 %" }, { "60", "60 %" }, { "40", "40 %" }, { "20", "20 %" }, { "10", "10 %" } }

local function wifi_form(a, guest)
  local ap, r, u = "rpc.wireless.ap.@" .. a.ap .. ".", "rpc.wireless.radio.@" .. a.radio .. ".", "uci.wireless.wifi-ap.@" .. a.ap .. "."
  local cred = "uci.wireless.wifi-ap-credential.@" .. a.ap .. "_credential0."
  local fields = {
    F(ap .. "admin_state", "Enabled", "switch"),
    F("rpc.wireless.ssid.@" .. a.wl .. ".ssid", "Name (SSID)", "text", { need = true, check = function(v) if #v > 32 then return "at most 32 characters" end end }),
    F(ap .. "security.mode", "Security", "select", { options = SECURITY }),
    F("password", "Password", "password", { virtual = true, reveal = true, value = get(ap .. "security.wpa_psk_passphrase") }) }
  local wps = not guest and get(ap .. "wps.admin_state") == "1"
  if not guest then
    fields[#fields + 1] = F(ap .. "wps.admin_state", "WPS", "switch", { hint = "Lets a device join without the password" })
    if wps then
      fields[#fields + 1] = F("pin", "WPS PIN", "text", { virtual = true, value = "", when = { ap .. "wps.admin_state", "1" }, hint = "The PIN shown by the device",
        check = function(v) if not v:match("^%d%d%d%d$") and not v:match("^%d%d%d%d%d%d%d%d$") then return "4 or 8 digits" end end })
    end
    local channels = { { "auto", "Auto" } }
    for c in get(r .. "allowed_channels"):gmatch("%d+") do channels[#channels + 1] = { c, c } end
    local power, options = get(r .. "transmit_power"), POWER
    if not allowed(power, POWER) then options = { { power, power .. " %" }, unpack(POWER) } end
    fields[#fields + 1] = F(r .. "requested_channel", "Channel", "select", { options = channels, hint = "Now " .. get(r .. "channel") .. ", " .. get(r .. "channel_width") })
    fields[#fields + 1] = F(r .. "requested_channel_width", "Channel width", "select", { options = WIDTHS[a.radio] })
    fields[#fields + 1] = F(r .. "standard", "Standard", "select", { options = STANDARDS[a.radio], more = true })
    fields[#fields + 1] = F(r .. "transmit_power", "Transmit power", "select", { options = options, more = true })
    fields[#fields + 1] = F(r .. "sgi", "Short guard interval", "switch", { more = true })
    fields[#fields + 1] = F(r .. "frame_bursting", "Frame bursting", "switch", { more = true })
    if a.radio == "radio_5G" then
      fields[#fields + 1] = F("uci.wireless.wifi-device.@radio_5G.exclude_weatherband_channels", "Avoid weather radar channels", "switch", { more = true })
    end
  end
  fields[#fields + 1] = F(ap .. "public", "Broadcast SSID", "switch", { more = true })
  fields[#fields + 1] = F(ap .. "ap_isolation", "AP isolation", "switch", { more = true })
  return { title = get(r .. "band") .. (guest and " guest network" or " network"), half = true, form = fields,
    busy_text = "Saving, the Wi-Fi restarts for a few seconds",
    actions = wps and { { name = "wps", label = "WPS push button", confirm = "Then press WPS on the device within two minutes.",
      run = function() return write({ [ap .. "wps.enrollee_pbc"] = "1" }) end } } or nil,
    save = function(v, set)
      local mode, pass = v[ap .. "security.mode"], v.password or ""
      if v[ap .. "wps.admin_state"] == "1" and (mode == "wpa3-psk" or mode == "none") then return "WPS: it only works with WPA2, or WPA2/WPA3" end
      if v.pin and v.pin ~= "" then set[ap .. "wps.enrollee_pin"] = v.pin end
      if mode ~= "none" and (#pass < 8 or #pass > 63 or pass:find("[^\32-\126]")) then return "Password: use 8 to 63 plain characters" end
      local wpa3 = mode:find("wpa3") ~= nil
      set[u .. "pmf"] = mode == "wpa3-psk" and "required" or wpa3 and "enabled" or "disabled"
      set[cred .. "state"] = wpa3 and "1" or "0"
      if mode ~= "none" then
        set[ap .. "security.wpa_psk_passphrase"] = pass
        set[cred .. "passphrase"] = pass
      end
    end }
end

-- One MAC list for both bands; kind is deny or accept
local function mac_list(title, kind)
  local seen, items, names = {}, {}, {}
  for _, h in ipairs(hosts(true)) do names[h.MACAddress:lower()] = hostname(h) end
  local function base(a) return "uci.wireless.wifi-ap.@" .. a.ap .. ".acl_" .. kind .. "_list." end
  for _, a in ipairs(APS) do
    for _, r in pairs(tree(base(a))) do
      local m = (r.value or ""):lower()
      if m ~= "" and not seen[m] then
        seen[m] = true
        items[#items + 1] = { id = m, v = { mac = m, name = names[m] or "" } }
      end
    end
  end
  return L(title, "", { C("name", "Device", "text", { static = true }), C("mac", "MAC address", "text", { need = true, check = mac, options = suggest("MACAddress") }) }, {
    items = items, unique = "mac", noedit = true, busy_text = "Saving, the Wi-Fi restarts for a few seconds",
    add = function(v)
      for _, a in ipairs(APS) do
        local new = proxy.add(base(a))
        if not new or not proxy.set(base(a) .. "@" .. untaint(tostring(new)) .. ".value", v.mac:lower()) then return "The router refused it" end
      end
    end,
    del = function(row)
      for _, a in ipairs(APS) do
        for _, r in pairs(tree(base(a))) do
          if (r.value or ""):lower() == row.id then proxy.del(base(a) .. r._id .. ".") break end
        end
      end
    end })
end

-- ---- LAN
local function new_lease(label, m, ip)
  local new = proxy.add("uci.dhcp.host.", random_key())
  if not new then return "The router refused the new row" end
  local p = "uci.dhcp.host.@" .. untaint(tostring(new)) .. "."
  return write({ [p .. "name"] = (label:gsub("[^%w%-]", "-")), [p .. "mac"] = m, [p .. "ip"] = ip })
end

local function lan_form()
  local card
  card = { title = "LAN IP", half = true, form = {
    F(LAN .. "ipaddr", "IP address", "text", { need = true, check = ip4 }),
    F(LAN .. "netmask", "Subnet mask", "text", { need = true, check = mask }),
    F(DNSMASQ .. "domain", "Local domain", "text", { check = host, also = { LAN .. "domain" } }) },
    note = "Static leases and port forwards move along when the network changes. Open the page at the new address afterwards.",
    save = function(v, set)
      local net, size, old = lan_network()
      local ip, m = ip2num(v[LAN .. "ipaddr"]), ip2num(v[LAN .. "netmask"])
      local newsize = 4294967296 - m
      local newnet = ip - ip % newsize
      if ip == newnet or ip == newnet + newsize - 1 then return "IP address: the first and last address of a network can not be used" end
      if ip == old then return end
      card.move = v[LAN .. "ipaddr"]
      local oldtext, newtext = num2ip(old), v[LAN .. "ipaddr"]
      for _, r in pairs(tree("uci.firewall.rule.")) do
        if r.dest_ip == oldtext then set["uci.firewall.rule." .. r._id .. ".dest_ip"] = newtext end
      end
      if newnet ~= net and newsize == size then
        for base, param in pairs({ ["uci.dhcp.host."] = "ip", [FW .. "portforward."] = "dest_ip" }) do
          for _, r in pairs(tree(base)) do
            local n = ip2num(r[param])
            if n and n > net and n < net + size then set[base .. r._id .. "." .. param] = num2ip(newnet + n - net) end
          end
        end
      end
    end }
  return card
end

local function dhcp_form()
  local net, size = lan_network()
  local first = net + (tonumber(get(DHCP .. "start")) or 100)
  local option
  for _, r in pairs(tree(DHCP .. "dhcp_option.")) do
    if (r.value or ""):match("^6,") then option = r end
  end
  local when = { DHCP .. "dhcpv4", "1" }
  return { title = "DHCP server", half = true, form = {
    F(DHCP .. "dhcpv4", "Enabled", "switch", { on = "server", off = "disabled" }),
    F("first", "Start IP", "text", { virtual = true, value = num2ip(first), check = in_lan, need = true, when = when }),
    F("last", "End IP", "text", { virtual = true, value = num2ip(first + (tonumber(get(DHCP .. "limit")) or 1) - 1), check = in_lan, need = true, when = when }),
    F(DHCP .. "leasetime", "Lease time", "text", { need = true, when = when, options = { { "1h", "1 hour" }, { "12h", "12 hours" }, { "24h", "1 day" }, { "7d", "7 days" } },
      check = function(v) if not v:match("^%d+[smhdw]?$") then return "use a number and s, m, h, d or w, for example 24h" end end }),
    F("dns", "DNS server", "text", { virtual = true, value = option and option.value:sub(3) or "", when = when, hint = "Empty: the router itself",
      check = function(v) for ip in v:gmatch("[^,%s]+") do if ip4(ip) then return ip4(ip) end end end }) },
    save = function(v, set)
      if v[DHCP .. "dhcpv4"] ~= "1" then return end
      local a, b = ip2num(v.first), ip2num(v.last)
      if b < a then return "End IP: it is before the first one" end
      set[DHCP .. "start"], set[DHCP .. "limit"] = format("%.0f", a - net), format("%.0f", b - a + 1)
      local path = option and DHCP .. "dhcp_option." .. option._id .. "."
      if v.dns == "" then
        if path then proxy.del(path) end
      else
        path = path or DHCP .. "dhcp_option.@" .. untaint(tostring(proxy.add(DHCP .. "dhcp_option."))) .. "."
        set[path .. "value"] = "6," .. v.dns:gsub("[,%s]+", ",")
      end
    end }
end

local function ipv6_form()
  local assign, kept = LAN .. "ip6assign", LAN .. "tch_ip6assign"
  return { title = "IPv6 LAN", half = true, form = {
    F(DHCP .. "dhcpv6", "Enabled", "switch", { on = "server", off = "disabled", also = { DHCP .. "ra" } }),
    F("rpc.network.ula_enable", "Unique local addresses (ULA)", "switch", {}) },
    save = function(v, set)
      local now, old = get(assign), get(kept)
      if v[DHCP .. "dhcpv6"] == "1" then
        if now == "" then set[assign], set[kept] = old ~= "" and old or "64", "" end
      elseif now ~= "" then
        set[assign], set[kept] = "", now
      end
    end }
end

local function device_lists()
  local fixed, online, offline = {}, {}, {}
  for _, r in pairs(tree("uci.dhcp.host.")) do fixed[(r.mac or ""):lower()] = r end
  for _, h in ipairs(hosts(true)) do
    local lease = fixed[h.MACAddress:lower()]
    local list = h.State == "1" and online or offline
    list[#list + 1] = { id = h._id, lease = lease, v = { FriendlyName = hostname(h), IPv4 = h.IPv4, MACAddress = h.MACAddress,
      link = h.State ~= "1" and "Offline" or h.InterfaceType == "wireless" and "Wi-Fi " .. (h.Radio == "radio_5G" and "5 GHz" or "2.4 GHz") or "Cable",
      reserved = lease and "1" or "0" } }
  end
  local fields = { C("FriendlyName", "Device", "text", { need = true, check = name }), C("IPv4", "IP address", "text", { static = true }),
    C("MACAddress", "MAC address", "text", { static = true }), C("link", "Connection", "text", { static = true }), C("reserved", "Reserved IP", "switch") }
  local function change(row, v)
    if v.FriendlyName then
      local err = write({ ["sys.hosts.host." .. row.id .. ".FriendlyName"] = v.FriendlyName })
      if err then return err end
    end
    if v.reserved == "1" and not row.lease then
      if not ip2num(row.v.IPv4) then return "The device has no IPv4 address yet" end
      return new_lease(v.FriendlyName or row.v.FriendlyName, row.v.MACAddress, row.v.IPv4)
    elseif v.reserved == "0" and row.lease then
      proxy.del("uci.dhcp.host." .. row.lease._id .. ".")
    end
  end
  return L("Connected devices", "", fields, { items = online, fixed = true, change = change }),
    L("Offline devices", "", fields, { items = offline, fixed = true, change = change,
      del = function(row) return write({ ["sys.hosts.host." .. row.id .. ".Delete"] = "1" }) end })
end

-- ---- diagnostics: writes the values and starts the test, the page is asked again until it ends
local PING, TRACE, WANIF = "uci.ipping.@diagping.", "uci.traceroute.@diagping.", "rpc.network.interface.@wan."
local IPV = { { "IPv4", "IPv4" }, { "IPv6", "IPv6" } }

local function ping_cards()
  local state1, state2 = get(PING .. "DiagnosticsState"), get(TRACE .. "DiagnosticsState")
  local hops, checks = {}, {}
  for _, h in ipairs(sorted(tree(TRACE .. "RouteHops."), "_id")) do
    hops[#hops + 1] = { (h._id:gsub("@", "")), h.HopHost ~= "" and h.HopHost or h.HopHostAddress or "*", h.HopHostAddress, (h.HopRTTimes or "") .. " ms" }
  end
  table.sort(hops, function(a, b) return (tonumber(a[1]) or 0) < (tonumber(b[1]) or 0) end)
  local running = false
  for _, c in ipairs({ { "nexthop_ping", "Gateway" }, { "dnsserver1_ping", "DNS server" } }) do
    local s = get(WANIF .. c[1])
    running = running or s == "Requested"
    checks[#checks + 1] = { c[2], { t = s == "Requested" and "Checking" or s == "None" and "Not checked yet" or s, s = s == "Success" and "on" or (s == "None" or s == "Requested") and "off" or "bad" } }
  end
  table.insert(checks, 1, { "Optical link", state(get("rpc.optical.Interface.1.Status") == "Up", "Up", "Down") })
  table.insert(checks, 2, { "PPPoE", state(get(WANIF .. "ppp.state") == "connected", "Connected", get(WANIF .. "ppp.error") ~= "" and get(WANIF .. "ppp.error") or "Down") })
  return { title = "Connection check", kv = checks, busy = running, actions = { { name = "check", label = "Check now", run = function()
      return write({ [WANIF .. "nexthop_ping"] = "Requested", [WANIF .. "dnsserver1_ping"] = "Requested" })
    end } } },
    { title = "Ping", half = true, submit = "Start", busy = state1 == "Requested", form = {
      F(PING .. "Host", "Address", "text", { need = true, check = host }), F(PING .. "ProtocolVersion", "Protocol", "select", { options = IPV }),
      F(PING .. "NumberOfRepetitions", "Packets", "text", { need = true, check = num(1, 10) }) },
      kv = state1 == "Complete" and { { "Replies", get(PING .. "SuccessCount") .. " of " .. get(PING .. "NumberOfRepetitions") }, { "Average", get(PING .. "AverageResponseTime") .. " ms" },
        { "Min, max", get(PING .. "MinimumResponseTime") .. ", " .. get(PING .. "MaximumResponseTime") .. " ms" } }
        or { { "Result", state1 == "Requested" and "Running" or state1 == "None" and "Not started" or state1 } },
      save = function(_, set) set[PING .. "Interface"], set[PING .. "DiagnosticsState"] = "", "Requested" end },
    { title = "Traceroute", half = true, submit = "Start", busy = state2 == "Requested", form = {
      F(TRACE .. "Host", "Address", "text", { need = true, check = host }), F(TRACE .. "ProtocolVersion", "Protocol", "select", { options = IPV }),
      F(TRACE .. "MaxHopCount", "Max hops", "text", { need = true, check = num(1, 64) }) },
      kv = { { "Result", state2 == "Requested" and "Running" or state2 == "None" and "Not started" or state2 } },
      cols = #hops > 0 and { "Hop", "Name", "Address", "Time" } or nil, rows = hops,
      save = function(_, set) set[TRACE .. "DiagnosticsState"] = "Requested" end }
end

local PROTO4 = { { "tcp", "TCP" }, { "udp", "UDP" }, { "tcpudp", "TCP and UDP" } }
local PROTO6 = { { "tcp", "TCP" }, { "udp", "UDP" }, { "tcpudp", "TCP and UDP" }, { "icmpv6", "ICMPv6" }, { "all", "All" } }
local PROTOFW = { { "tcp", "TCP" }, { "udp", "UDP" }, { "tcpudp", "TCP and UDP" }, { "icmp", "ICMP" }, { "esp", "ESP" }, { "ah", "AH" }, { "all", "All" } }

-- Own firewall rules, the same table for IPv4 and IPv6
local function rule_list(title, base, check)
  return L(title, base, {
    C("enabled", "On", "switch", { value = "1" }),
    C("src", "Direction", "select", { value = "wan", options = { { "wan", "Incoming" }, { "lan", "Outgoing" } } }),
    C("target", "Action", "select", { value = "DROP", options = { { "ACCEPT", "Allow" }, { "DROP", "Drop" }, { "REJECT", "Reject" } } }),
    C("proto", "Protocol", "select", { value = "tcp", options = PROTOFW }),
    C("src_ip", "Source IP", "text", { check = check }), C("src_port", "Source port", "text", { check = ports }),
    C("dest_ip", "Destination IP", "text", { check = check }), C("dest_port", "Destination port", "text", { check = ports }) }, {
    fill = function(v, set) if v.src then set.dest = v.src == "wan" and "lan" or "wan" end end })
end

local function services(file)
  local list = {}
  for s in (readfile(file) or ""):gmatch('\n"([^"]+)"') do
    if s ~= "duckdns.org" then list[#list + 1] = { s, s } end
  end
  return list
end

-- Result of the last DuckDNS or DynDNS update, from the end of the client's log
local function ddns_state(section)
  if get("uci.ddns.service.@" .. section .. ".enabled") ~= "1" then return state(false) end
  local r = { t = "Waiting for the first check", s = "warn" }
  for line in (readfile("/var/log/ddns/" .. section .. ".log") or ""):gmatch("[^\n]+") do
    if line:find("not accepted by DDNS Provider", 1, true) then r = { t = "Refused, check the name and the password", s = "bad" }
    elseif line:find("cURL Error", 1, true) then r = { t = "Could not reach the provider", s = "bad" }
    elseif line:find("pdate successful", 1, true) or line:find("(Check Interval)", 1, true) and r.s == "warn" then r = { t = "Up to date", s = "on" } end
  end
  return r
end

-- ---- history collected by /usr/bin/xhistory: the flash first, then what still waits in memory
local HISTORY, WAITING = "/etc/xhistory/", "/tmp/xhistory/waiting"

local function outages()
  local list, open, seen = {}, nil, {}
  for _, path in ipairs({ HISTORY .. "events.log", WAITING .. "-events.saving", WAITING .. "-events" }) do
    for line, t, what, rx in (readfile(path) or ""):gmatch("((%d+) (%a+) (%S+))\n") do
      t = tonumber(t)
      if seen[line] then
      elseif what == "up" then
        if open then open.to, open = math.max(t, open.from), nil end
      elseif open then
        open.restart = open.restart or what == "start"
      else
        open = { from = t, rx = rx, restart = what == "start" }
        list[#list + 1] = open
      end
      seen[line] = true
    end
  end
  return list
end

-- Averages for the charts: 3 minutes a point for a day, 20 minutes for a week
local function history(days)
  local step = days == 7 and 1200 or 180
  local count, now = days * 86400 / step, ngx.time()
  local from = (math.floor(now / step) + 1 - count) * step
  local sums, seen, total, peak = {}, {}, { 0, 0 }, { 0, 0 }
  local files = {}
  for day = math.floor(from / 86400), math.floor(now / 86400) do files[#files + 1] = HISTORY .. day .. ".log" end
  files[#files + 1] = WAITING .. ".saving"
  files[#files + 1] = WAITING
  for _, path in ipairs(files) do
    for t, down, up, rx, temp in (readfile(path) or ""):gmatch("(%d+) (%d+) (%d+) (%S+) (%S+)\n") do
      local i = math.floor((tonumber(t) - from) / step) + 1
      if i >= 1 and i <= count and not seen[t] then
        seen[t] = true
        local s = sums[i] or { 0, 0, 0, 0, 0, 0 }
        sums[i] = s
        down, up, rx, temp = tonumber(down), tonumber(up), tonumber(rx), tonumber(temp)
        s[1], s[2], s[3] = s[1] + 1, s[2] + down, s[3] + up
        -- no light is reported as minus infinity
        if rx and temp and rx > -100 then s[4], s[5], s[6] = s[4] + 1, s[5] + rx, s[6] + temp end
        total[1], total[2] = total[1] + down * 7500, total[2] + up * 7500
        peak[1], peak[2] = math.max(peak[1], down), math.max(peak[2], up)
      end
    end
  end
  local out = { from = from, step = step, down = {}, up = {}, rx = {}, temp = {}, out = {}, total = total, peak = { peak[1] / 1000, peak[2] / 1000 } }
  for i = 1, count do
    local s = sums[i]
    out.down[i], out.up[i] = s and tonumber(format("%.2f", s[2] / s[1] / 1000)), s and tonumber(format("%.2f", s[3] / s[1] / 1000))
    local light = s and s[4] > 0
    out.rx[i], out.temp[i] = light and tonumber(format("%.2f", s[5] / s[4])), light and tonumber(format("%.1f", s[6] / s[4]))
    for _, k in ipairs({ "down", "up", "rx", "temp" }) do out[k][i] = out[k][i] or false end
  end
  for _, o in ipairs(outages()) do
    if (o.to or now) >= from then out.out[#out.out + 1] = { o.from, o.to or now } end
  end
  return out
end

local function outage_card()
  local rows = {}
  for _, o in ipairs(outages()) do
    local s = o.to and o.to - o.from
    table.insert(rows, 1, { { at = o.from }, o.to and { at = o.to } or { t = "Still down", s = "bad" },
      s and (s < 60 and s .. " s" or s < 3600 and format("%dm %ds", math.floor(s / 60), s % 60) or duration(s)) or "",
      o.restart and "Router restart" or "Connection lost", tonumber(o.rx) and o.rx .. " dBm" or "" })
  end
  for i = #rows, 51, -1 do rows[i] = nil end
  return { title = "Internet outages", cols = { "From", "Until", "Length", "Reason", "RX power at that time" }, rows = rows, empty = "None in the last 7 days" }
end

local CAUSES = { PWR = "Power was off", CRASH = "Crash", CLI = "Command line", GUI = "Web page", CWMP = "Telekom", UPGRADE = "Firmware update", ROLLBACK = "Firmware rollback", RTFD = "Factory reset", WATCHDOG = "Watchdog", DGASP = "Power was off" }
local function last_restart()
  local c = get("rpc.system.RebootCause")
  return CAUSES[c] or c
end

local PAGES = {
  dashboard = function()
    local wan, ports = wan_card(), port_card()
    wan.half, wan.go, ports.go = true, "wan", "ports"
    return { wan, { title = "Throughput", chart = true, half = true, go = "traffic" }, radio_card(hosts()), ports, notices() }
  end,

  traffic = function()
    return { { title = "Throughput", charts = { "speed" }, live = true }, { title = "Traffic by device", conns = get("rpc.xcustom.conns"),
      note = "Totals cover currently open connections only. Speeds are approximate." } }
  end,

  -- ---- Internet
  wan = function()
    local W = "uci.network.interface.@wan."
    local status = wan_card()
    status.half = true
    status.actions = { { name = "reconnect", label = "Reconnect", confirm = "The internet drops for about ten seconds and the address may change.",
      run = function() return write({ ["rpc.network.wan_up"] = "1" }) end } }
    local general, provider = st.dnsservers(), st.providerdns()
    local mode = st.usesprovider(general) and "telekom" or "custom"
    local own = { "mode", "custom" }
    local X = "uci.xdoh.main."
    local installed, doh, encrypted, reason = get(X .. "provider") ~= "", st.dohstate(general)
    -- the servers of before stay in the settings while HTTPS is on
    local dns1, dns2 = general[1] and general[1].value or "", general[2] and general[2].value or ""
    if doh then dns1, dns2 = get(X .. "plain1"), get(X .. "plain2") end
    local ms = {}
    for i = 1, doh and 1 or math.min(#general, 2) do
      local t = st.dnstime(general[i].value)
      ms[i] = t and "Answers in " .. t .. " ms" or "No answer"
    end
    local known = { { "1.1.1.1", "Cloudflare" }, { "1.0.0.1", "Cloudflare 2" }, { "9.9.9.9", "Quad9" }, { "149.112.112.112", "Quad9 2" }, { "8.8.8.8", "Google" }, { "8.8.4.4", "Google 2" } }
    local dns = { title = "DNS", half = true, form = {
      F("mode", "Servers", "select", { virtual = true, value = mode, options = #provider >= 2 and { { "custom", "Custom" }, { "telekom", "Telekom" } } or { { "custom", "Custom" } } }),
      F("dns1", "Primary", "text", { virtual = true, value = dns1, check = ip4, need = true, when = installed and { "doh", "0" } or own, options = known, hint = not doh and ms[1] or nil }),
      F("dns2", "Secondary", "text", { virtual = true, value = dns2, check = ip4, need = true, when = installed and { "doh", "0" } or own, options = known, hint = ms[2] }),
      F(DNSMASQ .. "rebind_protection", "Rebind protection", "switch", { hint = "Drops answers in which an outside name points to a home address" }) },
      save = function(v, set)
        if #general < 2 then
          if v.mode == mode and mode == "telekom" then return end
          return "Servers: the router has no own DNS entries yet, load config/dns.uci first"
        end
        if v.mode == "telekom" then v.dns1, v.dns2 = provider[1], provider[2] end
        local https = installed and v.mode == "custom" and v.doh == "1"
        if installed then set[X .. "enabled"] = https and "1" or "0" end
        if https then
          if not doh then set[X .. "plain1"], set[X .. "plain2"] = dns1, dns2 end
          v.dns1, v.dns2 = st.doh, st.doh
        end
        set[general[1].path], set[general[2].path] = v.dns1, v.dns2
      end }
    if installed then
      table.insert(dns.form, 2, F("doh", "DNS over HTTPS", "switch", { virtual = true, value = doh and "1" or "0", when = own,
        hint = not doh and "Encrypts the queries, the internet provider can not read them" or encrypted and "Encrypted. " .. (ms[1] or "")
          or "Not encrypted now" .. (reason and " (" .. reason .. ")" or "") .. ", it is tried again every few seconds" }))
      table.insert(dns.form, 3, F(X .. "provider", "DoH provider", "select", { options = st.dohproviders, when = { "doh", "1" } }))
    end
    local rows = {}
    for _, n in ipairs({ "wan", "wan6", "iptv", "voip", "mgmt" }) do
      local p = "rpc.network.interface.@" .. n .. "."
      local ip = get(p .. "ipaddr")
      rows[#rows + 1] = { n, get("uci.network.interface.@" .. n .. ".proto"), ip ~= "" and ip or get(p .. "ip6addr"), state(get(p .. "up"), "Up", "Down") }
    end
    local relay = tree(LAN .. "pppoerelay.")
    return { status, { title = "PPPoE account", half = true, busy_text = "Saving, the internet reconnects", form = {
      F(W .. "auto", "Enabled", "switch"),
      F(W .. "username", "User name", "text", { need = true }),
      F(W .. "password", "Password", "password"),
      F(W .. "mtu", "MTU", "text", { check = num(576, 1500), hint = "Empty: automatic", more = true }),
      F("relay", "PPPoE passthrough", "switch", { virtual = true, more = true, value = next(relay) and "1" or "0", hint = "A device on the LAN may dial in by itself" }) },
      save = function(v)
        if v.relay == "0" then
          for _, r in pairs(relay) do proxy.del(LAN .. "pppoerelay." .. r._id .. ".") end
        elseif v.relay == "1" and not next(relay) then
          local new = proxy.add(LAN .. "pppoerelay.")
          if new then proxy.set(LAN .. "pppoerelay.@" .. untaint(tostring(new)) .. ".value", get(W .. "ifname")) end
        end
      end }, dns, { title = "Interfaces", half = true, cols = { "Name", "Protocol", "Address", "State" }, rows = rows } }
  end,

  ddns = function()
    local d = "uci.ddns.service.@"
    local d4, d6, m4, m6 = d .. "duckdns_ipv4.", d .. "duckdns_ipv6.", d .. "myddns_ipv4.", d .. "myddns_ipv6."
    local function on(v, a, b) return v[a .. "enabled"] == "1" or v[b .. "enabled"] == "1" end
    return { { title = "DuckDNS", half = true, kv = { { "IPv4", ddns_state("duckdns_ipv4") }, { "IPv6", ddns_state("duckdns_ipv6") } }, form = {
      F("name", "Domain", "text", { virtual = true, value = get(d4 .. "domain"), hint = "The part before .duckdns.org" }),
      F(d4 .. "password", "Token", "password", { also = { d6 .. "password" } }),
      F(d4 .. "enabled", "Update IPv4", "switch"), F(d6 .. "enabled", "Update IPv6", "switch") },
      save = function(v, set)
        local n, token = v.name:lower():gsub("%s", ""):gsub("%.duckdns%.org$", ""), v[d4 .. "password"] or ""
        if on(v, d4, d6) or n ~= "" then
          if #n > 63 or not n:match("^%w[%w%-]*$") then return "Domain: enter it like myhome" end
        end
        if token ~= "" and not token:match("^%x+%-%x+%-%x+%-%x+%-%x+$") or token == "" and on(v, d4, d6) and get(d4 .. "password") == "" then
          return "Token: copy it from duckdns.org"
        end
        for _, p in ipairs({ d4, d6 }) do
          set[p .. "domain"], set[p .. "lookup_host"] = n, n ~= "" and n .. ".duckdns.org" or ""
        end
      end },
      { title = "Other provider", half = true, kv = { { "IPv4", ddns_state("myddns_ipv4") }, { "IPv6", ddns_state("myddns_ipv6") } }, form = {
        F(m4 .. "service_name", "Provider", "select", { options = services("/etc/ddns/services") }),
        F(m4 .. "domain", "Host name", "text", { check = host, also = { m4 .. "lookup_host", m6 .. "domain", m6 .. "lookup_host" } }),
        F(m4 .. "username", "User name", "text", { also = { m6 .. "username" } }),
        F(m4 .. "password", "Password", "password", { also = { m6 .. "password" } }),
        F(m4 .. "use_https", "HTTPS", "switch", { also = { m6 .. "use_https" } }),
        F(m4 .. "enabled", "Update IPv4", "switch"), F(m6 .. "enabled", "Update IPv6", "switch") },
        save = function(v, set)
          local s = v[m4 .. "service_name"]
          if v[m6 .. "enabled"] == "1" and not allowed(s, services("/etc/ddns/services_ipv6")) then return "This provider has no IPv6 update" end
          set[m6 .. "service_name"] = v[m6 .. "enabled"] == "1" and s or nil
        end } }
  end,

  optical = function()
    local p, o = "rpc.gpon.trsv.info.", "rpc.optical.Interface.1."
    local alarms = {}
    for _, a in ipairs({ { "rx_rssi", "RX power" }, { "tx_power", "TX power" }, { "dev_temp", "Temperature" }, { "dev_vcc", "Voltage" }, { "laser_bias", "Laser bias" } }) do
      local v = get(p .. "alarms." .. a[1])
      alarms[#alarms + 1] = { a[2], { t = v, s = v == "Normal" and "on" or "bad" } }
    end
    return { { title = "Optical signal", half = true, kv = {
      { "Link", state(get(o .. "Status") == "Up", "Up", "Down") },
      { "RX power", number(p .. "status.DS_Rx_RSSI", "%.2f dBm") },
      { "TX power", number(p .. "status.US_TX_Power", "%.2f dBm") },
      { "Temperature", number(p .. "status.Temperature", "%.1f °C") },
      { "Voltage", number(p .. "status.VCC", "%.2f V") },
      { "Laser bias", number(p .. "status.US_Tx_BIAS", "%.1f mA") },
      { "RX errors", get(o .. "Stats.ErrorsReceived") } } },
      { title = "Alarms", half = true, kv = alarms },
      { title = "Signal history", charts = { "rx", "temp" } }, outage_card() }
  end,

  iptv = function()
    return { { title = "IPTV", kv = { { "IPTV connection", state(get("rpc.network.interface.@iptv.up"), "Up", "Down") } }, form = {
      F("uci.igmpproxy.globals.state", "IGMP proxy", "switch", { hint = "Needed for Telekom TV" }),
      F("uci.mcastsnooping.interface.@lan.igmp_snooping", "IGMP snooping", "switch", { hint = "Sends TV only to the devices that asked for it" }),
      F("uci.igmpproxy.interface.@lan.version", "IGMP version", "select", { options = { { "igmpv2", "IGMPv2" }, { "igmpv3", "IGMPv3" } } }) } } }
  end,

  -- ---- Wireless
  networks = function() return { wifi_form(APS[1]), wifi_form(APS[2]) } end,
  guest = function() return { wifi_form(GUESTS[1], true), wifi_form(GUESTS[2], true) } end,

  access = function()
    local modes = { { "unlock", "Block listed devices" }, { "lock", "Allow only listed devices" }, { "disabled", "Off" } }
    return { { title = "MAC filter", busy_text = "Saving, the Wi-Fi restarts for a few seconds", form = {
      F("uci.wireless.wifi-ap.@ap1.acl_mode", "Mode", "select", { options = modes, also = { "uci.wireless.wifi-ap.@ap0.acl_mode" } }) },
      note = "Applies to both bands. Phones with a private Wi-Fi address change their MAC address per network.",
      save = function(v)
        if v["uci.wireless.wifi-ap.@ap1.acl_mode"] == "lock" and not next(tree("uci.wireless.wifi-ap.@ap1.acl_accept_list.")) then
          return "Add at least one allowed device first, or nobody could connect"
        end
      end },
      mac_list("Blocked devices", "deny"), mac_list("Allowed devices", "accept") }
  end,

  wclients = function()
    local names, rows = {}, {}
    for _, h in ipairs(hosts()) do names[h.MACAddress:lower()] = hostname(h) end
    for _, a in ipairs(APS) do
      for m, s in pairs(tree("rpc.wireless.ap.@" .. a.ap .. ".station.")) do
        if (s.state or ""):find("Authorized") then
          local rssi = tonumber(s.rssi) or 0
          rows[#rows + 1] = { names[m:lower()] or m, a.radio == "radio_5G" and "5 GHz" or "2.4 GHz",
            { t = rssi .. " dBm", s = rssi > -67 and "on" or rssi > -75 and "warn" or "bad" },
            format("%.0f Mbit/s", (tonumber(s.tx_phy_rate) or 0) / 1000), s.authentication or "", duration(s.assoc_time) }
        end
      end
    end
    return { { title = "Wi-Fi clients", cols = { "Device", "Band", "Signal", "Rate", "Security", "Connected" }, rows = rows } }
  end,

  nearby = function()
    local cards = {}
    for _, a in ipairs(APS) do
      local r, rows, seen = "rpc.wireless.radio.@" .. a.radio .. ".", {}, {}
      for m, b in pairs(tree(r .. "bsslist.")) do
        rows[#rows + 1] = { b.ssid ~= "" and b.ssid or "(hidden)", b.channel, (b.chan_descr or ""):match("/(%d+)") or "20", (b.rssi or "") .. " dBm", b.sec, (m:gsub("_radio.*", "")), rssi = tonumber(b.rssi) or -99 }
        seen[b.channel or ""] = (seen[b.channel or ""] or 0) + 1
      end
      table.sort(rows, function(x, y) return x.rssi > y.rssi end)
      for i = #rows, 1, -1 do rows[i].rssi = nil if i > 25 then rows[i] = nil end end
      cards[#cards + 1] = { title = get(r .. "band") .. " networks nearby", cols = { "Name", "Channel", "Width", "Signal", "Security", "MAC address" }, rows = rows,
        note = "This router is on channel " .. get(r .. "channel") .. ". Strongest 25 shown.",
        actions = { { name = "scan", label = "Scan again", confirm = "With automatic channel choice the router may also change its channel.",
          run = function() return write({ [r .. "acs.rescan"] = "1" }) end } } }
    end
    return cards
  end,

  hotspot = function()
    return { { title = "Telekom hotspot", auto = true, note = "Public network for other Telekom customers, separate from yours. Switching restarts the Wi-Fi for a few seconds.",
      form = { F("rpc.wireless.ap.@ap4.admin_state", "Hotspot on both bands", "switch", { also = { "rpc.wireless.ap.@ap5.admin_state" } }) } } }
  end,

  -- ---- LAN
  lan = function()
    return { lan_form(), dhcp_form(), L("Address reservation", "uci.dhcp.host.@.", {
      C("name", "Device", "text", { need = true, check = function(v) if not v:match("^[%w%-]+$") or #v > 63 then return "use letters, numbers and -" end end }),
      C("mac", "MAC address", "text", { need = true, check = mac, options = suggest("MACAddress") }),
      C("ip", "IP address", "text", { need = true, check = in_lan, options = suggest("IPv4") }) }, {
        named = true, sort = "ip", unique = "mac", filter = function(r) return not (r.name or ""):find("^ReservedStatic") end,
        check = function(v, row)
          for _, r in pairs(tree("uci.dhcp.host.")) do
            if r.ip == v.ip and not (row and row.id == r._id) then return "IP address: " .. v.ip .. " belongs to " .. (r.name or "") end
          end
        end }),
      ipv6_form() }
  end,

  clients = function() return { device_lists() } end,

  ports = function()
    local rows = {}
    for i = 0, 3 do
      local p, s = "uci.ethernet.port.@eth" .. i .. ".", "sys.class.net.@eth" .. i .. ".statistics."
      rows[#rows + 1] = { id = "eth" .. i, v = { port = "LAN" .. i + 1, enable = get(p .. "enable"), speed = get(p .. "speed"),
        rx = st.bytes(tonumber(get(s .. "rx_bytes")) or 0), tx = st.bytes(tonumber(get(s .. "tx_bytes")) or 0), err = get(s .. "rx_errors") .. " / " .. get(s .. "tx_errors") } }
    end
    return { port_card(), L("Port settings", "", { C("port", "Port", "text", { static = true }), C("enable", "On", "switch"),
      C("speed", "Speed", "select", { options = { { "auto", "Auto" }, { "1000", "1000 Mbit/s" }, { "100", "100 Mbit/s" }, { "10", "10 Mbit/s" } } }),
      C("rx", "RX", "text", { static = true }), C("tx", "TX", "text", { static = true }), C("err", "Errors RX / TX", "text", { static = true }) }, {
      items = rows, fixed = true, change = function(row, v)
        local p = "uci.ethernet.port.@" .. row.id .. "."
        return write({ [p .. "enable"] = v.enable, [p .. "speed"] = v.speed })
      end }) }
  end,

  routing = function()
    local rows = {}
    for _, r in ipairs(sorted(tree("sys.class.iproutes."), "_id")) do
      if #rows < 60 then rows[#rows + 1] = { r.Destination, r.Mask, r.Gateway, r.Iface, r.Metric, r.Table } end
    end
    return { L("Static routes", "uci.network.route.@.", {
      C("target", "Network", "text", { need = true, check = ip4 }), C("netmask", "Mask", "text", { need = true, value = "255.255.255.0", check = mask }),
      C("gateway", "Gateway", "text", { check = ip4 }), C("interface", "Interface", "select", { value = "lan", options = { { "lan", "LAN" }, { "wan", "Internet" }, { "iptv", "IPTV" } } }),
      C("metric", "Metric", "text", { check = num(0, 9999) }) }, { named = true }),
      { title = "Routing table", cols = { "Network", "Mask", "Gateway", "Interface", "Metric", "Table" }, rows = rows } }
  end,

  -- ---- NAT
  forwarding = function()
    local known, port = suggest_ports(), "proto.@1.value"
    return { L("IPv4 port forwarding", FW .. "portforward.", {
      C("enabled", "On", "switch", { value = "1" }), C("name", "Name", "text", { need = true, check = name }),
      C(port, "Protocol", "select", { value = "tcp", options = PROTO4 }),
      C("src_dport", "WAN port", "text", { need = true, check = ports, options = known }), C("dest_ip", "LAN IP", "text", { need = true, check = in_lan, options = suggest("IPv4") }),
      C("dest_port", "LAN port", "text", { need = true, check = ports, options = known }), C("src_ip", "Source IP", "text", { check = net4, hint = "Empty: anyone" }) }, {
      unique = "name", sort = "name", defaults = { src = "wan", dest = "lan", family = "ipv4", target = "DNAT" },
      filter = function(r) return r.src == "wan" and r.target == "DNAT" and r.family ~= "ipv6" and r.name ~= "DMZ rule" end,
      check = function(v, row)
        if v.name == "DMZ rule" then return "Name: this one is reserved" end
        if not v.src_dport then return end
        local a, b = v.src_dport:match("^(%d+)[:%-]?(%d*)$")
        a, b = tonumber(a), tonumber(b) or tonumber(a)
        for _, r in pairs(tree(FW .. "portforward.")) do
          local c, d = (r.src_dport or ""):match("^(%d+)[:%-]?(%d*)$")
          c, d = tonumber(c), tonumber(d) or tonumber(c)
          local both = r[port] == v[port] or r[port] == "tcpudp" or v[port] == "tcpudp"
          if c and both and not (row and row.id == r._id) and a <= d and c <= b then return "WAN port: already used by " .. (r.name or "another rule") end
        end
      end }),
      L("IPv6 pinholes", FW .. "pinholerule.", {
        C("enabled", "On", "switch", { value = "1" }), C("name", "Name", "text", { need = true, check = name }),
        C(port, "Protocol", "select", { value = "tcp", options = PROTO6 }), C("dest_ip", "LAN IPv6", "text", { need = true, check = ip6, options = suggest("IPv6") }),
        C("dest_port", "Port", "text", { check = ports, options = known }), C("src_ip", "Source IP", "text", { check = net6, hint = "Empty: anyone" }) }, {
        unique = "name", sort = "name", defaults = { src = "wan", dest = "lan", family = "ipv6", target = "ACCEPT" },
        filter = function(r) return r.src == "wan" and r.target == "ACCEPT" end }) }
  end,

  upnp = function()
    local rows = {}
    for _, r in ipairs(sorted(tree("sys.upnp.redirect."), "src_dport")) do rows[#rows + 1] = { r.description, r.proto, r.src_dport, r.dest_ip .. ":" .. r.dest_port } end
    return { { title = "UPnP", form = {
      F("uci.upnpd.config.enable_upnp", "UPnP", "switch", { hint = "Programs and consoles may open ports by themselves" }), F("uci.upnpd.config.enable_natpmp", "NAT-PMP", "switch"),
      F("uci.upnpd.config.secure_mode", "Secure mode", "switch", { hint = "A device may only open ports to itself" }) } },
      { title = "Ports opened by UPnP", cols = { "Name", "Protocol", "WAN port", "Destination" }, rows = rows } }
  end,

  dmz = function()
    return { { title = "DMZ", note = "All ports without a rule of their own go to this device. It is then fully reachable from the internet.", form = {
      F(FW .. "dmz.enable", "Enabled", "switch"),
      F(FW .. "dmz.redirect.dest_ip", "LAN IP", "text", { need = true, check = in_lan, options = suggest("IPv4"), when = { FW .. "dmz.enable", "1" } }) } } }
  end,

  alg = function()
    local fields = {}
    for _, h in ipairs(sorted(tree("uci.firewall_helpers.helper."), "name")) do
      fields[#fields + 1] = F("uci.firewall_helpers.helper." .. h._id .. ".enable", h.name:upper(), "switch", { hint = "Port " .. h.port .. " " .. h.proto })
    end
    return { { title = "NAT helpers (ALG)", form = fields, note = "They let old protocols through NAT. SIP is worth turning off when an internet phone behind the router has no sound." } }
  end,

  -- ---- Security
  firewall = function()
    local actions = { { "ACCEPT", "Allow" }, { "DROP", "Drop" }, { "REJECT", "Reject" } }
    local own = { FW .. "mode", "user" }
    return { { title = "Firewall", form = {
      F(FW .. "mode", "Level", "select", { options = { { "lax", "Low" }, { "normal", "Normal" }, { "high", "High" }, { "user", "Custom" } },
        hint = "Low and Normal allow everything outgoing, High only the common services. The rules below apply at the Custom level" }),
      F(FW .. "useroutgoingdefault", "Default outgoing policy", "select", { options = actions, when = own }),
      F(FW .. "userincomingdefault", "Default incoming policy", "select", { options = { actions[2], actions[3] }, when = own }),
      F(FW .. "internetpingipv4", "Respond to IPv4 ping from WAN", "switch"), F(FW .. "internetpingipv6", "Respond to IPv6 ping from WAN", "switch") } },
      rule_list("IPv4 rules", FW .. "userrule.@.", net4), rule_list("IPv6 rules", FW .. "userrule_v6.@.", net6) }
  end,

  -- ---- Services
  sharing = function()
    local disks = {}
    for _, d in ipairs(sorted(tree("sys.usb.device."), "_id")) do
      disks[#disks + 1] = { d.product or d.Product or d._id, d.manufacturer or d.Manufacturer or "", d["partition.1.TotalSpace"] or "", d["partition.1.AvailableSpace"] or "" }
    end
    local S, U = "uci.samba.samba.", "uci.samba.userauth."
    local on, login = { S .. "enabled", "1" }, { U .. "authentication", "1" }
    return { { title = "USB devices", cols = { "Device", "Maker", "Size", "Free" }, rows = disks },
      { title = "File sharing (Samba)", half = true, form = {
        F(S .. "enabled", "Enabled", "switch", { also = { S .. "filesharing" } }), F(S .. "name", "Router name", "text", { need = true, check = name, when = on }),
        F(S .. "workgroup", "Workgroup", "text", { need = true, check = name, when = on }), F(S .. "description", "Description", "text", { when = on }),
        F(U .. "authentication", "Require password", "switch", { when = on }), F(U .. "username1", "User name", "text", { check = name, when = login }),
        F(U .. "password1", "Password", "password", { when = login }) } },
      { title = "Media server (DLNA)", half = true, form = { F("uci.dlnad.config.enabled", "Enabled", "switch"),
        F("uci.dlnad.config.friendly_name", "Name", "text", { need = true, when = { "uci.dlnad.config.enabled", "1" } }) } },
      { title = "USB printer", half = true, form = { F("uci.printersharing.config.enabled", "Share as network printer", "switch"),
        F("uci.samba.sambashare.@printers.enabled", "Share through Samba", "switch", { when = { "uci.printersharing.config.enabled", "1" } }) } } }
  end,

  telephony = function()
    local N, G = "uci.mmpbxrvsipnet.network.@sip_net.", "uci.mmpbx.mmpbx.@global."
    local calls = {}
    for _, c in ipairs(sorted(tree("rpc.mmpbx.calllog.info."), "startTime")) do
      table.insert(calls, 1, { c.Direction == "1" and "Incoming" or "Outgoing", c.Remoteparty, c.startTime, c.connectedTime ~= "0" and c.endTime or "Not answered" })
    end
    for i = #calls, 41, -1 do calls[i] = nil end
    return { { title = "Telephony", half = true, form = { F(G .. "enabled", "Enabled", "switch"), F(G .. "no_answer_timeout", "No-answer timeout (s)", "text", { check = num(0, 600), hint = "0: off" }) } },
      { title = "SIP server", half = true, note = "Telekom fills these in by itself for its own phone service.", form = {
        F(N .. "domain_name", "Domain", "text", { check = host }), F(N .. "primary_registrar", "Registrar", "text", { check = host }), F(N .. "primary_registrar_port", "Registrar port", "text", { check = num(1, 65535), more = true }),
        F(N .. "primary_proxy", "Proxy", "text", { check = host }), F(N .. "primary_proxy_port", "Proxy port", "text", { check = num(1, 65535), more = true }),
        F(N .. "reg_expire", "Registration expiry (s)", "text", { check = num(60, 86400), more = true }) } },
      L("SIP accounts", "rpc.mmpbx.sip_profile.", { C("enabled", "On", "switch"), C("uri", "SIP URI", "text"), C("user_name", "User name", "text"),
        C("display_name", "Display name", "text"), C("password", "Password", "password") }, { fixed = true }),
      { title = "Call log", cols = { "Direction", "Number", "Start", "End" }, rows = calls, actions = #calls > 0 and { { name = "clear", label = "Clear", confirm = "Deletes all entries.",
        run = function() return write({ ["rpc.mmpbx.calllog.clear"] = "1" }) end } } or nil } }
  end,

  -- ---- System
  status = function()
    local mem = readfile("/proc/meminfo") or ""
    local function mb(k) return format("%.0f MB", (tonumber(mem:match(k .. ":%s*(%d+)")) or 0) / 1024) end
    local essential = {}
    for n, on in get("rpc.xcustom.running"):gmatch("(%S+)=(%d)") do essential[#essential + 1] = { n, state(on, "Running", "Stopped") } end
    return { { title = "Device", half = true, kv = {
      { "Model", "Technicolor " .. get("uci.env.var.prod_friendly_name") }, { "Board", get("uci.env.var.hardware_version") }, { "Serial number", get("uci.env.var.serial") },
      { "MAC address", get("uci.env.rip.eth_mac") }, { "Firmware", get("uci.version.version.@version[0].version"):match("^[^-]+-[^-]+-[^-]+") or "" },
      { "Bootloader", get("uci.env.var.bootloader_version") }, { "Last restart", last_restart() },
      { "Uptime", duration((readfile("/proc/uptime") or ""):match("^%d+")) } } },
      { title = "Resources", half = true, kv = {
        { "Load average", (readfile("/proc/loadavg") or ""):match("^%S+ %S+ %S+") or "" }, { "Memory", mb("MemTotal") }, { "Memory available", mb("MemAvailable") },
        { "Connections", (readfile("/proc/sys/net/netfilter/nf_conntrack_count") or ""):match("%d+") .. " / " .. (readfile("/proc/sys/net/netfilter/nf_conntrack_max") or ""):match("%d+") } } },
      { title = "Essential services", half = true, kv = essential },
      { title = "Optional services", half = true, auto = true, form = {
        F("rpc.xcustom.svc_lte_doctor", "LTE Doctor", "switch"), F("rpc.xcustom.svc_datausage", "Data usage monitor", "switch"),
        F("rpc.xcustom.svc_datanotify", "Data usage notifier", "switch"), F("rpc.xcustom.svc_l2tp", "L2TP daemon", "switch") } } }
  end,

  admin = function()
    local c = "uci.cwmpd.cwmpd_config."
    local on = { c .. "state", "1" }
    local leds = {}
    for _, led in ipairs({ "0].green", "0].red", "1].green", "1].red", "2].green", "3].green", "4].green", "5].green", "7].green", "7].red", "8].green" }) do
      leds[#leds + 1] = "uci.ledfw.brightness.@brightness[" .. led
    end
    return { { title = "Sign-in password", half = true, login = ngx.ctx.session:getusername() },
      { title = "SSH", half = true, form = { F("uci.dropbear.dropbear.@lan.enable", "SSH from the LAN", "switch", { hint = "Turning it off closes root access too" }) } },
      { title = "LEDs", auto = true, form = { F("uci.env.custovar.ledstate", "Status LEDs", "switch", { also = leds, hint = "Turning them on again may need a restart" }) } },
      { title = "TR-069 (CWMP) remote management", form = {
        F(c .. "state", "Enabled", "switch"), F(c .. "acs_url", "ACS URL", "text", { need = true, when = on }), F(c .. "acs_user", "ACS user name", "text", { when = on }),
        F(c .. "acs_pass", "ACS password", "password", { when = on }), F(c .. "periodicinform_interval", "Inform interval (s)", "text", { need = true, check = num(30, 2147483), when = on }),
        F(c .. "connectionrequest_username", "Connection request user name", "text", { more = true, when = on }), F(c .. "connectionrequest_password", "Connection request password", "password", { more = true, when = on }),
        F(c .. "connectionrequest_port", "Connection request port", "text", { more = true, when = on, need = true, check = num(1, 65535) }) },
        note = "Used by Telekom: it sets up TV and phone and updates the firmware through this." } }
  end,

  time = function()
    local S = "uci.system.system.@system[0]."
    local zones = {}
    for _, z in ipairs(dofile("/www/lua/tz_helper.lua")) do zones[#zones + 1] = { z[1], z[2] } end
    return { { title = "Time", kv = { { "Router time", os.date("%Y-%m-%d %H:%M:%S") }, { "Synchronised", state(get("uci.system.ntp.synced"), "Yes", "No") } }, form = {
      F(S .. "network_timezone", "Time zone from provider", "switch"),
      F("zone", "Time zone", "select", { virtual = true, value = get(S .. "timezone") .. "_timezone_" .. get(S .. "zonename"), options = zones, when = { S .. "network_timezone", "0" } }) },
      save = function(v, set)
        if v[S .. "network_timezone"] == "0" then set[S .. "timezone"], set[S .. "zonename"] = v.zone:match("^(.*)_timezone_(.*)$") end
      end },
      L("NTP servers", "uci.system.ntp.server.@.", { C("value", "Address", "text", { need = true, check = host }) }, { unique = "value" }) }
  end,

  maintenance = function()
    local R = "rpc.system."
    local config = "/modals/system-config-modal.lp"
    return { { title = "Backup", half = true, note = "The file holds all settings, passwords included. Restoring restarts the router.",
      actions = { { label = "Download backup", download = config, post = "export_config", file = "config.bin" } },
      upload = { url = config .. "?action=import_config", field = "configfile", label = "Restore", confirm = "All settings are replaced by those in the file and the router restarts." } },
      { title = "Restart", half = true, kv = { { "Last restart", last_restart() }, { "Scheduled", get("uci.system.scheduledreboot.enabled") == "1" and get(R .. "scheduledreboot"):gsub("[TZ]", " ") or "None" } },
        form = { F("at", "Restart time", "datetime-local", { virtual = true, value = "", need = true, check = function(v) if not v:match("^%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d$") or v <= os.date("%Y-%m-%dT%H:%M") then return "choose a time in the future" end end }) },
        submit = "Schedule", save = function(v, set)
          set[R .. "scheduledreboot"], set["uci.system.scheduledreboot.enabled"], set[R .. "scheduledrebootreason"] = v.at .. ":00Z", "1", "GUI"
        end,
        actions = { { name = "reboot", label = "Restart now", away = true, confirm = "The internet and the Wi-Fi stop for about three minutes.", run = function() return write({ [R .. "reboot"] = "GUI" }) end } } },
      { title = "Firmware", half = true, kv = { { "Active bank", get(R .. "fwupgrade.activebank") }, { "Version", get(R .. "SoftwareVersion") } },
        upload = get("uci.web.uiconfig.@uidefault.upgradefw") == "1" and { url = config .. "?action=upgradefw", field = "upgradefile", label = "Install", confirm = "Installing another firmware can remove root access and this interface. Do not unplug the router." } or nil },
      { title = "Factory reset", half = true, note = "Deletes every setting, the changes made over SSH included.",
        actions = { { name = "reset", label = "Reset", danger = true, away = true, confirm = "Everything set up on this router is lost, root access and this interface may go too.", run = function()
          if get("uci.env.var.rtfds") == "0" then proxy.set("uci.env.var.rtfda", "1") end
          return write({ [R .. "reset"] = "1" })
        end } } } }
  end,

  log = function()
    local S, rows = "uci.system.system.@system[0].", {}
    for line in get("sys.log.devicelog"):gmatch("[^\n]+") do
      local date, level, source, message = line:match("^%a+ (%a+ +%d+ %d+:%d+:%d+) %d+ %a+%.(%a+) ([^:]+): (.*)$")
      if date and not (source == "wansensing" and level == "notice") then rows[#rows + 1] = { date, { t = level, s = (level == "err" or level == "crit") and "bad" or level == "warn" and "warn" or "off" }, source, message } end
    end
    local last = {}
    for i = #rows, math.max(#rows - 199, 1), -1 do last[#last + 1] = rows[i] end
    return { { title = "System log", search = true, note = "Latest 200 entries, newest first. The routine line checks of every few seconds are left out.", cols = { "Time", "Level", "Source", "Message" }, rows = last,
      actions = { { label = "Download all", download = "/modals/logviewer-modal.lp", post = "export_log", file = "router-log.txt" } } },
      { title = "Remote syslog", form = { F(S .. "log_ip", "Address", "text", { check = ip4, hint = "Empty: off" }), F(S .. "log_port", "Port", "text", { check = num(1, 65535), hint = "Empty: 514" }) } } }
  end,

  diagnostics = function()
    local T = "rpc.system.tcpdump."
    local running, list = get(T .. "state"), {}
    for i in get(T .. "intflist"):gmatch("%S+") do list[#list + 1] = { i, i } end
    local check, ping, trace = ping_cards()
    local actions = {}
    if running == "Requested" then
      actions[1] = { name = "stop", label = "Stop", run = function() return write({ [T .. "state"] = "Complete" }) end }
    elseif running == "Complete" then
      actions[1] = { label = "Download", download = "/modals/diagnostics-tcpdump-modal.lp", post = "tcpdump_download", file = "capture.pcap" }
      actions[2] = { name = "clean", label = "Delete", run = function() return write({ [T .. "state"] = "None" }) end }
    end
    return { check, ping, trace, { title = "Packet capture", submit = "Start", busy = running == "Requested", actions = actions,
      kv = { { "State", running == "Requested" and "Running" or running == "Complete" and "Ready to download" or "Not started" } },
      form = running ~= "Requested" and { F(T .. "interface", "Interface", "select", { options = list }), F(T .. "count", "Max packets", "text", { need = true, check = num(1, 30000) }) } or nil,
      save = function(_, set) set[T .. "saveonusb"], set[T .. "state"] = "0", "Requested" end } }
  end,
}

local BOARD, FIRMWARE = get("uci.env.var.hardware_version"), get("uci.version.version.@version[0].version"):match("^[^-]+-[^-]+") or ""

-- Raw counters; the browser works out CPU use and speeds
local function live()
  local total, idle, i = 0, 0, 0
  for n in (readfile("/proc/stat") or ""):match("cpu ([^\n]+)"):gmatch("%d+") do
    i = i + 1
    if i <= 8 then total = total + tonumber(n) end
    if i == 4 or i == 5 then idle = idle + tonumber(n) end
  end
  local mem = readfile("/proc/meminfo") or ""
  local rx, tx = st.wan()
  ngx.update_time()
  send({ board = BOARD, fw = FIRMWARE, up = duration((readfile("/proc/uptime") or ""):match("^%d+")), t = ngx.now(), total = total, idle = idle, rx = rx, tx = tx,
    ram = 100 - math.floor((tonumber(mem:match("MemAvailable:%s*(%d+)")) or 0) * 100 / (tonumber(mem:match("MemTotal:%s*(%d+)")) or 1)),
    conns = math.floor((tonumber(readfile("/proc/sys/net/netfilter/nf_conntrack_count") or "") or 0) * 100 / (tonumber(readfile("/proc/sys/net/netfilter/nf_conntrack_max") or "") or 1)) })
end

local function card_of(page, title)
  for _, c in ipairs(PAGES[page] and PAGES[page]() or {}) do
    if c.title == title then return c end
  end
end

return function()
  if ngx.req.get_method() == "POST" then
    local v = {}
    for k, x in pairs(ngx.req.get_post_args()) do v[untaint(k)] = type(x) ~= "table" and x ~= true and untaint(x) or "" end
    local card, err = card_of(v["_page"], v["_card"]), "This page has changed, reload it"
    if card and v["_do"] == "form" and card.form then
      err = save_form(card, v)
    elseif card and v["_do"] == "row" and card.list then
      err = save_row(card, v["_row"] or "", v)
    elseif card and v["_do"] == "delete" and card.list then
      err = delete_row(card, v["_row"])
    elseif card and v["_do"] == "run" then
      for _, a in ipairs(card.actions or {}) do
        if a.run and a.name == v["_name"] then err = a.run() break end
      end
    end
    -- applied after the answer, because it may restart the network under this very connection
    if not err then ngx.timer.at(0, function() proxy.apply() end) end
    send({ error = err, move = card and card.move })
  end

  local page = untaint(ngx.req.get_uri_args().page or "")
  if page == "live" then live() end
  if page == "history" then send(history(untaint(ngx.req.get_uri_args().days or "") == "7" and 7 or 1)) end
  if not PAGES[page] then ngx.exit(ngx.HTTP_NOT_FOUND) end
  send(PAGES[page]())
end

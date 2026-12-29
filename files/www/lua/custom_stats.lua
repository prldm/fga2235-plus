-- Shared helpers for the custom cards (added 2026-12-29)
local M = {}
local proxy = require("datamodel")

function M.readfile(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local d = f:read("*a")
  f:close()
  return d
end

function M.get(path)
  local r = proxy.get(path)
  return r and r[1] and string.untaint(r[1].value) or ""
end

function M.esc(s)
  return (tostring(s or ""):gsub("[&<>\"']", { ["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;", ['"'] = "&quot;", ["'"] = "&#39;" }))
end

function M.row(label, value)
  return '<tr><th>' .. label .. '</th><td>' .. M.esc(value) .. '</td></tr>'
end

function M.bytes(b)
  if b >= 1073741824 then return string.format("%.2f GB", b / 1073741824) end
  if b >= 1048576 then return string.format("%.1f MB", b / 1048576) end
  return string.format("%.0f KB", b / 1024)
end

function M.mbit(bps)
  return string.format("%.1f Mbit/s", (bps or 0) * 8 / 1000000)
end

-- WAN byte counters: received, sent
function M.wan()
  local l = (M.readfile("/proc/net/dev") or ""):match("pppoe%-wan:%s*([^\n]+)")
  if not l then return 0, 0 end
  local c = {}
  for n in l:gmatch("%d+") do c[#c + 1] = tonumber(n) end
  return c[1] or 0, c[9] or 0
end

local function sample()
  ngx.update_time()
  local total, idle, i = 0, 0, 0
  for n in (M.readfile("/proc/stat") or ""):match("cpu ([^\n]+)"):gmatch("%d+") do
    i = i + 1
    if i <= 8 then total = total + tonumber(n) end
    if i == 4 or i == 5 then idle = idle + tonumber(n) end
  end
  local rx, tx = M.wan()
  return { t = ngx.now(), total = total, idle = idle, rx = rx, tx = tx }
end

-- CPU % and WAN speed (bytes/s). The result is shared by the cards of one page view.
local last
function M.rates()
  ngx.update_time()
  if last and ngx.now() - last.t < 2 then return last end
  local a = sample()
  ngx.sleep(0.4)
  local b = sample()
  local dt = math.max(b.t - a.t, 0.1)
  local dc = b.total - a.total
  last = {
    t = b.t,
    cpu = dc > 0 and math.floor((dc - (b.idle - a.idle)) * 100 / dc + 0.5) or 0,
    down = math.max(b.rx - a.rx, 0) / dt,
    up = math.max(b.tx - a.tx, 0) / dt,
  }
  return last
end

-- CPU, RAM and connection table use in percent
function M.load()
  local mem = M.readfile("/proc/meminfo") or ""
  local total = tonumber(mem:match("MemTotal:%s*(%d+)")) or 0
  local avail = tonumber(mem:match("MemAvailable:%s*(%d+)")) or 0
  local count = tonumber(M.readfile("/proc/sys/net/netfilter/nf_conntrack_count") or "") or 0
  local max = tonumber(M.readfile("/proc/sys/net/netfilter/nf_conntrack_max") or "") or 0
  return M.rates().cpu, total > 0 and math.floor((total - avail) * 100 / total) or 0,
    max > 0 and math.floor(count * 100 / max) or 0
end

-- Ask a DNS server for example.com. Returns milliseconds, or nil when it does not answer.
function M.dnstime(server)
  local ip, port = server:match("^([^#]+)#?(%d*)$")
  local sock = ngx.socket.udp()
  sock:settimeout(400)
  if not sock:setpeername(ip, tonumber(port) or 53) then return nil end
  local id = string.char(math.random(0, 255), math.random(0, 255))
  ngx.update_time()
  local t = ngx.now()
  local ok = sock:send(id .. "\1\0\0\1\0\0\0\0\0\0\7example\3com\0\0\1\0\1")
  local d = ok and sock:receive()
  sock:close()
  if not d or d:sub(1, 2) ~= id or #d < 12 or d:byte(4) % 16 ~= 0 then return nil end
  ngx.update_time()
  return math.max(math.floor((ngx.now() - t) * 1000 + 0.5), 1)
end

-- dnsmasq upstreams: general = { {path=,value=} }, domains = { "/domain/server" }
function M.dnsservers()
  local general, domains = {}, {}
  for _, v in ipairs(proxy.get("uci.dhcp.dnsmasq.@dnsmasq.server.") or {}) do
    local value = string.untaint(v.value)
    if value:sub(1, 1) == "/" then
      domains[#domains + 1] = value
    elseif value ~= "" then
      general[#general + 1] = { path = string.untaint(v.path) .. string.untaint(v.param), value = value }
    end
  end
  return general, domains
end

-- DNS over HTTPS: dnsmasq asks /usr/bin/xdoh. Returns the name of the provider and
-- whether the queries are encrypted right now, or nil when it is not in use.
M.doh = "127.0.0.1#5053"
M.dohproviders = { { "cloudflare", "Cloudflare" }, { "google", "Google" }, { "adguard", "AdGuard (blocks ads)" } }
function M.dohstate(general)
  if not general[1] or general[1].value ~= M.doh then return nil end
  local name, chosen = "", M.get("uci.xdoh.main.provider")
  for _, p in ipairs(M.dohproviders) do
    if p[1] == chosen then name = p[2]:match("^%w+") end
  end
  local now = M.readfile("/tmp/xdoh/state") or ""
  return name, now:match("^https") ~= nil, now:match("^plain ([^\n]*)")
end

-- DNS servers the provider assigned to the internet connection
function M.providerdns()
  local list = {}
  for ip in (M.readfile("/tmp/resolv.conf.ppp") or ""):gmatch("nameserver%s+(%d+%.%d+%.%d+%.%d+)") do
    list[#list + 1] = ip
  end
  return list
end

-- Does normal browsing use the provider's DNS servers?
function M.usesprovider(general)
  if #general == 0 or M.get("uci.dhcp.dnsmasq.@dnsmasq.noresolv") ~= "1" then return true end
  local provider = {}
  for _, ip in ipairs(M.providerdns()) do provider[ip] = true end
  for _, s in ipairs(general) do
    if not provider[s.value] then return false end
  end
  return true
end

return M

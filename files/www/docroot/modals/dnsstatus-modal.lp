--pretranslated: do not change this file
-- Custom modal (added 2026-12-29)
gettext.textdomain('webui-core')

local ui_helper = require("web.ui_helper")
local post_helper = require("web.post_helper")
local message_helper = require("web.uimessage_helper")
local st = require("custom_stats")
local session = ngx.ctx.session
if not session or not session:hasAccess("/modals/dnsstatus-modal.lp") then
  ngx.exit(ngx.HTTP_FORBIDDEN)
end
local TABLE = '<table class="table table-striped table-condensed"><tbody>'

local general, domains = st.dnsservers()
local editable = #general >= 2
local D = "uci.dhcp.dnsmasq.@dnsmasq."

local function validServer(value, object, key)
  local ok = post_helper.validateStringIsIP(4)(value)
  local a = ok and tonumber(string.untaint(value):match("^(%d+)%."))
  if not a or a == 0 or a == 127 or a >= 224 or string.untaint(value) == st.get("uci.network.interface.@lan.ipaddr") then
    return nil, "Enter the IPv4 address of a DNS server."
  end
  return true
end

local content, help = {}, {}
if editable then
  content, help = post_helper.handleQuery(
    { dns1 = general[1].path, dns2 = general[2].path, rebind = D .. "rebind_protection" },
    { dns1 = validServer, dns2 = validServer, rebind = post_helper.validateBoolean })
end

ngx.print(ui_helper.createHeader("DNS Status", false, false))
ngx.print('<div class="modal-body update"><form class="form-horizontal" method="post" action="modals/dnsstatus-modal.lp"><fieldset>')
ngx.print(ui_helper.createMessages(message_helper.popMessages()))
ngx.print('<legend>DNS servers</legend>')
local provider = st.providerdns()
if editable then
  if #provider >= 2 then
    ngx.print(ui_helper.createSwitch("Use Telekom DNS", "telekom_dns", st.usesprovider(st.dnsservers()) and "1" or "0"))
  end
  ngx.print(ui_helper.createInputText("Primary", "dns1", content.dns1, nil, help and help.dns1))
  ngx.print(ui_helper.createInputText("Secondary", "dns2", content.dns2, nil, help and help.dns2))
  ngx.print([[<div class="control-group"><label class="control-label">Quick choice</label><div class="controls">
<span class="btn xd-set" data-a="1.1.1.1" data-b="1.0.0.1">Cloudflare</span>
<span class="btn xd-set" data-a="9.9.9.9" data-b="149.112.112.112">Quad9</span>
<span class="btn xd-set" data-a="8.8.8.8" data-b="8.8.4.4">Google</span></div></div>]])
  ngx.print(ui_helper.createSwitch("Rebind protection", "rebind", content.rebind))
  ngx.print('<p>Rebind protection drops answers in which an outside name points to a home address. DNS stops for a few seconds after saving.</p>')
else
  ngx.print('<p>Two general DNS servers are needed in the dnsmasq settings before they can be edited here.</p>')
end
ngx.print('</fieldset></form><legend>Live check</legend>' .. TABLE)
for _, s in ipairs(st.dnsservers()) do
  local ms = st.dnstime(s.value)
  ngx.print(st.row(st.esc(s.value), ms and ms .. " ms" or "no answer"))
end
local ms = st.dnstime("127.0.0.1")
ngx.print(st.row("Router (used by your devices)", ms and ms .. " ms" or "no answer"))
ngx.print(st.row("In use", st.usesprovider(st.dnsservers()) and "Telekom DNS" or "Custom DNS"))
ngx.print('</tbody></table>')
if #domains > 0 then
  ngx.print('<legend>Telekom service names (sent to Telekom only)</legend>' .. TABLE)
  for _, d in ipairs(domains) do
    local name, server = d:match("^/([^/]+)/(.*)$")
    ngx.print(st.row(st.esc(name or d), server or ""))
  end
  ngx.print('</tbody></table>')
end
ngx.print('</div>')
ngx.print(ui_helper.createFooter())
if editable then
  ngx.print([[<script>
$("#modal-no-change").hide();
$("#modal-changes").show();
]] .. string.format('var telekomDns = ["%s", "%s"];', provider[1] or "", provider[2] or "") .. [[

function setDns(a, b) {
  $("input[name=dns1]").val(a);
  $("input[name=dns2]").val(b);
}
function lockDns() {
  $("input[name=dns1], input[name=dns2]").prop("readonly", $("input[name=telekom_dns]").val() == "1");
}
$("input[name=telekom_dns]").change(function () {
  if ($(this).val() == "1") { setDns(telekomDns[0], telekomDns[1]); } else { setDns("1.1.1.1", "1.0.0.1"); }
  lockDns();
});
$(".xd-set").click(function () {
  if ($("input[name=telekom_dns]").val() == "1") { $("input[name=telekom_dns]").closest(".switch").click(); }
  setDns($(this).data("a"), $(this).data("b"));
});
lockDns();
</script>]])
end

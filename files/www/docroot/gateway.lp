--pretranslated: do not change this file
 
-- Enable localization
gettext.textdomain('webui-core')
local ui_helper = require("web.ui_helper")
local content_helper = require("web.content_helper")
local post_helper = require("web.post_helper")
local web = require("web.web")
local session = ngx.ctx.session
local role = session:getrole()
local proxy = require("datamodel")
local bridged = require("bridgedmode_helper")
local assistance = require("web.assistance")
local assistance_value = require("web.assistance")
local assistant = assistance_value.getAssistant('remote')
local message_helper = require("web.uimessage_helper")
local variant_helper = require("variant_helper")
local variantHelper = post_helper.getVariant(variant_helper, "GatewayPage", "gateway")
local current_user = session:getrole()
local ui_helper = require ("web.ui_helper")
local json = require("dkjson")
local showSignInButton = post_helper.getVariantValue(variantHelper, "showSignInButton")
local tp = require("tch.tableprint")
local changeMyPwd = T"Change my password"
local changePwd = T"Change Password"

local ledmap = {
    state = "uci.env.custovar.ledstate"
  }
content_helper.getExactContent(ledmap)
	
if post_helper.getVariantValue(variantHelper, "profileSettings") then
  changeMyPwd = T"Profile Settings"
end
if post_helper.getVariantValue(variantHelper, "accessKey") then
  changePwd = T"Change Access Key"
end

local function getFirmwareVersion()
  local firmwareVersion = proxy.get("rpc.system.fwupgrade.activeversion") or proxy.get("rpc.system.SoftwareVersion") or {}
  return firmwareVersion[1] and firmwareVersion[1].value or ""
end

local cui = {
  nsplink = "uci.web.uiconfig.@uidefault.nsplink",
  nsplogo = "uci.web.uiconfig.@uidefault.nsplogo",
  advanced = "uci.web.uiconfig.@uidefault.alwaysadvanced",
  timestamp = "uci.version.version.@version[0].timestamp",
  schedule_reboot_get = "uci.system.scheduledreboot.enabled",
  system_time = "sys.time.CurrentLocalTime",
  sytem_reboot_time = "rpc.system.scheduledreboot",
  wizard_accessed = "uci.system.system.@system[0].wizard_accessed",
	telco = "uci.env.custovar.telco",
	telco_rip = "uci.env.custovar.telco_rip",
}
content_helper.getExactContent(cui)

if cui.telco == "" then
	cui.telco=cui.telco_rip
end

local year= cui.timestamp
local current_year = (string.sub(year,1,4))

local logo_class =  post_helper.getVariantValue(variantHelper, "nspLogo") and (cui["nsplogo"]:match("(.+)%.") and string.format('class="%s"', cui["nsplogo"]:match("(.+)%.")) or "") or ""
local stylesheet = cui["nsplogo"]:match("internode") and "/css/internode.css" or "/css/gw.css"

local function resetReboot(path, value)
  proxy.set(path, value)
  ngx.header.content_type = "application/json"
  ngx.print('{ "success":"true" }')
  ngx.timer.at(0, function()
    proxy.apply()
  end)
  ngx.exit(ngx.HTTP_OK)
end

if ngx.req.get_method() == "POST" then
  local post_args = ngx.req.get_post_args()
	tp(post_args)
	tp(post_args.led_switch)
	if post_args.led_switch == "1" then
		proxy.set("uci.env.custovar.ledstate","1")
		proxy.set("uci.ledfw.brightness.@brightness[0].green", "1")
		proxy.set("uci.ledfw.brightness.@brightness[0].red", "1")
		proxy.set("uci.ledfw.brightness.@brightness[1].green", "1")
		proxy.set("uci.ledfw.brightness.@brightness[1].red", "1")
		proxy.set("uci.ledfw.brightness.@brightness[2].green", "1")
		proxy.set("uci.ledfw.brightness.@brightness[3].green", "1")
		proxy.set("uci.ledfw.brightness.@brightness[4].green", "1")
		proxy.set("uci.ledfw.brightness.@brightness[5].green", "1")
		proxy.set("uci.ledfw.brightness.@brightness[7].green", "1")
		proxy.set("uci.ledfw.brightness.@brightness[7].red", "1")
		proxy.set("uci.ledfw.brightness.@brightness[8].green", "1")
		proxy.apply()
		return resetReboot("rpc.system.reboot", "GUI")
	elseif post_args.led_switch == "0" then
		proxy.set("uci.env.custovar.ledstate","0")
		proxy.set("uci.ledfw.brightness.@brightness[0].green", "0")
		proxy.set("uci.ledfw.brightness.@brightness[0].red", "0")
		proxy.set("uci.ledfw.brightness.@brightness[1].green", "0")
		proxy.set("uci.ledfw.brightness.@brightness[1].red", "0")
		proxy.set("uci.ledfw.brightness.@brightness[2].green", "0")
		proxy.set("uci.ledfw.brightness.@brightness[3].green", "0")
		proxy.set("uci.ledfw.brightness.@brightness[4].green", "0")
		proxy.set("uci.ledfw.brightness.@brightness[5].green", "0")
		proxy.set("uci.ledfw.brightness.@brightness[7].green", "0")
		proxy.set("uci.ledfw.brightness.@brightness[7].red", "0")
		proxy.set("uci.ledfw.brightness.@brightness[8].green", "0")
		proxy.apply()
		--return resetReboot("rpc.system.reboot", "GUI")
	end
	
  if not post_helper.getVariantValue(variantHelper, "passwordReminder") then
    if post_args.passwordchange == "dontremind" then
      local result = content_helper.getMatchedContent("uci.web.user.", {name = session:getusername()})
      if result and #result > 0 then
        if proxy.set(result[1].path .. "password_reminder", "0") then
          proxy.apply()
        end
      end
    end
  end
  if post_args.do_signout then
    session:logout()
    -- Now we redirect to / until we find a better solution
    -- Otherwise, the current page might be rendered while the default user is not allowed to see it
    -- since the access was checked for the user "before" logging out
    -- TODO: find a more elegant solution, in session module?
    if post_helper.getVariantValue(variantHelper, "signoutSession") then
      ngx.redirect("/");
    else
      ngx.exec("/");
    end
  end
end

function string:split( inSplitPattern, outResults )
  if not outResults then
    outResults = { }
  end
  local theStart = 1
  local theSplitStart, theSplitEnd = string.find( self, inSplitPattern, theStart )
  while theSplitStart do
    table.insert( outResults, string.sub( self, theStart, theSplitStart-1 ) )
    theStart = theSplitEnd + 1
    theSplitStart, theSplitEnd = string.find( self, inSplitPattern, theStart )
  end
    table.insert( outResults, string.sub( self, theStart ) )
  return outResults
end

local function subtract2Minutes(myString)
  local time_get = myString:split(":")
  local time_split_get = ""
  if((time_get[2] == "00") or (time_get[2] == "01"))then
    time_get[2] = 60+time_get[2]
    if((time_get[1] == "00"))then
      time_get[1]="23"
    elseif(time_get[1] == "01")then
      time_get[1] = "00"
    else
      time_get[1] = time_get[1]-01
    end
  end

  time_get[2] = time_get[2]-02
  time_get[1] = string.format("%02d", time_get[1])
  time_get[2] = string.format("%02d", time_get[2])
  if time_get[3] == nil then
    time_split_get = time_get[1] ..":".. time_get[2]
  else
    time_split_get = time_get[1] ..":".. time_get[2]..":"..time_get[3]
  end
  return time_split_get
end

if ngx.var.request_method == "GET" and ngx.req.get_uri_args().getSessionStatus == "true" then
  ngx.header.content_type = "application/json"
  local role = session:getrole()
  ngx.print(json.encode({current_role = role}))
  ngx.exit(ngx.OK)
end

if ngx.var.request_method == "GET" and ngx.req.get_uri_args().action == "scheduleReboot" then
  local systemSplitsec = cui["sytem_reboot_time"]:split("Z")[1]:split("T")[2]
  local temp_time = cui["sytem_reboot_time"]:split("T")[1].."T"..subtract2Minutes(systemSplitsec).."Z"
  local systemtime_get = proxy.get("sys.time.CurrentLocalTime")
  systemtime_get = systemtime_get[1].value
  ngx.header.content_type = "application/json"
  local alertMsg = T"Gateway is going to reboot within 2 minutes, Save your changes"
  local popupHeader = T"Reboot Schedule"
  ngx.print('{"systemTime":"'.. string.untaint(systemtime_get) ..'", "rebootTime":"'.. string.untaint(temp_time) ..'", "alertMsg":"'..alertMsg ..'", "popupHeader":"'.. popupHeader ..'"}')
  ngx.exit(ngx.OK)
end
message_helper.popMessages()

-- The old view with all the cards is still at /gateway.lp?classic=1
local classic = ngx.req.get_uri_args().classic == "1" or not session:hasAccess("/ajax/app.lua")
local function modified(file)
  return file .. "?" .. (require("lfs").attributes("/www/docroot" .. file, "modification") or "")
end
  ngx.print('\
\
<!DOCTYPE HTML>\
');  ngx.print( string.format('<html lang="%s">', gettext.language()) ); ngx.print('\
  <head>\
    <meta http-equiv="X-UA-Compatible" content="IE=Edge,chrome=1">\
    <meta name="viewport" content="width=device-width, initial-scale=1.0">\
    <meta charset="UTF-8">\
    <meta name="CSRFtoken" content="');  ngx.print( session:getCSRFtoken() ); ngx.print('">\
    <meta name="Advanced" content="');  ngx.print( cui.advanced ); ngx.print('">\
		<link rel="icon" href="/img/favicon-16x16.png" sizes="16x16" />\
    <link href="');  ngx.print( stylesheet ); ngx.print('" rel="stylesheet">\
    <link href="/css/responsive.css" rel="stylesheet">\
    <!--[if IE 7]><link rel="stylesheet" href="/css/font-awesome-ie7.css"><![endif]-->\
    <script src="/js/main-min.js?');  ngx.print(getFirmwareVersion()); ngx.print('"></script>\
    <script src="/js/asmcrypto-min.js"></script>\
    <script src="/js/chart-min.js"></script>\
		<link href = "');  ngx.print(modified("/css/DT_color_style.css")); ngx.print('" rel = "stylesheet">\
    ');  if not classic then ngx.print('<link href="' .. modified("/css/app.css") .. '" rel="stylesheet">') end ngx.print('\
    <script src="/js/jquery-eval-patch.js"></script>\
    <!--[if lt IE 9]> <script src="/js/media-min.js"></script> <![endif]-->\
\
    ');  if post_helper.getVariantValue(variantHelper, "textAlignment") then   ngx.print('\
      <style>\
             @media screen and (max-width: 1200px) and (min-width: 1000px){\
               .smallcard .content {font-size: 97%;}\
               .smallcard .subinfos {font-size: 93%;}\
               .smallcard .simple-desc {inline-size: auto;}\
             }\
             @media screen and (max-width: 990px) and (min-width: 767px){\
               .smallcard .content {font-size: 77%;}\
               .smallcard .ethspeedsVal {font-size: 90%;}\
               .smallcard .header #Bridge_ETH_port_4_tab, #Parental_Controls_tab, #ETH_Linespeed_tab, #Internet_Access_tab {font-size: 80%;}\
               .smallcard .subinfos {font-size: 100%;}\
               .smallcard .simple-desc {inline-size: auto;}\
             }\
             @media screen and (max-width: 765px) and (min-width: 260px){\
               .smallcard .ethspeedsVal {line-height: 15px;}\
             }\
      </style>\
    ');  end   ngx.print('\
\
    <title>');  ngx.print( T"Gateway" ); ngx.print('</title>\
  </head>\
\
<body>\
    ');  if not post_helper.getVariantValue(variantHelper, "hideDemoBuildInformation") and web.isDemoBuild() then   ngx.print('\
    <div style="color: red; font-weight: bold; text-align: center; font-size:x-large; line-height:150%; background-color: yellow; border: 2px solid; border-color: red; border-radius: 4px;">Demo build, unofficial Technicolor SW, not suitable for deployment!</div>\
    ');  end   ngx.print('\
   <!-- Schedule Reboot message-->\
    ');  if post_helper.isFeatureEnabled("schedulereboot", role) and cui.schedule_reboot_get == "1" then   ngx.print('\
      <div style="color: red; font-weight: bold; text-align: center; font-size:x-large; line-height:150%; background-color: yellow; border: 2px solid; border-color: red; border-radius: 4px;">A Reboot has been scheduled on ');  ngx.print(cui.sytem_reboot_time); ngx.print('</div>\
    ');  end  ngx.print('\
  <div class="feedback">\
\
  </div>\
    <div class="container">\
		<div class="rleft2"></div>\<div class="row fixheigh">'); 
        local attri ={ select = {style ="width:auto; padding-top:7px; padding-bottom:7px; margin:auto; height: 36px"}}
        local html = {}
        -- Name and load rings; the script below refreshes them
        html[#html + 1] = [[<div class="topbar-name"><svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="3" y="13" width="18" height="7" rx="2"/><path d="M7 16.5h.01M11 16.5h.01M15 13V9M11.5 6.5a5 5 0 0 1 7 0M9.2 4a8.4 8.4 0 0 1 11.6 0"/></svg>Technicolor FGA2235</div>]]
        if session:hasAccess("/modals/sysstatus-modal.lp") then
          local cpu, ram, conns = 0, 0, 0
          if classic then cpu, ram, conns = require("custom_stats").load() end
          html[#html + 1] = '<div class="topbar-rings" data-toggle="modal" data-remote="modals/sysstatus-modal.lp" data-id="sysstatus-modal">'
          for _, r in ipairs({ { "CPU", cpu }, { "RAM", ram }, { "Conntrack", conns } }) do
            html[#html + 1] = string.format('<div class="ring" data-value="%.0f"><svg width="36" height="36" viewBox="0 0 36 36" aria-hidden="true"><circle cx="18" cy="18" r="15"/><circle class="ring-value" cx="18" cy="18" r="15" pathLength="100" transform="rotate(-90 18 18)"/></svg><div><b></b><small>%s</small></div></div>', r[2], r[1])
          end
          html[#html + 1] = [[</div><script>
$(function () {
  var rings = $(".topbar-rings .ring");
  function show(values) {
    rings.each(function (i) {
      var v = Math.max(0, Math.min(100, values[i]));
      $(this).toggleClass("ring-warn", v >= (i == 1 ? 85 : 70)).toggleClass("ring-bad", v >= (i == 1 ? 93 : 90));
      $(this).find(".ring-value").css("stroke-dasharray", v + " 100");
      $(this).find("b").text(v + "%");
    });
  }
  show(rings.map(function () { return +$(this).data("value"); }).get());
  window.showRings = show;
  var timer = window.setInterval(function () {
    if (document.hidden || document.getElementById("app")) { return; }
    $.ajax({ url: "/modals/sysstatus-modal.lp?data=1&auto_update=true", dataType: "text", cache: false, global: false })
      .done(function (t) {
        if (/^\d+ \d+ \d+$/.test(t)) { show(t.split(" ").map(Number)); } else { window.clearInterval(timer); }
      });
  }, 10000);
});
</script>]]
        end
				html[#html + 1] = [[<div class="control-group topbar-leds">]]
					html[#html + 1] = [[<label class="control-label">LEDs</label>]]
					if ledmap.state == "1" then
						html[#html + 1] = string.format('<div id="switch_led" class="switch switchOn tooltip-on" data-placement="top" data-original-title="%s">', T"Enable/Disable all LEDs")
							html[#html + 1] = [[<div class="switcher switcherOn" texton="ON" textoff="OFF" valon="1" valoff="0">]]
							html[#html + 1] = [[</div>]]
							html[#html + 1] = [[<input value="1" type="hidden" name="led_switch" id="led_switch">]]
					else
						html[#html + 1] = string.format('<div id="switch_led" class="switch tooltip-on" data-placement="top" data-original-title="%s">', T"Enable/Disable all LEDs")
							html[#html + 1] = [[<div class="switcher" texton="ON" textoff="OFF" valon="1" valoff="0">]]
							html[#html + 1] = [[</div>]]
							html[#html + 1] = [[<input value="0" type="hidden" name="led_switch" id="led_switch">]]
					end
					html[#html + 1] = [[</div>]]
				html[#html + 1] = [[</div>]]
        html[#html + 1] = [[<div class="pull-right signin" style="padding-right:10px">]]
        if not bridged.isBridgedMode() and session:hasAccess("/modals/wizard-modal.lp") then
          html[#html + 1] = '<div class="btn" id="wizard-btn" data-toggle="modal" data-remote="modals/wizard-modal.lp">' .. T"Setup Wizard" .. '</div>'
        end
        if session:isdefaultuser() then
          if showSignInButton then
            html[#html + 1] = '<a href="login.lp" class="btn" id="signin">'
            html[#html + 1] = T"Sign in"
            html[#html + 1] = '</a>'
          else
            html[#html + 1] = '<a href="https://fiber.google.com/myfiber/" class="btn" id="signin-myfiber">'
            html[#html + 1] = T"My Fiber"
            html[#html + 1] = '</a>'
            html[#html + 1] = '<a href="https://fiber.google.com/support/" class="btn" id="customer-support">'
            html[#html + 1] = T"Customer Support"
            html[#html + 1] = '</a>'
          end
        else
            html[#html + 1] = [[          <div class="btn-group" id="logged">
                    <button class="btn"> ]]
            html[#html + 1] = session:getusername()
            html[#html + 1] = [[ </button>
                    <button class="btn dropdown-toggle" data-toggle="dropdown">
                      <span class="caret"></span>
                    </button>
                    <ul class="dropdown-menu pull-right"> ]]
            if session:getusername() ~= assistant:username() then
                html[#html + 1] = [[ <li><a tabindex="-1" href="/password.lp" id="changepass"> ]]
                html[#html + 1] = changeMyPwd
                html[#html + 1] = [[ </a></li><li class="divider"></li> ]]
            end
            html[#html + 1] = classic and '<li><a tabindex="-1" href="/">New view</a></li>' or '<li><a tabindex="-1" href="/gateway.lp?classic=1">Classic view</a></li>'
            html[#html + 1] = [[ <li><a tabindex="-1" href="/" id="signout"> ]]
            html[#html + 1] = T"Sign out"
            html[#html + 1] = [[</a></li></ul></div>]]
        end
        html[#html + 1] = [[</div>]]

        html[#html + 1] = [[<div class="pull-right signin" style="padding-right:10px" >]]
        if post_helper.getVariantValue(variantHelper, "showLanguageSelect") and cui.telco == "AT" then
          html[#html + 1] = ui_helper.createLanguageSelect('webui-core', gettext.language(), attri)
        end
        html[#html + 1] = [[</div>]]

        ngx.print(html)
          ngx.print('\
    </div>\
    <div id="maincontent" class="');  ngx.print(classic and "row rmargin" or ""); ngx.print('">\
      ');  
        local lp = require("web.lp")
        local cards = require("cards")
        if classic then
          for _,v in pairs(cards.cards()) do
            lp.include(v)
          end
        else
          ngx.print('<div id="app"></div>')
        end
        ngx.print('\
    </div>\
    ');  
      local lp = require("web.lp")
      lp.setpath("/www/docroot/")
      lp.include("change-access-key.lp")
      ngx.print('\
    <div class="rleft-footer"></div>\
    <div class="row">\
			<div class="copyright span12 footercontent-main-top">\
				<div class="pull-left">\
						<img class = "logo" src = "/img/T_Logo_3c_n_DE.png" style="max-height:35px;">\
				</div>\
			</div>\
			<div class="copyright span12 footercontent-main">\
				<span>&copy; Technicolor '); ngx.print(current_year); ngx.print('</span>\
			</div>\
		</div>\
  </div>\
\
<script type="text/javascript">\
');  if post_helper.isFeatureEnabled("langAuto", role) then   ngx.print('\
  $(\'#webui_language\').prepend(\'<option value="auto">Auto</option>\');\
');  end   ngx.print('\
var wizard  = \'');  ngx.print(post_helper.getVariantValue(variantHelper, "wizard")); ngx.print('\'\
var wizard_accessed = \'');  ngx.print(cui.wizard_accessed); ngx.print('\'\
var current_role = \'');  ngx.print(current_user); ngx.print('\';\
var processMsg=\'');  ngx.print(T"Processing"); ngx.print('\';\
var openMsg = \'');  ngx.print(T"Loading..."); ngx.print('\';\
var waitMsg = \'');  ngx.print(T"Please wait..."); ngx.print('\';\
var loginMsg =\'');  ngx.print(T"Login Expired. Reloading."); ngx.print('\';\
var okButton = \'');  ngx.print(T"Ok"); ngx.print('\';\
var cancelButton = \'');  ngx.print(T"Cancel"); ngx.print('\';\
var poperrorMsg = \'');  ngx.print(T"Same site cannot be added for multiple times"); ngx.print('\';\
var errorMsg = \'');  ngx.print(T"Please enter the valid URL"); ngx.print('\';\
var errorGroup = new Array("');  ngx.print(T"Internal Server Error occured, please contact administrator"); ngx.print('", "');  ngx.print(T"The requested file is not found! Please try again after some time"); ngx.print('", "');  ngx.print(T"The server is currently unavailable, Please try again after some time"); ngx.print('", "');  ngx.print(T"The server timed out waiting for the request"); ngx.print('", "');  ngx.print(T"The request could not be performed due to some error"); ngx.print('");\
var ledtext = {\
   "explanation" : "');  ngx.print(T"Enabling the LED's need a reboot. Do you want to reboot?"); ngx.print('",\
   "header1" : "');  ngx.print(T'LEDs'); ngx.print('",\
   "reboot" : "');  ngx.print(T'Rebooting...'); ngx.print('",\
}\
var total_width = $(window).width();\
var total_heigth = $(window).height();\
var maincontent_heigth = $("#maincontent").height();\
var maincontent_top = $("#maincontent").position().top;\
var bottom_heigth = 150;\
var main_margin_num = total_heigth - (maincontent_heigth + maincontent_top) - bottom_heigth;\
if ( main_margin_num < 1){\
		main_margin_num = 0;\
	}\
var main_margin = main_margin_num.toString() + "px";\
if (total_width > 767){\
	$(".rmargin").css({"margin-bottom":main_margin});\
};\
$(window).resize(function(){\
	total_width = $(window).width();\
	total_heigth = $(window).height();\
	maincontent_heigth = $("#maincontent").height();\
	maincontent_top = $("#maincontent").position().top;\
	bottom_heigth = 150;\
	main_margin_num = total_heigth - (maincontent_heigth + maincontent_top) - bottom_heigth;\
	if ( main_margin_num < 1){\
		main_margin_num = 0;\
	}\
	main_margin = main_margin_num.toString() + "px";\
	if (total_width > 767){\
		$(".rmargin").css({"margin-bottom":main_margin});\
	}\
	else{\
		$(".rmargin").css({"margin-bottom":"0px"});\
	};\
});\
');  if classic then ngx.print('$("body").on("click", "#close-config, #cancel-config", function () { tch.showProgress("Please wait"); });') end ngx.print('\
</script>\
<script src="/js/gateway.js"></script>\
<script src="/js/led-state.js"></script>\
');  if not classic then ngx.print('<script src="' .. modified("/js/app.js") .. '"></script>') end ngx.print('\
</body>\
</html>\
'); 
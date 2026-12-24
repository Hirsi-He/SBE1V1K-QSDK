-- FanchmWRT 语言切换（服务端提交 luci.main.lang）
-- 浏览器端的 session 无权 commit uci，这里由 Lua 控制器以 root 身份写配置。
module("luci.controller.fwx_lang", package.seeall)

function index()
	entry({"admin", "fwx_lang"}, call("set_lang"), nil).leaf = true
end

function set_lang()
	local lang = luci.http.formvalue("lang")
	if lang == "en" then
		lang = "en"
	elseif lang == "zh_cn" then
		lang = "zh_cn"
	else
		lang = nil
	end
	if lang then
		local uci = require "luci.model.uci".cursor()
		uci:set("luci", "main", "lang", lang)
		uci:commit("luci")
	end
	luci.http.redirect(luci.dispatcher.build_url("admin", "fwx_dashboard"))
end
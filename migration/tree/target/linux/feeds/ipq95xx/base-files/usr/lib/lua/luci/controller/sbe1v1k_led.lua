module("luci.controller.sbe1v1k_led", package.seeall)

local fs = require "nixio.fs"
local sys = require "luci.sys"
local http = require "luci.http"
local disp = require "luci.dispatcher"
local uci = require "luci.model.uci".cursor()

local SCENARIOS = { "boot", "normal", "fault" }
local ACTIONS = { solid = true, blink = true, breathe = true, rainbow = true }

local function valid_color(c)
	if type(c) ~= "string" then return false end
	return c:match("^#%x%x%x%x%x%x$") ~= nil
end

function index()
	entry({"admin", "system", "sbe1v1k-led"}, template("sbe1v1k_led"), "LED 配置", 66)
	entry({"admin", "system", "sbe1v1k-led", "apply"}, call("action_apply")).leaf = true
end

function action_apply()
	local changed = false

	for _, s in ipairs(SCENARIOS) do
		local color = http.formvalue(s .. "_color") or "#00c000"
		local action = http.formvalue(s .. "_action") or "solid"
		local bri = tonumber(http.formvalue(s .. "_brightness") or "60") or 60
		local speed = tonumber(http.formvalue(s .. "_speed") or "2000") or 2000

		if not valid_color(color) then color = "#00c000" end
		if not ACTIONS[action] then action = "solid" end
		if bri < 1 then bri = 1 elseif bri > 100 then bri = 100 end
		if speed < 100 then speed = 100 elseif speed > 20000 then speed = 20000 end

		uci:set("sbe1v1k-led", s, "led")
		uci:set("sbe1v1k-led", s, "enabled", "1")
		uci:set("sbe1v1k-led", s, "color", color)
		uci:set("sbe1v1k-led", s, "action", action)
		uci:set("sbe1v1k-led", s, "brightness", tostring(bri))
		uci:set("sbe1v1k-led", s, "speed", tostring(speed))
		changed = true
	end

	if changed then
		uci:commit("sbe1v1k-led")
		sys.call("sync")
		-- 立即按新配置重新渲染当前场景
		sys.call("/etc/init.d/sbe1v1k-led reload >/dev/null 2>&1 &")
	end

	http.redirect(disp.build_url("admin/system/sbe1v1k-led") .. "?saved=1")
end

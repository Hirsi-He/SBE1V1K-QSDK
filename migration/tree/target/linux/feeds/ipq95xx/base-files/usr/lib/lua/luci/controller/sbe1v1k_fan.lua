module("luci.controller.sbe1v1k_fan", package.seeall)

local fs = require "nixio.fs"
local sys = require "luci.sys"
local http = require "luci.http"
local disp = require "luci.dispatcher"

local CONFDIR = "/etc/sbe1v1k"
local CONF = CONFDIR .. "/fan.conf"
local MIN_TEMP = 30

local DEFAULTS = {
	normal      = "30:10,35:20,40:30,45:40,50:60,55:80,60:90,65:90,70:100,80:100",
	quiet       = "45:10,50:20,55:30,60:40,65:55,70:70,75:85,80:100,90:100",
	performance = "30:30,35:45,40:60,45:75,50:90,55:100,70:100",
	full        = "30:40,35:55,40:70,45:85,50:100,60:100",
}

local function ensure_mount()
	sys.call("mkdir -p " .. CONFDIR ..
		"; grep -q ' " .. CONFDIR .. " ' /proc/mounts || mount -t ext4 /dev/mmcblk0p35 " ..
		CONFDIR .. " 2>/dev/null")
end

local function valid_curve(s, failsafe)
	local n, last_t, last_p, max_t = 0, -1, -1, 0
	if type(s) ~= "string" or s == "" then return false, "曲线为空" end
	for pair in s:gmatch("[^,]+") do
		local t, p = pair:match("^(%d+):(%d+)$")
		if not t then return false, "曲线格式错误（应为 温度:转速）" end
		t, p = tonumber(t), tonumber(p)
		if t < MIN_TEMP or t > 100 then
			return false, "温度点必须在 " .. MIN_TEMP .. "–100°C 之间"
		end
		if t <= last_t then return false, "温度点必须严格递增" end
		if p < 0 or p > 100 or p < last_p then
			return false, "转速必须 0–100% 且不能随温度下降"
		end
		last_t, last_p, max_t = t, p, t
		n = n + 1
	end
	if n < 2 then return false, "至少需要两个曲线点" end
	if last_p ~= 100 then return false, "最后一个点必须是 100%" end
	if max_t > failsafe then
		return false, "100% 必须出现在失效温度（" .. failsafe .. "°C）之前"
	end
	return true
end

function index()
	entry({"admin", "system", "sbe1v1k-fan"}, template("sbe1v1k_fan"), "风扇", 65)
	entry({"admin", "system", "sbe1v1k-fan", "apply"}, call("action_apply")).leaf = true
	entry({"admin", "system", "sbe1v1k-fan", "status"}, call("action_status")).leaf = true
end

function action_status()
	local d = fs.readfile("/var/run/sbe1v1k-fancontrol.json") or "{}"
	http.prepare_content("application/json")
	http.write(d)
end

function action_apply()
	ensure_mount()

	local profile = http.formvalue("profile") or "normal"
	if DEFAULTS[profile] == nil then profile = "normal" end

	local step = (http.formvalue("step") == "1") and "1" or "0"
	local smooth = (http.formvalue("smooth") == "1") and "1" or "0"
	local hysteresis = tonumber(http.formvalue("hysteresis") or "3") or 3
	local interval = tonumber(http.formvalue("interval") or "5") or 5
	local failsafe = tonumber(http.formvalue("failsafe") or "90") or 90

	if hysteresis < 1 or hysteresis > 10 then hysteresis = 3 end
	if interval < 2 or interval > 30 then interval = 5 end
	if failsafe < 70 or failsafe > 110 then failsafe = 90 end

	local curves = {}
	for _, name in ipairs({"normal", "quiet", "performance", "full"}) do
		local s = http.formvalue("curve_" .. name)
		if s == nil or s == "" then s = DEFAULTS[name] end
		local ok, why = valid_curve(s, failsafe)
		if not ok then
			http.redirect(disp.build_url("admin/system/sbe1v1k-fan") .. "?err=" ..
				http.urlencode(why or "曲线无效"))
			return
		end
		curves[name] = s
	end

	local out = {
		"PROFILE=" .. profile,
		"STEP=" .. step,
		"SMOOTH=" .. smooth,
		"HYSTERESIS=" .. hysteresis,
		"INTERVAL=" .. interval,
		"FAILSAFE=" .. failsafe,
		"MIN_TEMP=" .. MIN_TEMP,
		"CURVE_NORMAL=" .. curves.normal,
		"CURVE_QUIET=" .. curves.quiet,
		"CURVE_PERFORMANCE=" .. curves.performance,
		"CURVE_FULL=" .. curves.full,
	}
	local f = io.open(CONF, "w")
	if not f then
		http.redirect(disp.build_url("admin/system/sbe1v1k-fan") .. "?err=" ..
			http.urlencode("写入持久分区失败"))
		return
	end
	f:write(table.concat(out, "\n") .. "\n")
	f:close()
	sys.call("sync")
	-- Ask the running daemon to reload immediately (SIGHUP), without a
	-- procd stop/start cycle; fall back to starting it if it is not running.
	sys.call("p=$(cat /var/run/sbe1v1k-fancontrol.pid 2>/dev/null); " ..
		"[ -n \"$p\" ] && kill -HUP \"$p\" 2>/dev/null || /etc/init.d/sbe1v1k-fancontrol start")
	http.redirect(disp.build_url("admin/system/sbe1v1k-fan") .. "?saved=1")
end
module("luci.controller.sbe1v1k", package.seeall)

local fs = require "nixio.fs"
local sys = require "luci.sys"
local http = require "luci.http"
local disp = require "luci.dispatcher"

local CONFDIR = "/etc/sbe1v1k"
local CONF = CONFDIR .. "/wifi.conf"

local function ensure_mount()
	sys.call("mkdir -p " .. CONFDIR ..
		"; grep -q ' " .. CONFDIR .. " ' /proc/mounts || mount -t ext4 /dev/mmcblk0p35 " ..
		CONFDIR .. " 2>/dev/null")
end

local function read_conf()
	ensure_mount()
	local t = {}
	local d = fs.readfile(CONF)
	if d then
		for k, v in d:gmatch("([%w_]+)=(.-)\n") do t[k] = v end
	end
	return t
end

local function write_conf(t)
	ensure_mount()
	local order = {
		"UNIFY", "MLO",
		"SSID", "KEY", "ENC", "ENC_2G", "ENC_5G", "ENC_6G",
		"BW_2G", "BW_5G", "BW_6G", "CH_2G", "CH_5G", "CH_6G",
		"EN_2G", "EN_5G", "EN_6G",
		"LEGACY", "LEGACY_SSID", "LEGACY_KEY",
		"SSID_2G", "KEY_2G", "SSID_5G", "KEY_5G", "SSID_6G", "KEY_6G"
	}
	local out = {}
	for _, k in ipairs(order) do out[#out + 1] = k .. "=" .. (t[k] or "") end
	local f = io.open(CONF, "w")
	if not f then return false end
	f:write(table.concat(out, "\n") .. "\n")
	f:close()
	sys.call("sync")
	return true
end

function index()
	-- Route only; the stock "Wireless" menu is redirected here by
	-- /www/luci-static/resources/view/network/wireless.js, so no extra menu.
	entry({"admin", "network", "sbe1v1k"}, template("sbe1v1k"))
	entry({"admin", "network", "sbe1v1k", "apply"}, call("action_apply")).leaf = true
end

function action_apply()
	local old = read_conf()
	local function fv(k, def)
		local v = http.formvalue(k)
		if v == nil or v == "" then
			if old[k] ~= nil and old[k] ~= "" then return old[k] end
			return def
		end
		return v
	end
	local t = {
		UNIFY = (http.formvalue("unify") == "1") and "1" or "0",
		MLO = (http.formvalue("mlo") == "1") and "1" or "0",
		SSID = fv("ssid", "OpenWrt"),
		KEY = fv("key", ""),
		ENC = fv("enc", "sae"),
		ENC_2G = fv("enc_2g", "psk2"),
		ENC_5G = fv("enc_5g", "psk2"),
		ENC_6G = fv("enc_6g", "psk2"),
		BW_2G = fv("bw_2g", "EHT20"),
		BW_5G = fv("bw_5g", "EHT160"),
		BW_6G = fv("bw_6g", "EHT80"),
		CH_2G = fv("ch_2g", "6"),
		CH_5G = fv("ch_5g", "36"),
		CH_6G = fv("ch_6g", "49"),
		EN_2G = http.formvalue("en_2g") and "1" or "0",
		EN_5G = http.formvalue("en_5g") and "1" or "0",
		EN_6G = http.formvalue("en_6g") and "1" or "0",
		LEGACY = http.formvalue("legacy") and "1" or "0",
		LEGACY_SSID = fv("legacy_ssid", "OpenWrt-Legacy"),
		LEGACY_KEY = fv("legacy_key", ""),
		SSID_2G = fv("ssid_2g", "OpenWrt"),
		KEY_2G = fv("key_2g", ""),
		SSID_5G = fv("ssid_5g", "OpenWrt-5G"),
		KEY_5G = fv("key_5g", ""),
		SSID_6G = fv("ssid_6g", "OpenWrt-6G"),
		KEY_6G = fv("key_6g", ""),
	}
	local function validenc(e)
		return e == "none" or e == "psk" or e == "psk2" or e == "psk-mixed"
			or e == "sae" or e == "sae-mixed" or e == "owe"
	end
	local function needkey(e) return e ~= "none" and e ~= "owe" end
	if not validenc(t.ENC) then t.ENC = "sae" end
	if not validenc(t.ENC_2G) then t.ENC_2G = "psk2" end
	if not validenc(t.ENC_5G) then t.ENC_5G = "psk2" end
	if not validenc(t.ENC_6G) then t.ENC_6G = "psk2" end
	local err
	if t.UNIFY == "0" then
		t.MLO = "0"
		-- 分开模式默认命名：2.4G 沿用主名称，5G/6G 加后缀
		if t.SSID_2G == "" or t.SSID_2G == "OpenWrt-2G" then t.SSID_2G = t.SSID end
		if t.SSID_5G == "" or t.SSID_5G == "OpenWrt-5G" then t.SSID_5G = t.SSID .. "-5G" end
		if t.SSID_6G == "" or t.SSID_6G == "OpenWrt-6G" then t.SSID_6G = t.SSID .. "-6G" end
		-- 名称不能重复（大小写不敏感）
		local seen = {}
		local function chk(s)
			if s == nil or s == "" then return end
			local k = s:lower()
			if seen[k] then err = "dup" end
			seen[k] = true
		end
		if t.EN_2G == "1" then chk(t.SSID_2G) end
		if t.EN_5G == "1" then chk(t.SSID_5G) end
		if t.EN_6G == "1" then chk(t.SSID_6G) end
	end
	-- MLO 需要 SAE；默认用 WPA2/WPA3 混合（sae-mixed）在 MLD 内部兼容老 WPA2/2.4G 设备；
	-- 6GHz 不允许 WPA2-PSK，开启 6G 时退回纯 SAE。
	if t.MLO == "1" then
		if t.EN_6G == "1" then t.ENC = "sae" else t.ENC = "sae-mixed" end
	end
	if t.ENC ~= "sae" and t.ENC ~= "sae-mixed" and t.ENC ~= "psk2" then t.ENC = "sae" end
	-- 不再创建同名的 WPA2 兼容 BSS（避免同一 SSID 两套 BSS 让手机反复横跳）
	t.LEGACY = "0"
	if t.UNIFY == "1" then
		if t.SSID == "" or (needkey(t.ENC) and #t.KEY < 8) then err = "key" end
	else
		if t.EN_2G == "1" and (t.SSID_2G == "" or (needkey(t.ENC_2G) and #t.KEY_2G < 8)) then
			err = "key"
		elseif t.EN_5G == "1" and (t.SSID_5G == "" or (needkey(t.ENC_5G) and #t.KEY_5G < 8)) then
			err = "key"
		elseif t.EN_6G == "1" and (t.SSID_6G == "" or (needkey(t.ENC_6G) and #t.KEY_6G < 8)) then
			err = "key"
		end
	end
	-- 5G 160MHz 只能用 36-64 / 100-128（149-165 只有 80MHz）；80MHz 不能用 165
	if t.EN_5G ~= "0" and not err then
		local ch5 = tonumber(t.CH_5G) or 36
		if t.BW_5G == "EHT160" then
			if not ((ch5 >= 36 and ch5 <= 64) or (ch5 >= 100 and ch5 <= 128)) then err = "ch5" end
		elseif t.BW_5G == "EHT80" then
			if ch5 > 161 then err = "ch5" end
		end
	end
	if err then
		http.redirect(disp.build_url("admin/network/sbe1v1k") .. "?err=" .. err)
		return
	end
	if not write_conf(t) then
		http.redirect(disp.build_url("admin/network/sbe1v1k") .. "?err=write")
		return
	end
	sys.exec("/usr/sbin/sbe1v1k-wifi-apply apply >/tmp/sbe1v1k-apply.log 2>&1 &")
	http.redirect(disp.build_url("admin/network/sbe1v1k") .. "?saved=1")
end
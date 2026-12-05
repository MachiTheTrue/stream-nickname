-- Stream Nickname (Paladins 8.1, id paladins-streamnickname-81): shows a nickname instead of the
-- local player's account name on this PC's screen, for streams and screen shares.
--
--   lib/sn_text.lua    nickname rules and the text mask (pure Lua)
--   lib/sn_config.lua  settings (tempest.config / tempest.save_config)
--   lib/sn_game.lua    the game's own copies of the name (UI data, player info), learnt and rewritten
--   lib/sn_hooks.lua   text on its way to the screen (GFx natives, name functions)
--   lib/sn_native.lua  text pushed by the game's C++ code (native hooks, Win64; the only raw memory access)
--   lib/sn_lang.lua    the mod's texts (8 languages)
--   lib/sn_fonts.lua   the windows' fonts (Windows TTFs, for Cyrillic and CJK texts)
--   lib/sn_keys.lua    the shortcut that opens the window, and changing it
--   lib/sn_ui.lua      quick start and settings windows
--
-- Local only: nothing is sent; the game functions called are LocalPlayer.GetNickname (read only) and,
-- for text pushed by the C++ code, the engine's string copy on a name about to be shown (lib/sn_native.lua).
-- The account name and the platform (Steam) name are kept in memory for the session, never written
-- to a file, the log or the mod's windows.

local VERSION = "0.4.0"
local AUTHOR, DISCORD = "Machi Konno", "machi.konno"
local COMMAND = "streamnick"
local PLATFORM_EVERY = 10   -- seconds between two asks of the platform (Steam) name
local PLATFORM_FIRST = 1    -- until it is found: the menus written before it would keep it
local CHAT_EVERY = 0.25     -- seconds between two passes over the chat lines kept by the UI data

local Text = require("lib.sn_text")
local Config = require("lib.sn_config")
local Game = require("lib.sn_game")
local Hooks = require("lib.sn_hooks")
local Native = require("lib.sn_native")
local L = require("lib.sn_lang")
local Fonts = require("lib.sn_fonts")
local Keys = require("lib.sn_keys")
local MatchId = require("lib.sn_matchid")
local View = require("lib.sn_ui")

local function log(fmt, ...)
	tempest.log("[streamnick] " .. string.format(fmt, ...))
end

-- Survives a hot reload: Tempest drops the old hooks, keys and command itself.
shared.streamnick = shared.streamnick or {}
local S = shared.streamnick
S.names = S.names or {}     -- account names seen this session (memory only)
S.retired = S.retired or {} -- nicknames used earlier this session: never taken for an account name
S.orig = S.orig or {}       -- originals of the rewritten game copies, by object and property
S.fonts = S.fonts or {}
S.match_ids = S.match_ids or {} -- match IDs seen on screen this session (memory only, never logged)     -- the windows' font sets (lib/sn_fonts.lua), kept so a reload reuses them
if S.captured then
	ui.capture(false)
	S.captured = false
end

local cfg = Config.read()
local A = { cfg = cfg, S = S, view = nil, draft = cfg.nickname, shown = 0, hooks = nil, m = nil,
	command = COMMAND, queue = {}, version = VERSION, author = AUTHOR, discord = DISCORD,
	game_language = "en", fonts = nil }

local function save()
	for k, v in pairs(Config.save(cfg)) do cfg[k] = v end
end

-- Every text the hooks see: the account name(s) -> the nickname, then the match ID -> asterisks.
local function mask(s)
	local out, changed = Text.mask(s, A.m)
	if cfg.match_id then
		local hidden, id_changed = MatchId.mask(out, S.match_ids)
		if id_changed then return hidden, true end
	end
	return out, changed
end

function A.rebuild()
	A.m = cfg.enabled and Text.context(S.names, cfg.nickname, S.tag) or nil
end

local function restore_copies(nick)
	local pc = tempest.local_player()
	if pc then
		Game.restore((Game.slots(pc)), S, nick)
		Game.restore(Game.chat_slots(pc), S, nick)
	end
	A.shown = 0
end

-- The native text hooks go with the game copies switch. Their state lives in `shared`, so a hot
-- reload removes the previous ones before installing its own.
local function native_on()
	if S.native then return end
	local st, why = Native.enable(mask, log)
	S.native = st
	log("native text: %s", st and "hooks active" or ("not available, " .. tostring(why)))
end

local function native_off()
	Native.disable(S.native)
	S.native = nil
end
native_off()

local function hooks_on()
	if A.hooks then return end
	A.hooks = Hooks.enable(mask)
	for _, f in ipairs(A.hooks.failed) do log("hook not available: %s (%s)", f.spec, f.why) end
	log("hooks: %d of %d active", #A.hooks.ids, A.hooks.total)
	if cfg.game_copies then native_on() end
end

local function hooks_off()
	Hooks.disable(A.hooks)
	A.hooks = nil
	native_off()
end

function A.open(view)
	A.game_language = L.resolve("auto")
	L.set(L.resolve(cfg.language))
	A.draft = cfg.nickname
	A.view = view
end

function A.close()
	A.typing_key, A.key_msg = false, nil
	if A.view == "onboarding" and not cfg.onboarded then
		cfg.onboarded = true
		save()
	end
	A.view = nil
end

function A.set_enabled(on)
	if on and cfg.nickname == "" then
		A.open("settings")
		return
	end
	if on == cfg.enabled then return end
	if not on then restore_copies(cfg.nickname) end
	cfg.enabled = on
	save()
	if on then hooks_on() else hooks_off() end
	A.rebuild()
	tempest.toast(on and L.t("toast_on", cfg.nickname) or L.t("toast_off"))
end

function A.apply_nickname(nick)
	if nick == cfg.nickname then return end
	if cfg.enabled then restore_copies(cfg.nickname) end
	if cfg.nickname ~= "" then S.retired[#S.retired + 1] = cfg.nickname end
	cfg.nickname = nick
	A.draft = nick
	save()
	A.rebuild()
end

function A.start(nick)
	A.apply_nickname(nick)
	A.set_enabled(true)
	A.close()
end

function A.set_game_copies(on)
	if not on and cfg.enabled then restore_copies(cfg.nickname) end
	cfg.game_copies = on
	save()
	if cfg.enabled then
		if on then native_on() else native_off() end
	end
end

function A.set_match_id(on)
	cfg.match_id = on
	save()
end

function A.set_language(lang)
	cfg.language = lang
	save()
	L.set(L.resolve(lang))
end

local function toggle_settings()
	if A.view then A.close() else A.open("settings") end
end

-- Key and command callbacks only queue: the work runs in the next frame, on the game thread.
local function later(fn)
	A.queue[#A.queue + 1] = fn
end

-- The shortcut (cfg.hotkey). While a new one is being typed in the settings window (A.typing_key), it
-- does nothing, so the keys typed go to the window.
local function bind_hotkey()
	if A.key_id then tempest.off_key(A.key_id) end
	A.key_id = tempest.on_key(cfg.hotkey, function()
		if A.typing_key then return false end
		later(toggle_settings)
		return true
	end)
end
bind_hotkey()

-- A new shortcut from the settings window: saved and bound when usable; else nil, why, by whom.
function A.set_hotkey(spec)
	local why, who = Keys.check(spec)
	if why then return nil, why, who end
	cfg.hotkey = spec
	save()
	bind_hotkey()
	return true
end

tempest.command(COMMAND, function(_, rest)
	local arg = Text.trim(rest):lower()
	later(function()
		if arg == "on" then
			A.set_enabled(true)
		elseif arg == "off" then
			A.set_enabled(false)
		else
			toggle_settings()
		end
	end)
end, "Stream Nickname: settings window; '" .. COMMAND .. " on' / '" .. COMMAND .. " off'")

local function frame()
	local queued = A.queue
	A.queue = {}
	for _, fn in ipairs(queued) do fn() end

	if cfg.enabled then
		local pc = tempest.local_player()
		if pc then
			local slots, pri = Game.slots(pc)
			-- the platform (Steam) name: asked every second until found, then every PLATFORM_EVERY seconds
			local platform
			local t = os.clock()
			if t >= (A.platform_next or 0) then
				A.platform_next = t + (S.platform_seen and PLATFORM_EVERY or PLATFORM_FIRST)
				platform = Game.platform_name(pc)
			end
			local had_platform = S.platform_seen
			if Game.learn(slots, pri, S, cfg.nickname, platform) then
				A.rebuild()
				if S.platform_seen and not had_platform then
					log("platform (Steam) name found (%d name(s) masked this session)", #S.names)
				else
					log("account name found (%d name(s) masked this session)", #S.names)
				end
			end
			A.shown = (cfg.game_copies and A.m) and Game.apply(slots, S, A.m, cfg.nickname) or 0
			if cfg.game_copies and A.m and t >= (A.chat_next or 0) then
				A.chat_next = t + CHAT_EVERY
				Game.apply(Game.chat_slots(pc), S, A.m, cfg.nickname)
			end
		end
	end

	if A.view then A.fonts = Fonts.tick(S.fonts, L.current, L, os.clock()) end
	View.draw(A)
	local want = A.view ~= nil
	if want ~= (S.captured == true) then
		ui.capture(want)
		S.captured = want
	end
end

if cfg.enabled then hooks_on() end
A.rebuild()
if not cfg.onboarded then A.open("onboarding") end
ui.on_draw(frame)
log("loaded v%s (masking %s, %s or console '%s')", VERSION, cfg.enabled and "on" or "off", cfg.hotkey, COMMAND)

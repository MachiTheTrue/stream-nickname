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
--   lib/sn_matchid.lua the match ID on the scoreboard (label from the game's localization, lang.find)
--   lib/sn_alias.lua   made-up names for the other players (option, off by default)
--   lib/sn_ui.lua      quick start and settings windows
--
-- Local only: nothing is sent; the game functions called are LocalPlayer.GetNickname (read only) and,
-- for text pushed by the C++ code, the engine's string copy on a name about to be shown (lib/sn_native.lua).
-- The account name and the platform (Steam) name are kept in memory for the session, never written
-- to a file, the log or the mod's windows; the other players' names too.

local VERSION = "0.6.0"
local AUTHOR, DISCORD = "Machi Konno", "machi.konno"
local COMMAND = "streamnick"
local PLATFORM_EVERY = 10   -- seconds between two asks of the platform (Steam) name
local PLATFORM_FIRST = 1    -- until it is found: the menus written before it would keep it
local CHAT_EVERY = 2        -- seconds between two safety passes over the newest chat lines; a new chat
                            -- line (AddChatMsg) brings the next pass forward to the next 0.25 s
local CHAT_TAIL = 10        -- chat lines read per channel in those passes (new lines come last)
local COPIES_EVERY = 0.25   -- seconds between two passes (4 a second at most, never every frame)
local FRIENDS_EVERY = 5     -- seconds between two readings of the friends list (option, menus only)
local CACHE_MAX = 256       -- texts whose masked result is remembered (the UI sets the same texts again and again)
local ID_SPOTS = 4          -- GFx objects remembered as showing the match ID (the scoreboard's label)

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
S.fonts = S.fonts or {}     -- the windows' font sets (lib/sn_fonts.lua), kept so a reload reuses them
S.match_ids = S.match_ids or {} -- match IDs seen on screen this session (memory only, never logged)
S.id_spots = S.id_spots or {}   -- the GFx objects showing a match ID in this world (memory only, see note_id)
S.others = S.others or {}   -- the other players { name, tag, alias } (memory only, see Game.learn_others)
S.aliases = S.aliases or {} -- their made-up names by real name: the same one all session (memory only)
S.alias_used = S.alias_used or {}
S.party = S.party or {}     -- the other party members' real names, in the party's order (memory only)
S.renames = {}              -- the names chosen for them in the settings, by real name (memory only)
-- What the text hooks and the frame cost, counted for this run (tests; the Tempest profiler times it).
S.perf = { masks = 0, cache_hits = 0, copy_passes = 0, chat_passes = 0, chat_lines = 0, id_checks = 0 }
if S.captured then
	ui.capture(false)
	S.captured = false
end

local cfg = Config.read()
local A = { cfg = cfg, S = S, view = nil, draft = cfg.nickname, shown = 0, hooks = nil, m = nil,
	command = COMMAND, queue = {}, version = VERSION, author = AUTHOR, discord = DISCORD,
	game_language = "en", fonts = nil, others = {}, cache = {}, cache_id = {}, cached = 0, active = false, next_pass = 0 }

-- The match ID label, in the game's language, from the game's own localization.
local id_language = L.game_code()
local id_label = MatchId.setup(lang.find, { id_language, "INT" })

-- A name is chosen for a party member.
local function renaming()
	for i = 1, Config.PARTY do
		if cfg["party_" .. i] ~= "" then return true end
	end
	return false
end

-- Other players' names are replaced: by made-up ones (option) or by the ones chosen for the party.
local function other_names()
	return cfg.others or renaming()
end

local function save()
	for k, v in pairs(Config.save(cfg)) do cfg[k] = v end
end

-- Every text the hooks see: the account name(s) -> the nickname, the other players' names -> the ones
-- chosen for the party or their made-up ones (option), then the match ID -> asterisks.
-- The UI sets the same texts again and again (a scoreboard row, a menu label every frame), so each
-- result is remembered: a text seen before costs one table lookup. The cache is emptied whenever the
-- result could change (names, nickname, option, a new match ID) and when it grows past CACHE_MAX.
-- Results: the text, whether it changed, whether a match ID was hidden in it.
local function compute(s)
	local out, changed = Text.mask(s, A.m)
	for _, m in ipairs(A.others) do
		local shown, hit = Text.mask(out, m)
		if hit then out, changed = shown, true end
	end
	if cfg.others then
		local shown, hit = Game.known(out, S)
		if hit then out, changed = shown, true end
	end
	if cfg.match_id then
		local alone = MatchId.alone(out)
		if alone then return alone, true, false end   -- not a spot to check: a page rewritten when opened
		local hidden, id_changed = MatchId.mask(out, S.match_ids)
		if id_changed then return hidden, true, true end
	end
	return out, changed, false
end

local function forget()
	A.cache, A.cache_id, A.cached = {}, {}, 0
end

local learn_party, learn_others

local function mask(s)
	if not A.active or type(s) ~= "string" then return s, false, false end
	local hit = A.cache[s]
	if hit ~= nil then
		S.perf.cache_hits = S.perf.cache_hits + 1
		if hit then return hit, true, A.cache_id[s] == true end
		return s, false, false
	end
	S.perf.masks = S.perf.masks + 1
	-- Champion select writes a player's name once, as soon as it arrives: before the next pass.
	if not S.in_match and other_names() then
		local pc = tempest.local_player()
		learn_party(pc)
		if cfg.others then learn_others(pc) end
	end
	local ids = #S.match_ids
	local out, changed, id = compute(s)
	if #S.match_ids ~= ids or A.cached >= CACHE_MAX then forget() end   -- a new ID changes other results
	A.cache[s] = changed and out or false
	A.cache_id[s] = id or nil
	A.cached = A.cached + 1
	return out, changed, id
end

-- The scoreboard's match ID label is set by the game's C++ code at its own moments (when the
-- scoreboard is built or updated), not each time Tab opens it. A text hook only sees those moments:
-- after the option was off and comes back on, the label already on screen would keep the number.
-- So the hooks tell which GFx object showed a match ID (note_id); whenever a switch changes, and four
-- times a second while the option is on, refresh_ids hides it again on that object, or puts the
-- number back once the option is off. Memory only: the number is never logged or written.
local function note_id(ptr, member, raw, shown)
	for _, spot in ipairs(S.id_spots) do
		if spot.ptr == ptr and spot.member == member then
			spot.raw, spot.shown = raw, shown
			return
		end
	end
	if #S.id_spots >= ID_SPOTS then table.remove(S.id_spots, 1) end
	S.id_spots[#S.id_spots + 1] = { ptr = ptr, member = member, raw = raw, shown = shown }
end

local function spot_text(o, member)
	if member then return o:GetString(member) end
	return o:GetText()
end

local function set_spot(o, member, s)
	if member then o:SetString(member, s) else o:SetText(s) end
end

local function refresh_ids()
	S.perf.id_checks = S.perf.id_checks + 1
	local keep = {}
	for _, spot in ipairs(S.id_spots) do
		local o = tempest.object(spot.ptr)
		if o and o:is_a("GFxUI.GFxObject") then
			keep[#keep + 1] = spot
			local now = spot_text(o, spot.member)
			if cfg.match_id then
				local out, _, id = mask(now)
				if id then
					spot.raw, spot.shown = now, out
					set_spot(o, spot.member, out)
				end
			elseif now == spot.shown then
				set_spot(o, spot.member, spot.raw)
			end
		end
	end
	S.id_spots = keep
end

-- The shortest text, in UTF-16 characters, that can hold something to mask: the native hooks do not
-- read shorter ones (math.huge: nothing to mask, every call returns at once). A name counts its own
-- length; a match ID needs its label and at least MIN_DIGITS digits ("Match ID: 123456" = 15). With
-- Tab open the scoreboard sets its short cells (kills, damage...) every frame: they are skipped.
local function min_units()
	if other_names() and not S.in_match then return Text.MIN_REAL end   -- names not met yet (mask)
	local min = math.huge
	for name in pairs(S.renames) do min = math.min(min, Native.units(name)) end
	if cfg.others then
		for _, o in ipairs(S.others) do min = math.min(min, Native.units(o.name)) end
	end
	if A.m then
		for _, name in ipairs(S.names) do min = math.min(min, math.max(Native.units(name), Text.MIN_REAL)) end
	end
	if cfg.match_id then
		if not S.in_match then min = math.min(min, MatchId.MIN_ALONE) end   -- the match history
		for _, label in ipairs(MatchId.labels) do min = math.min(min, Native.units(label) + MatchId.MIN_DIGITS) end
	end
	return min
end

-- The masks of the other players' names, after a change in S.party, in S.others or in the settings. A
-- name chosen for a party member goes before a made-up one.
local function retune_others()
	A.others, S.renames = {}, {}
	for i, name in ipairs(S.party) do
		local chosen = cfg["party_" .. i] or ""
		if chosen ~= "" then
			S.renames[name] = chosen
		end
	end
	if cfg.others then
		for _, o in ipairs(S.others) do
			A.others[#A.others + 1] = Text.context({ o.name }, S.renames[o.name] or o.alias, o.tag)
		end
	end
	for name, chosen in pairs(S.renames) do A.others[#A.others + 1] = Text.context({ name }, chosen) end
	forget()
	Native.tune(S.native, min_units())
end

-- The party members' places. An empty party keeps the last ones: the match may not list them.
function learn_party(pc)
	if not pc or not renaming() then return end
	local party = Game.party(pc)
	if #party > 0 and table.concat(party, "\n") ~= table.concat(S.party, "\n") then
		S.party = party
		retune_others()
	end
end

function learn_others(pc)
	if pc and Game.learn_others(Game.others(pc), S, cfg.nickname) then retune_others() end
end

local function learn_friends(pc, t)
	if S.in_match or t < (A.friends_next or 0) then return end
	A.friends_next = t + FRIENDS_EVERY
	if Game.learn_friends(pc, S, cfg.nickname) then forget() end
end

local sync_hooks

local function retune()
	retune_others()
	A.active = A.m ~= nil or cfg.match_id or other_names()
	A.ids_due = true    -- the next pass hides (or shows) the match ID again where it is on screen
	A.next_pass = 0
	sync_hooks()
end

function A.rebuild()
	A.m = cfg.enabled and Text.context(S.names, cfg.nickname, S.tag) or nil
	A.all_due = true   -- the next pass rewrites the home screen and every chat line once
	retune()
end

local function restore_copies(nick)
	A.active = false   -- the text hooks let the real name back on the home screen; retune() sets it again
	local pc = tempest.local_player()
	if pc then
		Game.restore(Game.home_slots(pc), S, nick)
		Game.restore((Game.slots(pc)), S, nick)
		Game.restore(Game.chat_slots(pc), S, nick)
	end
	A.shown = 0
end

-- A new chat line: the chat copies are reread at the next pass instead of waiting for CHAT_EVERY.
local function on_chat()
	A.chat_due = true
end

local function native_off()
	Native.disable(S.native)
	S.native = nil
end
native_off()   -- a hot reload: the previous run's native hooks are removed before new ones are set

-- Only the hooks the switches and the screen need (each call of a hook costs a round trip through Lua;
-- with Tab open the scoreboard sets its texts every frame, thousands of calls a second):
--   names (masking on): every event hook; with the game copies, until the match starts, the native
--     SetText, SetString and INVOKE (menus, party, champion select, the 5v5 loading card). In the
--     match the names come from the rewritten player info and the event hooks.
--   other players: the same hooks, and the native SetText in the match too (their player info is
--     never rewritten).
--   match ID: the GFx text event hooks and the native SetText (the C++ scoreboard sets "Match ID: %d"
--     on its text field through UGFxObject::SetText).
function sync_hooks()
	local names, ids = cfg.enabled or other_names(), cfg.match_id
	if A.hooks and (not (names or ids) or A.hooks.names ~= names) then
		Hooks.disable(A.hooks)
		A.hooks = nil
	end
	if (names or ids) and not A.hooks then
		A.hooks = Hooks.enable({ mask = mask, on_id = note_id, on_chat = on_chat, names = names,
			real = function(name) return Game.real_name(name, S) end })
		for _, f in ipairs(A.hooks.failed) do log("hook not available: %s (%s)", f.spec, f.why) end
		log("hooks: %d of %d active", #A.hooks.ids, A.hooks.total)
	end
	local copies = other_names() or (names and cfg.game_copies)
	if not (copies or ids) then
		native_off()
		return
	end
	local menus = (copies and not S.in_match) or nil
	local want = { SET_TEXT = true, SET_STRING = menus, INVOKE = menus }
	if S.native then
		local ok, why = Native.want(S.native, want)
		if not ok then log("native text: %s", why) end
	else
		local st, why = Native.enable(mask, log, note_id, want)
		S.native = st
		log("native text: %s", st and "hooks active" or ("not available, " .. tostring(why)))
	end
	Native.tune(S.native, min_units())
end

function A.open(view)
	A.game_language = L.resolve("auto")
	L.set(L.resolve(cfg.language))
	A.draft = cfg.nickname
	A.party_draft = {}
	for i = 1, Config.PARTY do A.party_draft[i] = cfg["party_" .. i] end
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
	A.all_due = on   -- copies back on: the home screen and every chat line are rewritten once
	retune()
end

function A.set_match_id(on)
	cfg.match_id = on
	save()
	retune()
end

function A.set_others(on)
	cfg.others = on
	A.friends_next = 0
	save()
	retune()
end

-- The names chosen for the party members, by place ("" = none), already checked by the window.
function A.set_party(names)
	for i = 1, Config.PARTY do cfg["party_" .. i] = names[i] end
	save()
	learn_party(tempest.local_player())
	retune()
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

-- One pass over the game's copies of the name: learn, then rewrite. The game writes these copies when
-- a screen is built (natively: no script event to hook), so they are polled, 4 times a second at most.
local function copies_pass(pc, t)
	S.perf.copy_passes = S.perf.copy_passes + 1
	local slots, pri = Game.slots(pc)
	-- the platform (Steam) name: asked every second until found, then every PLATFORM_EVERY seconds
	local platform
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
	if cfg.game_copies and A.m and A.all_due then
		local card = Game.home_slots(pc)
		Game.apply(card, S, A.m, cfg.nickname)
		log("home screen card: %d name field(s)", #card)
	end
	if cfg.game_copies and A.m and (A.all_due or A.chat_due or t >= (A.chat_next or 0)) then
		A.chat_next = t + CHAT_EVERY
		local chat = Game.chat_slots(pc, (not A.all_due) and CHAT_TAIL or nil)
		A.all_due, A.chat_due = false, false
		S.perf.chat_passes = S.perf.chat_passes + 1
		S.perf.chat_lines = S.perf.chat_lines + #chat
		Game.apply(chat, S, A.m, cfg.nickname)
	end
end

-- One pass (COPIES_EVERY): the screen the player is on, the game copies, the match ID on screen.
-- A new world (a new player controller) has new HUD objects and starts before the match: the loading
-- card hook comes back. The match has started once the controller has a pawn: that hook goes.
local function pass(t)
	local pc = tempest.local_player()
	if pc then
		local p = pc:ptr()
		if p ~= S.pc_ptr then
			S.pc_ptr, S.in_match, S.id_spots = p, false, {}
			sync_hooks()
		elseif not S.in_match and pc.Pawn ~= nil then
			S.in_match = true
			sync_hooks()
			log("match started: loading screen hook removed")
		end
		if cfg.enabled then copies_pass(pc, t) end
		if not S.in_match then learn_party(pc) end
		if cfg.others then
			learn_others(pc)
			learn_friends(pc, t)
		end
	end
	if #S.id_spots > 0 and (cfg.match_id or A.ids_due) then refresh_ids() end
	A.ids_due = false
end

local function frame()
	if #A.queue > 0 then
		local queued = A.queue
		A.queue = {}
		for _, fn in ipairs(queued) do fn() end
	end

	if cfg.enabled or cfg.match_id or other_names() or A.ids_due then
		local t = os.clock()
		if t >= A.next_pass then
			A.next_pass = t + COPIES_EVERY
			pass(t)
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

math.randomseed(os.time())   -- other made-up names at each start
A.rebuild()
if not cfg.onboarded then A.open("onboarding") end
ui.on_draw(frame)
log("loaded v%s (masking %s, %s or console '%s'; match ID label: %s)", VERSION, cfg.enabled and "on" or "off",
	cfg.hotkey, COMMAND, id_label == "lang" and ("from the game's localization, " .. id_language) or "fallback")

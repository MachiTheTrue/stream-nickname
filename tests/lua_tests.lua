-- Offline tests of Stream Nickname, run by tests/run_lua_tests.ps1 with the game's own Lua51.dll
-- (working directory = the mod folder). No game needed: `tempest`, `ui` and the game objects are mocks
-- shaped like the reflection API of types/tempest.d.lua.
--
--   1. sn_text: nickname rules, the mask (whole words, case, clan tag, idempotence)
--   2. sn_game: learning the account name from the self entries, rewriting and restoring the copies
--   3. sn_hooks: every hook installed, a refused one reported, handlers edit text and cancel nothing
--   4. sn_native: the native text hooks (SetText, SetString, invoke) on a fake address space
--   5. main.lua end to end: first launch, quick start, masking, hotkey, settings, nickname change,
--      game copies off (native hooks too), masking off, console command, hot reload, French, bad config
--   Privacy, all along: the account name never reaches the log, a toast, the config file or a window.
--
-- The version expected in the log is read from src/manifest.toml (the single source of the version).
-- The report is written to %TEMP%\streamnick_lua_tests.txt; any failure raises an error at the end.

package.path = "src/scripts/?.lua;" .. package.path

local REPORT = (os.getenv("TEMP") or ".") .. "\\streamnick_lua_tests.txt"
local passed, failed, lines = 0, 0, {}

local function note(s) lines[#lines + 1] = s end
local function section(name) note("== " .. name) end

local function check(cond, what)
	if cond then
		passed = passed + 1
	else
		failed = failed + 1
		note("FAIL " .. what)
	end
	return cond
end

local function eq(got, want, what)
	return check(got == want, what .. " (got " .. tostring(got) .. ", want " .. tostring(want) .. ")")
end

local REAL = "RealName"   -- the account name of every scenario: must never leave the game objects
local STEAM = "Steam Person"   -- the platform (Steam) name of every scenario: same rule

-- ------------------------------------------------------------------ manifest version
local VERSION
for line in io.lines("src/manifest.toml") do
	VERSION = VERSION or line:match('^version = "(%d+%.%d+%.%d+)"')
end

-- ------------------------------------------------------------------ game object mocks
-- Obj: declared properties only (an undeclared one raises, like a missing property would);
-- NIL marks a declared object property that holds nothing.
local NIL = {}
local NEXT_PTR = 0x10000
OBJS = {}   -- every mock object by address (tempest.object)

local function Obj(fields, extra)
	NEXT_PTR = NEXT_PTR + 0x40
	local ptr = NEXT_PTR
	local methods = {
		has = function(_, name) return fields[name] ~= nil end,
		ptr = function() return ptr end,
	}
	for k, v in pairs(extra or {}) do methods[k] = v end
	local o = {}
	OBJS[ptr] = o
	return setmetatable(o, {
		__index = function(_, k)
			if methods[k] then return methods[k] end
			local v = fields[k]
			if v == nil then error("no property " .. tostring(k)) end
			if v == NIL then return nil end
			return v
		end,
		__newindex = function(_, k, v)
			if fields[k] == nil then error("no property " .. tostring(k)) end
			fields[k] = v
		end,
	})
end

-- Gfx: a GFx object (GFxUI.GFxObject) with its text; returns the object and its state
-- { text, members, sets }. SetText / SetString from Lua only store (Tempest would run the hooks too).
local function Gfx(text)
	local st = { text = text, members = {}, sets = 0 }
	local o = Obj({}, {
		is_a = function(_, c) return c == "GFxUI.GFxObject" end,
		GetText = function() return st.text end,
		SetText = function(_, s) st.text, st.sets = s, st.sets + 1 end,
		GetString = function(_, m) return st.members[m] end,
		SetString = function(_, m, s) st.members[m], st.sets = s, st.sets + 1 end,
	})
	return o, st
end

-- Arr: a TArray view (userdata, like the real one): :items(), #arr and arr[i]. READS counts the
-- elements read, to check that the chat passes do not grow with the chat.
READS = 0
local function Arr(list)
	local u = newproxy(true)
	local mt = getmetatable(u)
	local function items()
		local i = 0
		return function()
			i = i + 1
			if i <= #list then READS = READS + 1 return i, list[i] end
		end
	end
	mt.__len = function() return #list end
	mt.__index = function(_, k)
		if k == "items" then return items end
		if k == "list" then return list end
		READS = READS + 1
		return list[k]
	end
	return u
end

local LOG, TOASTS, HOOKS, KEYS, CMDS = {}, {}, {}, {}, {}
local function world()
	local w = {}
	w.self_ui = Obj { bIsSelf = true, m_sName = REAL }
	w.friend = Obj { bIsSelf = false, m_sName = "Buddy" }
	w.pal = Obj { m_sName = "PalOne" }
	w.steam_pal = Obj { m_sName = "Steam Pal" }
	w.mm_self = Obj { m_sName = REAL, pPlayerData = w.self_ui }
	w.fan_pd = Obj { bIsSelf = false, m_sName = REAL .. "Fan" }
	w.mm_fan = Obj { m_sName = REAL .. "Fan", pPlayerData = w.fan_pd }
	w.mm_bot = Obj { m_sName = "Bot", pPlayerData = NIL }
	w.pri = Obj { PlayerName = REAL, c_PlayerNameWithTag = "[CLAN] " .. REAL, r_ClanTag = "CLAN" }
	w.chat_mine = Obj { m_sSender = REAL, m_sMessage = "gg" }
	w.chat_other = Obj { m_sSender = "Buddy", m_sMessage = "nice one " .. REAL .. ", " .. REAL .. "Fan" }
	local dm = Obj {
		m_Social = Obj { m_Party = Arr { w.self_ui, Obj { bIsSelf = false, m_sName = "" }, w.friend }, m_AllFriends = Arr { w.pal },
			m_PortalFriends = Arr { w.steam_pal }, m_CrossPlatformFriends = Arr {}, m_Blocks = Arr {} },
		m_Match = Obj { MatchMembers = Arr { w.mm_self, w.mm_fan, w.mm_bot } },
		m_Chat = Obj { m_AllChatData = Arr { { ChatData = Arr { w.chat_mine, w.chat_other } } } },
	}
	-- the home screen's player card: written once by the game, before any nickname; like the real
	-- GFxObject.SetText, a write from Lua goes through the mod's own text hook
	w.card, w.card_reads = {}, 0
	local function name_field()
		local st = { text = STEAM }
		w.card[#w.card + 1] = st
		return Obj({}, {
			GetText = function() w.card_reads = w.card_reads + 1 return st.text end,
			SetText = function(o, text)
				local p = { Text = text }
				for _, h in pairs(HOOKS) do
					if h.spec == "GFxUI.GFxObject.SetText" then h.fn(o, p) end
				end
				st.text = p.Text
			end,
		})
	end
	local plain = name_field()
	local card = Obj { m_PlayerName = Obj {
		m_mcNameStandard = Obj({}, { GetObject = function(_, n) return n == "TF" and plain or nil end }),
		m_mcNamePaidBattlePassStrokes = Arr { name_field(), name_field() },
	} }
	w.movie = Obj({ m_UIDataManager = dm, m_Scenes = true }, {
		map = function(_, name)
			return { get = function(_, k) return name == "m_Scenes" and k == "UIProfileMini" and card or nil end }
		end,
	})
	w.card_text = function() return w.card[1].text .. "," .. w.card[2].text .. "," .. w.card[3].text end
	-- the profile, with a past match opened
	local function entry(name, own)
		return { pDisplay = Obj { m_pData = Obj { sPlayer = name, bLocal = own or false } } }
	end
	w.past = { entry(REAL, true), entry("PastFoe"), entry("*****") }
	local profile = Obj({ m_UIScene = Obj { m_pInfos = Obj { m_pHistory = Obj { m_MatchDetails = Obj {
		m_pList = Obj { m_ListItems = Arr(w.past) } } } } } }, { is_a = function(_, c) return c == "TgClient.UIProfile" end })
	w.hud = Obj { m_pMovie = w.movie, m_PlayerCTAName = REAL, m_SceneStack = Arr { profile } }
	w.steam_asks = 0
	w.lp = Obj({}, {
		is_a = function(_, c) return c == "Engine.LocalPlayer" end,
		GetNickname = function() w.steam_asks = w.steam_asks + 1 return STEAM end,
	})
	w.foe = Obj { PlayerName = "Zed_Real", r_ClanTag = "FOE", bBot = false }
	w.bot = Obj { PlayerName = "BotBuddy", r_ClanTag = "", bBot = true }
	local gri = Obj { PRIArray = Arr { w.pri, w.foe, w.bot } }
	w.pc = Obj { myHUD = w.hud, PlayerReplicationInfo = w.pri, Player = w.lp, Pawn = NIL,
		WorldInfo = Obj { GRI = gri } }
	return w
end

-- A locally hosted range: no UI data, the player info says "Player".
local function range_world()
	local w = {}
	w.pri = Obj { PlayerName = "Player", c_PlayerNameWithTag = "Player", r_ClanTag = "" }
	w.pc = Obj { myHUD = Obj { m_pMovie = NIL }, PlayerReplicationInfo = w.pri, Player = NIL, Pawn = NIL }
	return w
end

-- ------------------------------------------------------------------ tempest mock
local CONFIG_FILE, SAVES = {}, 0
local REFUSE = {}
local PC, LANG_CODE = nil, "INT"
local DRAW
local NEXT_HOOK = 0
local KEY_IDS, NEXT_KEY = {}, 0

local function copy(t)
	local o = {}
	for k, v in pairs(t) do o[k] = v end
	return o
end

local function add_hook(kind, spec, fn)
	if REFUSE[spec] then error("cannot hook native " .. spec) end
	NEXT_HOOK = NEXT_HOOK + 1
	HOOKS[NEXT_HOOK] = { kind = kind, spec = spec, fn = fn }
	return NEXT_HOOK
end

shared = {}
LOBBY_CDO = Obj { m_PlayerCTAName = REAL }   -- the lobby HUD class default object (tempest.default_object)
tempest = {
	log = function(s) LOG[#LOG + 1] = s end,
	toast = function(s) TOASTS[#TOASTS + 1] = s end,
	config = function(defaults)
		local c = copy(defaults)
		for k, v in pairs(CONFIG_FILE) do c[k] = v end
		return c
	end,
	save_config = function(t)
		CONFIG_FILE = copy(t)
		SAVES = SAVES + 1
		return "C:/fake/paladins-streamnickname-81.toml"
	end,
	before = function(spec, fn) return add_hook("before", spec, fn) end,
	on = function(spec, fn) return add_hook("on", spec, fn) end,
	off = function(id) HOOKS[id] = nil end,
	on_key = function(spec, fn)
		NEXT_KEY = NEXT_KEY + 1
		KEYS[spec], KEY_IDS[NEXT_KEY] = fn, spec
		return NEXT_KEY
	end,
	off_key = function(id)
		if KEY_IDS[id] then KEYS[KEY_IDS[id]] = nil end
		KEY_IDS[id] = nil
	end,
	command = function(name, fn) CMDS[name] = fn end,
	local_player = function() return PC end,
	default_object = function(class) return class == "TgClient.TgLobbyHUD" and LOBBY_CDO or nil end,
	object = function(ptr) return OBJS[ptr] end,
	engine = function()
		return { GetLanguage = function() return LANG_CODE end }
	end,
}

tempest.status = function() return { arch = ARCH } end
ARCH = "x64"
-- lang.language(): the -language= start argument, else INT (used when the engine gives no language)
LANG_ARG = "INT"
-- lang.find(field, value, ext): rows of the game's Lang_<EXT>.dat; LANG_ROWS[ext][value] = MESSAGE
-- (ext nil = the game's language, LANG_GAME). LANG_FINDS counts the lookups.
LANG_GAME, LANG_FINDS = "INT", 0
LANG_ROWS = { INT = { PALADINS_MATCH_ID = "Match ID: %d" }, FRA = { PALADINS_MATCH_ID = "ID partie\194\160: %d" } }
lang = {
	language = function() return LANG_ARG end,
	find = function(field, value, ext)
		assert(field == "NAME", "rows are looked up by NAME")
		LANG_FINDS = LANG_FINDS + 1
		local msg = (LANG_ROWS[ext or LANG_GAME] or {})[value]
		if msg == nil then return nil end
		return { NAME = value, MESSAGE = msg, MSG_ID = 1 }
	end,
}
-- os.clock: each draw() moves it by CLOCK_STEP seconds (1 s: every throttled pass runs once per draw).
CLOCK, CLOCK_STEP = 1000, 1
local REAL_CLOCK = os.clock   -- kept for the informative timing at the end
os.clock = function() return CLOCK end

-- ------------------------------------------------------------------ memory mock (lib/sn_native.lua)
-- A flat fake address space: typed cells (ptr, i32, u8) and UTF-16 strings stored as Lua strings.
-- memory.call on the FString assignment copies the source text into a new "engine" buffer.
local MEM, WSTR, LIVE = {}, {}, {}
local NEXT_ADDR, ALLOCS, FREES = 0x10000, 0, 0
local CALL_FAILS = false   -- memory.call raises, as an access violation in the game's copy would
local SCAN = {}            -- signature -> hits (default: one hit each, at a fixed address)
local NATIVE_HOOKS, NEXT_NATIVE = {}, 0
local FN_ADDR = { INVOKE = 0x7000100, FSTRING_ASSIGN = 0x7000200, SET_TEXT = 0x7000300, SET_STRING = 0x7000400 }
local HOOK_FAILS = nil   -- address memory.hook refuses (raises), as Tempest would
local function new_addr(size) NEXT_ADDR = NEXT_ADDR + size + 0x100 return NEXT_ADDR end
memory = {
	readable = function(addr, len) return type(addr) == "number" and addr >= 0x10000 end,
	read_ptr = function(a) return MEM[a] or 0 end,
	read_i32 = function(a) return MEM[a] or 0 end,
	read_u8 = function(a) return MEM[a] or 0 end,
	read_wstr = function(a) return WSTR[a] end,
	write_u64 = function(a, v) MEM[a] = v return true end,
	write_i32 = function(a, v) MEM[a] = v return true end,
	write_wstr = function(a, v) WSTR[a] = v return true end,
	alloc = function(size) ALLOCS = ALLOCS + 1 local a = new_addr(size) LIVE[a] = true return a end,
	free = function(a) FREES = FREES + 1 LIVE[a] = nil return true end,
	scan = function(sig)
		if SCAN[sig] then return SCAN[sig] end
		local Native = require("lib.sn_native")
		for name, s in pairs(Native.SIGS) do if s == sig then return { FN_ADDR[name] } end end
		return {}
	end,
	hook = function(addr, fn, opts)
		if addr == HOOK_FAILS then error("hook refused (fake)") end
		NEXT_NATIVE = NEXT_NATIVE + 1
		NATIVE_HOOKS[NEXT_NATIVE] = { addr = addr, fn = fn, opts = opts }
		return NEXT_NATIVE
	end,
	unhook = function(id) local had = NATIVE_HOOKS[id] ~= nil NATIVE_HOOKS[id] = nil return had end,
	hooks = function()
		local out = {}
		for id, h in pairs(NATIVE_HOOKS) do out[#out + 1] = { id = id, addr = h.addr, mod = h.mod or "paladins-streamnickname-81" } end
		return out
	end,
	call = function(fn, dst, src)
		assert(fn == FN_ADDR.FSTRING_ASSIGN, "only the FString assignment is called")
		if CALL_FAILS then error("access violation (fake)") end
		local data = new_addr(64)
		WSTR[data] = WSTR[MEM[src]]
		MEM[dst], MEM[dst + 8], MEM[dst + 12] = data, MEM[src + 8], MEM[src + 12]
		return dst
	end,
}
-- An engine FString (Data, Num, Max) holding `text`; returns its address.
local function fstr_at(a, text)
	local data = new_addr(64)
	WSTR[data] = text
	MEM[a], MEM[a + 8], MEM[a + 12] = data, #text + 1, #text + 1
	return a
end
local function fstr(text) return fstr_at(new_addr(16), text) end
-- A TArray<ASValue>: { { t = 4, s = "text" } | { t = 2 } ... }; returns its address.
local function asargs(list)
	local arr, data = new_addr(16), new_addr(0x20 * #list)
	for i, v in ipairs(list) do
		local el = data + (i - 1) * 0x20
		MEM[el] = v.t
		if v.s then fstr_at(el + 0x10, v.s) end
	end
	MEM[arr], MEM[arr + 8], MEM[arr + 12] = data, #list, #list
	return arr
end
local function asarg_text(arr, i) return WSTR[MEM[MEM[arr] + (i - 1) * 0x20 + 0x10]] end
local function native_count() local n = 0 for _ in pairs(NATIVE_HOOKS) do n = n + 1 end return n end
local function native_hook(name)
	for _, h in pairs(NATIVE_HOOKS) do if h.addr == FN_ADDR[name or "INVOKE"] then return h end end
end

local function hook_count()
	local n = 0
	for _ in pairs(HOOKS) do n = n + 1 end
	return n
end

local function hook_for(spec)
	for _, h in pairs(HOOKS) do
		if h.spec == spec then return h end
	end
end

-- ------------------------------------------------------------------ ui mock
-- Records the text of each frame, clicks buttons and toggles checkboxes by label, types into the
-- nickname box, closes a window by id, and checks that the push / pop and begin / end pairs match.
local function enum()
	local n = 0
	return setmetatable({}, { __index = function(t, k)
		n = n + 1
		rawset(t, k, n)
		return n
	end })
end

local MOCK = { click = {}, toggle = {}, type_text = nil, combo = nil, close = {} }
-- Keyboard for the shortcut row: names (ui.Key) held down and pressed this frame; pressed keys are
-- released after the frame, as ImGui reports a press once.
local KEYS_DOWN, KEYS_PRESSED = {}, {}
local function keys(spec)
	KEYS_DOWN, KEYS_PRESSED = {}, {}
	for part in spec:gmatch("[^+]+") do
		if part == "Ctrl" or part == "Shift" or part == "Alt" then KEYS_DOWN["Left" .. part] = true
		else KEYS_PRESSED[part] = true end
	end
end
local function reset_frame()
	MOCK.shown, MOCK.disabled, MOCK.wrap, MOCK.in_window = {}, 0, 0, 0
	MOCK.colors, MOCK.vars, MOCK.fonts = 0, 0, 0
	MOCK.buttons, MOCK.windows = {}, {}
end
reset_frame()

local function label(s) return (tostring(s):gsub("##.*$", "")) end
local function show(fmt, ...)
	local s = select("#", ...) > 0 and string.format(fmt, ...) or fmt
	MOCK.shown[#MOCK.shown + 1] = s
end
local CAPTURE = false

-- Fonts: ui.add_font records each call (a path in MISSING_FONTS gives nil, as a missing file would);
-- tempest.queue keeps the function until the test runs it (QUEUED), as Tempest runs it between frames.
local FONTS_ADDED, MISSING_FONTS, QUEUED, UI_READY = {}, {}, {}, true
local function run_queued()
	local q = QUEUED
	QUEUED = {}
	for _, fn in ipairs(q) do fn() end
end
tempest.queue = function(fn) QUEUED[#QUEUED + 1] = fn end

ui = {
	WindowFlags = enum(), Cond = enum(), Col = enum(), StyleVar = enum(), Key = enum(),
	key_down = function(k)
		for name in pairs(KEYS_DOWN) do if ui.Key[name] == k then return true end end
		return false
	end,
	key_pressed = function(k, rep)
		assert(rep == false, "a shortcut key is read once, without repeat")
		for name in pairs(KEYS_PRESSED) do if ui.Key[name] == k then return true end end
		return false
	end,
	ready = function() return UI_READY end,
	add_font = function(path, size, opts)
		FONTS_ADDED[#FONTS_ADDED + 1] = { path = path, size = size, opts = opts }
		if MISSING_FONTS[path] then return nil end
		return { path = path }
	end,
	with_font = function(font, fn) MOCK.fonts = MOCK.fonts + 1 MOCK.font_used = font fn() MOCK.fonts = MOCK.fonts - 1 end,
	push_color = function(idx) assert(idx, "unknown colour") MOCK.colors = MOCK.colors + 1 end,
	pop_color = function(n) MOCK.colors = MOCK.colors - n end,
	push_var = function(idx) assert(idx, "unknown style var") MOCK.vars = MOCK.vars + 1 end,
	pop_var = function(n) MOCK.vars = MOCK.vars - n end,
	rgb = function(hex, a) return hex end,
	on_draw = function(fn) DRAW = fn return 1 end,
	capture = function(on) CAPTURE = on ~= false end,
	screen = function() return 1920, 1080 end,
	set_next_window_pos = function() end,
	set_next_window_size = function() end,
	set_next_item_width = function() end,
	window = function(title, opts, fn)
		local id = title:match("###(.+)$") or title
		MOCK.windows[#MOCK.windows + 1] = id
		show(label(title:gsub("###.*$", "")))
		MOCK.in_window = MOCK.in_window + 1
		fn()
		MOCK.in_window = MOCK.in_window - 1
		if MOCK.close[id] then
			MOCK.close[id] = nil
			return false
		end
		return true
	end,
	text = show, text_wrapped = show, text_disabled = show,
	text_colored = function(_, _, _, _, fmt, ...) show(fmt, ...) end,
	separator_text = function(s) show(s) end,
	separator = function() end, spacing = function() end, same_line = function() end,
	push_text_wrap_pos = function() MOCK.wrap = MOCK.wrap + 1 end,
	pop_text_wrap_pos = function() MOCK.wrap = MOCK.wrap - 1 end,
	begin_disabled = function(d) MOCK.disabled = MOCK.disabled + 1 MOCK.dis_stack = MOCK.dis_stack or {} table.insert(MOCK.dis_stack, d ~= false) end,
	end_disabled = function() MOCK.disabled = MOCK.disabled - 1 table.remove(MOCK.dis_stack) end,
	button = function(l)
		if MOCK.click[l] and l:find("##", 1, true) then   -- one of several buttons with the same text
			MOCK.click[l] = nil
			return not MOCK.dis_stack[#MOCK.dis_stack]
		end
		l = label(l)
		show(l)
		local off = false
		for _, d in ipairs(MOCK.dis_stack or {}) do off = off or d end
		MOCK.buttons[l] = off and "disabled" or "enabled"
		if MOCK.click[l] then
			MOCK.click[l] = nil
			return not off
		end
		return false
	end,
	checkbox = function(l, v)
		l = label(l)
		show(l)
		local off = false
		for _, d in ipairs(MOCK.dis_stack or {}) do off = off or d end
		if MOCK.toggle[l] and not off then
			MOCK.toggle[l] = nil
			return not v, true
		end
		return v, false
	end,
	tab_bar = function(_, fn) fn() end,
	-- every tab's body runs, unless MOCK.tab names the selected one (as in the game)
	tab_item = function(l, fn)
		show(label(l))
		if not MOCK.tab or l:find("###sn_tab_" .. MOCK.tab, 1, true) then fn() end
	end,
	input_text_with_hint = function(id, _, value)
		if MOCK.type_in and MOCK.type_in[id] then
			local t = MOCK.type_in[id]
			MOCK.type_in[id] = nil
			return t, true
		end
		if MOCK.type_text then
			local t = MOCK.type_text
			MOCK.type_text = nil
			return t, true
		end
		return value, false
	end,
	combo = function(l, index, items)
		show(label(l))
		for _, it in ipairs(items) do show(it) end
		if MOCK.combo then
			local c = MOCK.combo
			MOCK.combo = nil
			return c, true
		end
		return index, false
	end,
}

-- Every string that left the mod this run: log, toasts, config file, windows.
local EVERYTHING = {}
local function draw()
	CLOCK = CLOCK + CLOCK_STEP
	reset_frame()
	DRAW()
	check(MOCK.disabled == 0, "begin_disabled / end_disabled balanced")
	check(MOCK.wrap == 0, "push_text_wrap_pos / pop balanced")
	check(MOCK.colors == 0 and MOCK.vars == 0, "theme colours and style vars popped")
	KEYS_DOWN, KEYS_PRESSED = {}, {}
	for _, s in ipairs(MOCK.shown) do EVERYTHING[#EVERYTHING + 1] = s end
end

local function shown(text)
	for _, s in ipairs(MOCK.shown) do
		if s:find(text, 1, true) then return true end
	end
	return false
end

-- ================================================================== 1. sn_text
local Text = require("lib.sn_text")

section("sn_text: nickname rules")
eq(Text.validate("  Nick  "), "Nick", "trimmed")
eq(select(2, Text.validate("")), "empty", "empty refused")
eq(select(2, Text.validate("   ")), "empty", "blank refused")
for _, bad in ipairs({ "a<b", "a>b", "a&b", 'a"b', "a'b", "a\\b", "50%", "tab\there", "line\nbreak", "\255bad" }) do
	eq(select(2, Text.validate(bad)), "chars", "refused: " .. bad:gsub("%c", "?"))
end
eq(Text.validate("Zoë_TV-1.0"), "Zoë_TV-1.0", "accents, digits, _ - . accepted")
eq(Text.validate(string.rep("é", 20)), string.rep("é", 20), "20 characters (40 bytes) accepted")
eq(select(2, Text.validate(string.rep("a", 21))), "long", "21 characters refused")
eq(Text.chars("Zoë"), 3, "characters counted, not bytes")

section("sn_text: case-insensitive literal pattern")
local p = Text.ci_pattern("a.b-c")
check(("A.B-C"):find(p) ~= nil, "matches another case")
check(("aXb-c"):find(p) == nil, "dot is literal")
check(("[x]%y"):find(Text.ci_pattern("[x]%y")) ~= nil, "brackets and percent are literal")

section("sn_text: mask")
local m = Text.context({ "Bob" }, "Nick", nil)
local cases = {
	{ "Bob", "Nick" }, { "bob joined", "Nick joined" }, { "BOB", "Nick" }, { "Bob, Bob!", "Nick, Nick!" },
	{ "<font color='#fff'>Bob</font>: hi", "<font color='#fff'>Nick</font>: hi" },
	{ "Bobby", "Bobby" }, { "xBob", "xBob" }, { "Bob_1", "Bob_1" }, { "Bob2", "Bob2" }, { "BobÉ", "BobÉ" },
	{ "ÉBob", "ÉBob" }, { "Rob", "Rob" }, { "", "" }, { "Bob killed Bobcat", "Nick killed Bobcat" },
}
for _, c in ipairs(cases) do eq((Text.mask(c[1], m)), c[2], "mask '" .. c[1] .. "'") end
eq(select(2, Text.mask("Alice", m)), false, "unchanged text says unchanged")
eq(select(2, Text.mask("Bob", m)), true, "changed text says changed")
eq(Text.mask(42, m), 42, "a number passes through")
eq(Text.mask(nil, m), nil, "nil passes through")
eq((Text.mask("Bob", nil)), "Bob", "no context: unchanged")

section("sn_text: clan tag")
local mt = Text.context({ "Bob" }, "Nick", "TAG")
eq((Text.mask("[TAG] Bob", mt)), "Nick", "tag and space removed")
eq((Text.mask("[tag]Bob", mt)), "Nick", "tag in another case removed")
eq((Text.mask("[TAG] Alice", mt)), "[TAG] Alice", "another player's tag kept")
eq((Text.mask("[OTHER] Bob", mt)), "[OTHER] Nick", "another tag before the name kept")
eq((Text.mask("Bob [TAG]", mt)), "Nick [TAG]", "a tag after the name is not part of it")

section("sn_text: nickname containing the account name")
local mc = Text.context({ "Bob" }, "Bob TV", nil)
eq((Text.mask("Bob", mc)), "Bob TV", "masked once")
eq((Text.mask("Bob TV", mc)), "Bob TV", "already masked: unchanged")
eq((Text.mask("Bob and Bob TV", mc)), "Bob TV and Bob TV", "mixed")

section("sn_text: context rules")
eq(Text.context({ "B" }, "Nick"), nil, "a 1-character account name is never searched")
eq(Text.context({ "bob" }, "Bob"), nil, "nickname equal to the account name: nothing to do")
eq(Text.context({ "Bob" }, ""), nil, "no nickname: nothing to do")
eq(Text.context({}, "Nick"), nil, "no account name yet: nothing to do")
local mm = Text.context({ "Bob", "BobTV" }, "Nick")
eq((Text.mask("BobTV and Bob", mm)), "Nick and Nick", "two account names, longest first")
local md = Text.context({ "a.b" }, "Nick")
eq((Text.mask("a.b axb", md)), "Nick axb", "pattern characters in the account name")
for _, c in ipairs(cases) do
	local once = Text.mask(c[1], m)
	eq((Text.mask(once, m)), once, "idempotent: '" .. c[1] .. "'")
end

-- ================================================================== 2. sn_game
local Game = require("lib.sn_game")

local function state() return { names = {}, retired = {}, orig = {} } end

section("sn_game: platform (Steam) name")
do
	local wp = world()
	local SP = state()
	eq(Game.platform_name(wp.pc), STEAM, "platform name asked of the local player")
	eq(Game.platform_name(range_world().pc), nil, "no local player object: nil, no error")
	local sl, pr = Game.slots(wp.pc)
	check(Game.learn(sl, pr, SP, "Nick", STEAM) and #SP.names == 2 and SP.platform_seen, "account name and platform name learnt")
	check(not Game.learnable("Player", SP, "Nick"), "the range's Player is never a platform name")
	check(not Game.learnable("Nick", SP, "Nick"), "the nickname is never a platform name")
	check(not Game.learnable(STEAM, SP, "Nick"), "a known name is not learnt twice")
	wp.pri.PlayerName = STEAM   -- the lobby's player info holds the Steam name
	local ctxp = Text.context(SP.names, "Nick", SP.tag)
	Game.apply(Game.slots(wp.pc), SP, ctxp, "Nick")
	eq(wp.pri.PlayerName, "Nick", "lobby player info with the Steam name shows the nickname")
	eq((Text.mask("Welcome back, " .. STEAM .. "!", ctxp)), "Welcome back, Nick!", "Steam name masked in text")
	eq((Text.mask(STEAM:upper(), ctxp)), "Nick", "Steam name masked in capitals")
	eq((Text.mask("Steam", ctxp)), "Steam", "a part of the Steam name alone is left alone")
	Game.restore(Game.slots(wp.pc), SP, "Nick")
	eq(wp.pri.PlayerName, STEAM, "restored to the Steam name")
end

section("sn_game: slots and learning")
local w = world()
local S = state()
local slots, pri = Game.slots(w.pc)
eq(#slots, 7, "party self + match member + its player data + player info name + tagged name + HUD CTA name + its default object")
eq(pri, w.pri, "player info returned")
eq(Game.learn(slots, pri, S, "Nick"), true, "something learnt")
eq(#S.names, 1, "one account name")
eq(S.names[1], REAL, "learnt from the self entries")
eq(S.tag, "CLAN", "clan tag learnt")
eq(Game.learn(slots, pri, S, "Nick"), false, "nothing new the second time")

section("sn_game: apply and restore")
local ctx = Text.context(S.names, "Nick", S.tag)
eq(Game.apply(slots, S, ctx, "Nick"), 7, "seven copies show the nickname (with the lobby HUD CTA name and its default object)")
eq(w.self_ui.m_sName, "Nick", "party / profile entry")
eq(w.mm_self.m_sName, "Nick", "match member")
eq(w.pri.PlayerName, "Nick", "player info name")
eq(w.pri.c_PlayerNameWithTag, "Nick", "tagged name: tag hidden too")
eq(w.friend.m_sName, "Buddy", "party friend untouched")
eq(w.mm_fan.m_sName, REAL .. "Fan", "other player containing the name untouched")
eq(w.fan_pd.m_sName, REAL .. "Fan", "other player's data untouched")
eq(w.mm_bot.m_sName, "Bot", "bot untouched")
eq(Game.apply(slots, S, ctx, "Nick"), 7, "applying again changes nothing")
w.self_ui.m_sName = REAL   -- the game refreshes the entry from the server
Game.apply(Game.slots(w.pc), S, ctx, "Nick")
eq(w.self_ui.m_sName, "Nick", "rewritten again after a refresh")
Game.restore(Game.slots(w.pc), S, "Nick")
eq(w.self_ui.m_sName, REAL, "restored: party")
eq(w.pri.PlayerName, REAL, "restored: player info")
eq(w.pri.c_PlayerNameWithTag, "[CLAN] " .. REAL, "restored: tagged name with its tag")
eq(next(S.orig), nil, "originals forgotten after restore")

section("sn_game: range, retired nickname, missing data")
local r = range_world()
local S2 = state()
local rs, rp = Game.slots(r.pc)
eq(Game.learn(rs, rp, S2, "Nick"), false, "the range's 'Player' is never learnt")
eq(#S2.names, 0, "no account name in the range")
local S3 = state()
S3.retired = { "OldNick" }
local w3 = world()
w3.self_ui.m_sName = "OldNick"   -- the party entry still shows an earlier nickname, the match member is fresh
local s3, p3 = Game.slots(w3.pc)
Game.learn(s3, p3, S3, "Nick")
check(#S3.names == 1 and S3.names[1] == REAL, "a retired nickname is never taken for the account name")
local bare = Obj { myHUD = NIL, PlayerReplicationInfo = NIL }
eq(#(Game.slots(bare)), 1, "no HUD, no player info: only the lobby HUD default object, no error")

-- ================================================================== 3. sn_hooks
local Hooks = require("lib.sn_hooks")

section("sn_game: lobby HUD name and chat lines")
do
	local wc = world()
	local SC = state()
	local sl, pr = Game.slots(wc.pc)
	Game.learn(sl, pr, SC, "Nick", STEAM)
	local cx = Text.context(SC.names, "Nick", SC.tag)
	Game.apply(Game.slots(wc.pc), SC, cx, "Nick")
	eq(wc.hud.m_PlayerCTAName, "Nick", "lobby HUD CTA name masked")
	eq(LOBBY_CDO.m_PlayerCTAName, "Nick", "its class default object masked too")
	local cs = Game.chat_slots(wc.pc)
	eq(#cs, 4, "two chat lines: sender and message each")
	Game.apply(cs, SC, cx, "Nick")
	eq(wc.chat_mine.m_sSender, "Nick", "own chat line: sender masked")
	eq(wc.chat_other.m_sSender, "Buddy", "another player's sender untouched")
	eq(wc.chat_other.m_sMessage, "nice one Nick, " .. REAL .. "Fan", "my name quoted in a message masked, a lookalike kept")
	Game.restore(Game.chat_slots(wc.pc), SC, "Nick")
	Game.restore(Game.slots(wc.pc), SC, "Nick")
	eq(wc.chat_mine.m_sSender, REAL, "chat sender restored")
	eq(wc.hud.m_PlayerCTAName, REAL, "CTA name restored")
	eq(LOBBY_CDO.m_PlayerCTAName, REAL, "default object restored")
	eq(#Game.chat_slots(range_world().pc), 0, "no UI data: no chat slot, no error")
	check(Game.record_slots == nil, "no object looked up by a guessed name")
end

section("sn_native: text pushed by the C++ code")
do
	local Native = require("lib.sn_native")
	local nm = Text.context({ REAL, STEAM }, "Nick")
	local function nmask(s) return Text.mask(s, nm) end
	local nlog = {}
	local function lg(fmt, ...) nlog[#nlog + 1] = string.format(fmt, ...) end
	eq(Native.units("Nick"), 4, "UTF-16 length, ASCII")
	eq(Native.units("Zoé"), 3, "UTF-16 length, accented letter")

	ARCH = "x86"
	local st, why = Native.enable(nmask, lg)
	check(st == nil and tostring(why):find("Win64", 1, true) ~= nil, "Win32 client: no hook, reason given")
	ARCH = "x64"
	SCAN[Native.SIGS.SET_TEXT] = {}
	st, why = Native.enable(nmask, lg)
	check(st == nil and tostring(why):find("SET_TEXT matched 0 times", 1, true) ~= nil, "signature missing: no hook, reason given")
	SCAN[Native.SIGS.SET_TEXT] = { 1, 2 }
	st = Native.enable(nmask, lg)
	check(st == nil, "signature matched twice: no hook")
	SCAN = {}
	eq(native_count(), 0, "no native hook after a refusal")
	HOOK_FAILS = FN_ADDR.INVOKE
	st, why = Native.enable(nmask, lg)
	HOOK_FAILS = nil
	check(st == nil and tostring(why):find("INVOKE refused", 1, true) ~= nil, "a hook Tempest refuses: none kept, reason given")
	eq(native_count(), 0, "all or nothing: the hooks already installed are removed")

	st = Native.enable(nmask, lg)
	check(st ~= nil, "hooks installed")
	eq(native_count(), 3, "three native hooks: SetText, SetString, invoke")
	eq(native_hook("SET_TEXT").opts.args, 2, "SetText: this, text")
	eq(native_hook("SET_STRING").opts.args, 3, "SetString: this, member, text")
	eq(native_hook("INVOKE").opts.args, 3, "invoke: this, method, args")

	-- UGFxObject::SetText / SetString (menus, party, champion select, chat)
	local function set_text(text)
		local f = fstr(text)
		local r = native_hook("SET_TEXT").fn(function() return 0 end, 0x9000, f)
		return WSTR[MEM[f]], r
	end
	-- cost: nothing is read until main.lua says what is worth reading (Native.tune)
	local wreads, read_wstr = 0, memory.read_wstr
	memory.read_wstr = function(a) wreads = wreads + 1 return read_wstr(a) end
	eq(st.min_units, math.huge, "before tuning: nothing to mask")
	eq(set_text("Hello " .. REAL), "Hello " .. REAL, "untuned: the call goes on untouched")
	eq(wreads, 0, "untuned: no text read at all")
	Native.tune(st, #REAL)
	eq(set_text("68"), "68", "a text shorter than the shortest name is left alone")
	eq(wreads, 0, "a text too short to hold a name is never read")
	eq(set_text("Hi " .. REAL), "Hi Nick", "a longer text is read and masked")
	eq(wreads, 1, "one read for that text")
	memory.read_wstr = read_wstr
	Native.tune(st, 2)
	local function set_string(text)
		local m, f = fstr("htmlText"), fstr(text)
		native_hook("SET_STRING").fn(function() return 0 end, 0x9000, m, f)
		return WSTR[MEM[f]], WSTR[MEM[m]]
	end
	local a0, a1 = ALLOCS, FREES
	local t, r = set_text(REAL)
	eq(t, "Nick", "SetText: the name shows the nickname")
	eq(r, nil, "the call goes on (nothing returned, nothing cancelled)")
	eq(ALLOCS - a0, FREES - a1, "the temporary buffers are released")
	eq(set_text("<font color='#fff'>" .. REAL .. "</font>"), "<font color='#fff'>Nick</font>", "SetText: html kept, name masked")
	eq(set_text("Buddy"), "Buddy", "SetText: another player untouched")
	eq(set_text(REAL .. "Fan"), REAL .. "Fan", "SetText: a lookalike name untouched")
	local v, member = set_string(STEAM .. ": gg")
	eq(v, "Nick: gg", "SetString: the Steam name masked in a chat line")
	eq(member, "htmlText", "SetString: the member name untouched")
	eq(st.rewritten, 4, "four texts rewritten (one in the cost checks)")

	-- the transition movie's invoke (5v5 loading screen card): every string argument is looked at
	local function invoke(method, list)
		local a = asargs(list)
		local r = native_hook("INVOKE").fn(function() return 0 end, 0x9000, fstr(method), a)
		return a, r
	end
	local a = invoke("asc_SetFriend", { { t = 2 }, { t = 4, s = REAL }, { t = 4, s = "Title" } })
	eq(asarg_text(a, 2), "Nick", "my card: the name argument shows the nickname")
	eq(asarg_text(a, 3), "Title", "my card: the other arguments untouched")
	a = invoke("asc_SetFriend", { { t = 2 }, { t = 4, s = "Buddy" } })
	eq(asarg_text(a, 2), "Buddy", "a teammate's card untouched")
	a = invoke("asc_SetEnemy", { { t = 2 }, { t = 4, s = STEAM } })
	eq(asarg_text(a, 2), "Nick", "the Steam name rewritten too")
	a = invoke("asc_PlayerReady", { { t = 4, s = REAL } })
	eq(asarg_text(a, 1), "Nick", "asc_PlayerReady matches the rewritten card")
	a = invoke("asc_UpdateInfo", { { t = 4, s = "Buddy" }, { t = 4, s = REAL } })
	eq(asarg_text(a, 2), "Nick", "any method: a string argument holding the name is rewritten")
	a = invoke("asc_SetFriend", { { t = 2 }, { t = 2 } })
	eq(MEM[MEM[a] + 0x20], 2, "a number argument: untouched, no error")
	local many = {}
	for i = 1, Native.MAX_ARGS + 1 do many[i] = { t = 4, s = REAL } end
	a = invoke("asc_Many", many)
	eq(asarg_text(a, Native.MAX_ARGS), "Nick", "arguments up to the bound are looked at")
	eq(asarg_text(a, Native.MAX_ARGS + 1), REAL, "past the bound: not read")
	local huge = fstr(REAL)
	MEM[huge + 8] = Native.MAX_CHARS + 1
	native_hook("SET_TEXT").fn(function() return 0 end, 0x9000, huge)
	eq(WSTR[MEM[huge]], REAL, "a text longer than the bound: not read")
	native_hook("SET_TEXT").fn(function() return 0 end, 0x9000, 0)
	eq(st.errors, 0, "a null text pointer: ignored, no error")

	-- a nickname longer than the name fits (the engine copy allocates)
	Native.disable(st)
	eq(native_count(), 0, "hooks removed")
	local longer = Text.context({ "Al" }, "A much longer name")
	st = Native.enable(function(s) return Text.mask(s, longer) end, lg)
	Native.tune(st, 2)
	eq(set_text("Al"), "A much longer name", "a nickname longer than the account name fits (engine copy)")

	-- the engine copy raises: the buffers are still released, the error is counted, the call goes on
	a0, a1 = ALLOCS, FREES
	CALL_FAILS = true
	t, r = set_text("Al")
	CALL_FAILS = false
	eq(ALLOCS - a0, FREES - a1, "buffers released when the engine copy raises")
	eq(st.errors, 1, "the error is counted")
	eq(r, nil, "the call still goes on")

	-- a text redrawn every frame is logged once
	local n0 = #nlog
	for _ = 1, 5 do set_text("Al") end
	eq(#nlog, n0, "the same call kind is logged once, not every frame")

	-- disable only removes its own hooks, still listed on their own address
	local gone = st.ids.SET_TEXT
	NATIVE_HOOKS[gone] = nil                                     -- Tempest removed it already
	NATIVE_HOOKS[gone + 100] = { addr = 0x1234, fn = function() end, mod = "another-mod" }
	Native.disable(st)
	check(NATIVE_HOOKS[gone + 100] ~= nil, "a hook it no longer owns is left alone")
	eq(native_count(), 1, "its other hooks removed")
	eq(st.ids, nil, "state forgotten")
	NATIVE_HOOKS[gone + 100] = nil
	Native.disable(st)
	check(true, "disable twice is harmless")
	for _, l in ipairs(nlog) do EVERYTHING[#EVERYTHING + 1] = l end
	check(#nlog >= 3, "rewrites logged without the name (" .. #nlog .. " lines)")
end

do
	-- the match ID: the object (and member) that showed it are reported, so main.lua can hide it again
	local Native = require("lib.sn_native")
	local got = {}
	local function idmask(s) local out = s:gsub("%d%d%d%d%d%d+", "******") return out, out ~= s, out ~= s end
	local st = Native.enable(idmask, function() end, function(...) got[#got + 1] = { ... } end)
	Native.tune(st, 2)
	local f = fstr("Match ID: 9550515")
	native_hook("SET_TEXT").fn(function() return 0 end, 0x9100, f)
	eq(WSTR[MEM[f]], "Match ID: ******", "native SetText: the match ID hidden")
	check(got[1] and got[1][1] == 0x9100 and got[1][2] == nil and got[1][3] == "Match ID: 9550515"
		and got[1][4] == "Match ID: ******", "native SetText: the object, the original and the shown text reported")
	native_hook("SET_STRING").fn(function() return 0 end, 0x9200, fstr("text"), fstr("Match ID: 9550515"))
	check(got[2] and got[2][1] == 0x9200 and got[2][2] == "text", "native SetString: the member reported too")
	native_hook("SET_TEXT").fn(function() return 0 end, 0x9100, fstr("PLAY 12345"))
	eq(#got, 2, "a text without a match ID: nothing reported")
	-- want(): only the hooks the screen needs
	local before = native_count()
	check(Native.want(st, { SET_TEXT = true, SET_STRING = true }) == true, "want: accepted")
	eq(native_count(), before - 1, "want without INVOKE: the loading card hook is removed")
	check(native_hook("INVOKE") == nil, "INVOKE unhooked")
	Native.want(st, nil)
	eq(native_count(), before, "want(nil): every hook again")
	Native.disable(st)
	eq(native_count(), before - 3, "disable removes them")
end

section("sn_matchid: the match ID on screen")
do
	local M = require("lib.sn_matchid")
	-- the label comes from the game's localization (lang.find), never from the mod's own text
	local function setup_for(game, rows)
		LANG_GAME = game
		local saved = LANG_ROWS
		LANG_ROWS = rows or saved
		local finds = LANG_FINDS
		local source = M.setup(lang.find, { game, "INT" })
		local looked = LANG_FINDS - finds
		LANG_ROWS, LANG_GAME = saved, "INT"
		return source, looked
	end
	local source, looked = setup_for("INT")
	eq(source, "lang", "label read with lang.find")
	eq(looked, 2, "lang.find asked for the game's language and English")
	eq(M.labels[1], "match id:", "English label from the game's message")
	local seen = {}
	eq((M.mask("Match ID: 1234567890", seen)), "Match ID: **********", "English label")
	eq((M.mask("MATCH ID: 1234567890", {})), "MATCH ID: **********", "upper-case label")
	source = setup_for("FRA")
	eq(source, "lang", "French label read with lang.find")
	eq(#M.labels, 2, "the game's language first, then English")
	eq((M.mask("ID partie\194\160: 987654321", {})), "ID partie\194\160: *********", "French label (no-break space)")
	eq((M.mask("Match ID: 987654321", {})), "Match ID: *********", "English kept as a second label")
	local rows = {
		DEU = { PALADINS_MATCH_ID = "Match-ID: %d" }, RUS = { PALADINS_MATCH_ID = "ID 8888~9X9]8~: %d" },
		JPN = { PALADINS_MATCH_ID = "9v9d^ID: %d" }, INT = { PALADINS_MATCH_ID = "Match ID: %d" },
	}
	setup_for("DEU", rows)
	eq((M.mask("Match-ID: 55555555", {})), "Match-ID: ********", "German label")
	setup_for("RUS", rows)
	eq((M.mask("ID 8888~9X9]8~: 1234567", {})), "ID 8888~9X9]8~: *******", "Russian label")
	setup_for("JPN", rows)
	eq((M.mask("9v9d^ID: 7654321", {})), "9v9d^ID: *******", "Japanese label")
	-- fallback: no row, an empty message, a message without %d
	eq((setup_for("POL", {})), "fallback", "no row at all: fallback")
	eq(M.labels[1], "match id:", "fallback label")
	eq((M.mask("Match ID: 1234567", {})), "Match ID: *******", "fallback still masks the English label")
	eq((setup_for("INT", { INT = { PALADINS_MATCH_ID = "" } })), "fallback", "empty message: fallback")
	eq((setup_for("INT", { INT = { PALADINS_MATCH_ID = "Match ID" } })), "fallback", "message without %d: fallback")
	eq(M.label("   %d"), nil, "a message with nothing before %d gives no label")
	setup_for("INT")
	local plain, changed = M.mask("Gold 798638, level 68", {})
	check(plain == "Gold 798638, level 68" and not changed, "numbers without the label are left alone")
	eq(seen[1], "1234567890", "the match ID is remembered for the session")
	eq((M.mask("Replay 1234567890 saved", seen)), "Replay ********** saved", "a remembered ID shown alone is hidden too")
	eq((M.mask("11234567890", seen)), "11234567890", "a longer number that only contains the ID is left alone")
	local few = {}
	M.mask("Match ID: 12345", few)
	eq(#few, 0, "short numbers are never remembered")
	local many = {}
	for i = 1, 30 do M.mask("Match ID: " .. (1000000 + i), many) end
	eq(#many, M.MAX_SEEN, "at most MAX_SEEN IDs kept")
	check(select(2, M.mask(nil, {})) == false, "not a string: unchanged")
end

section("sn_hooks")
local hm = Text.context({ REAL }, "Nick")
local function hmask(s) return Text.mask(s, hm) end
local SPOTS, CHATS = {}, 0
local hopts = { mask = hmask, on_id = function(...) SPOTS[#SPOTS + 1] = { ... } end, on_chat = function() CHATS = CHATS + 1 end }
REFUSE["TgGame.TgPawn.GetPlayerNameForRender"] = true
local hs = Hooks.enable(hopts)
REFUSE = {}
eq(hs.total, #Hooks.TEXT + #Hooks.ARGS + #Hooks.RETURNS, "every hook tried")
eq(#hs.ids, hs.total - 1, "all but the refused one installed")
eq(#hs.failed, 1, "the refused one reported")
eq(hs.failed[1] and hs.failed[1].spec, "TgGame.TgPawn.GetPlayerNameForRender", "by its spec")
local set_string = hook_for("GFxUI.GFxObject.SetString")
eq(set_string and set_string.kind, "before", "GFx text natives hooked before the call")
local params = { Member = "htmlText", S = "<b>" .. REAL .. "</b> joined" }
eq(set_string.fn(nil, params), nil, "handler cancels nothing")
eq(params.S, "<b>Nick</b> joined", "text masked on its way to the movie")
eq(params.Member, "htmlText", "member name untouched")
local other = { S = "Alice joined" }
set_string.fn(nil, other)
eq(other.S, "Alice joined", "other text untouched")
local ret = hook_for("TgGame.TgRepInfo_Player.GetPlayerNameForMsgDisplay")
eq(ret and ret.kind, "on", "name functions hooked after the call")
local rp2 = { ReturnValue = REAL, bBaseNameOnly = false }
ret.fn(nil, rp2)
eq(rp2.ReturnValue, "Nick", "returned name masked")
local alert = hook_for("TgGame.TgPlayerController.AddKillAlert")
local ap = { KillerName = REAL, KilledName = "Alice", KillerWasPlayer = true }
alert.fn(nil, ap)
check(ap.KillerName == "Nick" and ap.KilledName == "Alice", "kill alert: only my name masked")
local chat = hook_for("TgClient.TgGameDC_Chat.AddChatMsg")
local cp = { senderName = REAL, msg = "gg " .. REAL, nChannel = 1 }
chat.fn(nil, cp)
check(cp.senderName == "Nick" and cp.msg == "gg Nick" and cp.nChannel == 1, "chat line masked, other params kept")
eq(CHATS, 1, "a new chat line is reported (the chat copies are reread right after, not polled)")
eq(#SPOTS, 0, "no match ID: no object reported")
local nonstr = { S = 12 }
set_string.fn(nil, nonstr)
eq(nonstr.S, 12, "non-string parameter left alone")
Hooks.disable(hs)
eq(hook_count(), 0, "disable removes every hook")
-- the match ID alone: the GFx text hooks only, and the object that showed it is reported
hopts.names = false
hopts.mask = function(s) local out = s:gsub("%d%d%d%d%d%d+", "******") return out, out ~= s, out ~= s end
hs = Hooks.enable(hopts)
eq(hook_count(), #Hooks.TEXT, "match ID only: the " .. #Hooks.TEXT .. " GFx text hooks, no name function")
eq(hs.names, false, "state says names are off")
local label_obj = Gfx("")
local lp = { Text = "Match ID: 9550515" }
hook_for("GFxUI.GFxObject.SetText").fn(label_obj, lp)
eq(lp.Text, "Match ID: ******", "SetText: the match ID hidden")
check(#SPOTS == 1 and SPOTS[1][1] == label_obj:ptr() and SPOTS[1][2] == nil and SPOTS[1][3] == "Match ID: 9550515",
	"SetText: the object, its text and the hidden result reported")
local mp = { Member = "text", S = "Match ID: 9550515" }
hook_for("GFxUI.GFxObject.SetString").fn(label_obj, mp)
check(#SPOTS == 2 and SPOTS[2][2] == "text", "SetString: the member is reported too")
local ep = { S = "Match ID: 9550515" }
hook_for("GFxUI.GFxObject.SetElementString").fn(nil, ep)
eq(#SPOTS, 2, "an array element: masked, no object to remember")
Hooks.disable(hs)
Hooks.disable(nil)
check(true, "disable(nil) is harmless")

-- ================================================================== 4. main.lua end to end
section("main: first launch")
CONFIG_FILE, SAVES, LOG, TOASTS, HOOKS, KEYS, CMDS = {}, 0, {}, {}, {}, {}, {}
local W = world()
PC = W.pc
dofile("src/scripts/main.lua")
check(VERSION ~= nil, "manifest version read")
local loaded = false
for _, l in ipairs(LOG) do loaded = loaded or l:find("loaded v" .. tostring(VERSION) .. " ", 1, true) ~= nil end
check(loaded, "log says loaded v" .. tostring(VERSION) .. " (the manifest version)")
eq(hook_count(), #Hooks.TEXT, "names off, match ID on by default: the GFx text hooks only")
check(KEYS["Ctrl+Shift+N"] ~= nil, "hotkey bound")
check(CMDS.streamnick ~= nil, "console command registered")
draw()
check(shown("Stream Nickname - quick start"), "quick start shown on first launch")
check(shown("What it cannot change"), "the boundary is explained")
check(shown("Other players in your match or party, your in-game friends, the game's servers, replays and match history still show your account's real username"), "other players, servers, replays and history still see the real username")
eq(CAPTURE, true, "mouse given to the window")
eq(W.self_ui.m_sName, REAL, "nothing rewritten before the nickname is set")
eq(W.card_reads, 0, "home screen card not even read while masking is off")
local CARD_REAL = STEAM .. "," .. STEAM .. "," .. STEAM
eq(MOCK.buttons["Start masking"], "disabled", "start disabled without a nickname")

section("main: quick start")
MOCK.type_text = "a<b"
draw()
draw()
check(shown("no < > &"), "invalid nickname explained")
eq(MOCK.buttons["Start masking"], "disabled", "start disabled for an invalid nickname")
MOCK.click["Start masking"] = true
draw()
eq(CONFIG_FILE.enabled, nil, "a disabled button does nothing")
MOCK.type_text = "  Nick "
draw()
eq(MOCK.buttons["Start masking"], "enabled", "start enabled for a valid nickname")
MOCK.click["Start masking"] = true
draw()
eq(CONFIG_FILE.enabled, true, "saved: on")
eq(CONFIG_FILE.nickname, "Nick", "saved: trimmed nickname")
eq(CONFIG_FILE.onboarded, true, "saved: quick start done")
eq(hook_count(), #Hooks.TEXT + #Hooks.ARGS + #Hooks.RETURNS, "every hook installed")
check(TOASTS[#TOASTS]:find("Nick", 1, true) ~= nil, "toast names the nickname")
draw()
eq(CAPTURE, false, "mouse back to the game once closed")
eq(W.self_ui.m_sName, "Nick", "menu / party copy shows the nickname")
eq(W.card_text(), "Nick,Nick,Nick", "home screen card, written before the nickname, shows it at once")
eq(W.mm_self.m_sName, "Nick", "champion select / loading copy shows the nickname")
eq(W.pri.PlayerName, "Nick", "scoreboard / kill feed copy shows the nickname")
eq(W.pri.c_PlayerNameWithTag, "Nick", "tagged copy hides the tag too")
eq(W.chat_mine.m_sSender, "Nick", "own chat line in the UI data shows the nickname")
eq(W.hud.m_PlayerCTAName, "Nick", "lobby HUD CTA name shows the nickname")
-- text pushed by the C++ code: three native hooks while masking and the game copies are on
eq(native_count(), 3, "native text hooks installed with masking")
local native_log = false
for _, l in ipairs(LOG) do native_log = native_log or l:find("native text: hooks active", 1, true) ~= nil end
check(native_log, "log says the native text hooks are active")
do
	local a = asargs({ { t = 2 }, { t = 4, s = REAL } })
	native_hook("INVOKE").fn(function() return 0 end, 0x9000, fstr("asc_SetFriend"), a)
	eq(asarg_text(a, 2), "Nick", "loading screen card shows the nickname")
	local f = fstr(REAL)
	native_hook("SET_TEXT").fn(function() return 0 end, 0x9000, f)
	eq(WSTR[MEM[f]], "Nick", "a menu name set by the C++ code shows the nickname")
end
eq(W.friend.m_sName, "Buddy", "friend untouched")
eq(W.mm_fan.m_sName, REAL .. "Fan", "lookalike untouched")
local sp = { S = REAL .. " (Lv 30)" }
hook_for("GFxUI.GFxObject.SetText").fn(nil, { Text = REAL })
hook_for("GFxUI.GFxObject.SetString").fn(nil, sp)
eq(sp.S, "Nick (Lv 30)", "scripted screen text masked")
local ss = { S = "Signed in as " .. STEAM }
hook_for("GFxUI.GFxObject.SetString").fn(nil, ss)
eq(ss.S, "Signed in as Nick", "Steam name masked on its way to the screen")
check(W.steam_asks >= 1 and W.steam_asks <= 2, "Steam name asked once, not every frame (" .. W.steam_asks .. " asks)")

section("main: settings window")
eq(KEYS["Ctrl+Shift+N"](), true, "hotkey swallowed")
draw()
check(shown("Mask my name on screen"), "settings shown after the hotkey")
check(shown("Account name: found (never shown here)."), "status says found, not the name")
check(shown("Steam name: found (never shown here)."), "status says the Steam name was found, not the name")
check(shown("Game copies showing the nickname: 7"), "status counts the copies")
check(shown("Menus, chat and loading screen: active"), "status says the native text hooks are active")
check(shown("Screen text hooks: 14 of 14 active"), "status counts the hooks")
check(shown("Settings") and shown("Language") and shown("Shortcut to open this window:"), "Settings section shown")
check(shown("Ctrl+Shift+N") and shown("Change") and shown("Show the quick start"), "Settings: shortcut, Change, quick start")
check(not shown("Default"), "no Default button while the shortcut is the default one")
eq(CAPTURE, true, "mouse captured with settings open")

section("main: nickname change")
MOCK.type_text = "Other"
draw()
MOCK.click["Apply"] = true
draw()
eq(CONFIG_FILE.nickname, "Other", "new nickname saved")
draw()
eq(W.self_ui.m_sName, "Other", "copies show the new nickname")
eq(W.pri.PlayerName, "Other", "player info shows the new nickname")
eq(W.card_text(), "Other,Other,Other", "home screen card shows the new nickname")
do
	local before = W.card_reads
	for _ = 1, 20 do draw() end
	eq(W.card_reads, before, "home screen card read on a change only, never polled")
end
eq(#shared.streamnick.names, 2, "the old nickname is not taken for an account name (account + Steam)")
local sp2 = { S = "Nick and " .. REAL }
hook_for("GFxUI.GFxObject.SetString").fn(nil, sp2)
eq(sp2.S, "Nick and Other", "hooks use the new nickname")

section("main: game copies off")
MOCK.toggle["Also mask menus, chat and the loading screen"] = true
draw()
eq(CONFIG_FILE.game_copies, false, "saved: copies off")
eq(W.self_ui.m_sName, REAL, "copies restored")
draw()
eq(W.pri.PlayerName, REAL, "copies stay restored")
eq(W.card_text(), CARD_REAL, "home screen card restored (its own name, not masked again by the hooks)")
check(hook_count() > 0, "hooks still active")
eq(native_count(), 1, "game copies off: only the native SetText stays, for the match ID")
check(native_hook("INVOKE") == nil, "the loading card hook removed with the game copies")
check(not shown("Menus, chat and loading screen:"), "status no longer mentions the native text hooks")
MOCK.toggle["Also mask menus, chat and the loading screen"] = true
draw()
draw()
eq(W.pri.PlayerName, "Other", "copies on again")
eq(W.card_text(), "Other,Other,Other", "home screen card too")
eq(native_count(), 3, "native text hooks back with the game copies")

section("main: match ID")
local SB = Gfx("")   -- the object a scripted text is set on
local sb = { S = "Match ID: 1234567890" }
hook_for("GFxUI.GFxObject.SetString").fn(SB, sb)
eq(sb.S, "Match ID: **********", "scoreboard match ID hidden by default")
local both = { Text = REAL .. " - Match ID: 1234567890" }
hook_for("GFxUI.GFxObject.SetText").fn(SB, both)
eq(both.Text, "Other - Match ID: **********", "name and match ID masked in one text")
draw()
check(shown("Hide the match ID"), "match ID option shown")
MOCK.toggle["Hide the match ID"] = true
draw()
eq(CONFIG_FILE.match_id, false, "saved: match ID shown")
local sb2 = { S = "Match ID: 1234567890" }
hook_for("GFxUI.GFxObject.SetString").fn(SB, sb2)
eq(sb2.S, "Match ID: 1234567890", "option off: match ID left alone")
MOCK.toggle["Hide the match ID"] = true
draw()
eq(CONFIG_FILE.match_id, true, "saved: match ID hidden again")
eq(#shared.streamnick.match_ids, 1, "the match ID is kept in memory only")

section("main: cost per text and per frame")
do
	local P = shared.streamnick.perf
	-- the same text set again and again (a scoreboard row every frame): masked once, then a lookup
	local m0, h0 = P.masks, P.cache_hits
	for _ = 1, 100 do
		local row = { S = REAL .. " 12/3/4" }
		hook_for("GFxUI.GFxObject.SetString").fn(nil, row)
		assert(row.S == "Other 12/3/4")
	end
	eq(P.masks - m0, 1, "a text seen 100 times is masked once")
	eq(P.cache_hits - h0, 99, "the 99 other times are cache hits")
	m0 = P.masks
	for _ = 1, 50 do hook_for("GFxUI.GFxObject.SetText").fn(nil, { Text = "PLAY" }) end
	eq(P.masks - m0, 1, "a text without a name is checked once too")
	-- the cache is emptied when the result can change
	MOCK.toggle["Hide the match ID"] = true
	draw()
	local sb3 = { S = "Match ID: 1234567890" }
	hook_for("GFxUI.GFxObject.SetString").fn(SB, sb3)
	eq(sb3.S, "Match ID: 1234567890", "option off: a cached result is not reused")
	MOCK.toggle["Hide the match ID"] = true
	draw()
	sb3 = { S = "Match ID: 1234567890" }
	hook_for("GFxUI.GFxObject.SetString").fn(SB, sb3)
	eq(sb3.S, "Match ID: **********", "option on again: masked again")
	-- the cache stays bounded
	for i = 1, 600 do hook_for("GFxUI.GFxObject.SetText").fn(nil, { Text = "line " .. i }) end
	local row = { S = REAL }
	hook_for("GFxUI.GFxObject.SetString").fn(nil, row)
	eq(row.S, "Other", "still masked after the cache was emptied for its size")

	-- the game copies are not walked every frame: at most one pass every 0.25 s
	CLOCK_STEP = 0.01
	local c0 = P.copy_passes
	for _ = 1, 100 do draw() end   -- one second at 100 frames per second
	check(P.copy_passes - c0 >= 3 and P.copy_passes - c0 <= 5, "about 4 passes in 1 s at 100 fps, not 100 (" .. (P.copy_passes - c0) .. ")")
	CLOCK_STEP = 1

	-- the chat: a long history costs the same as a short one
	local lines = W.movie.m_UIDataManager.m_Chat.m_AllChatData[1].ChatData.list
	for i = 1, 500 do lines[#lines + 1] = Obj { m_sSender = "Buddy", m_sMessage = "line " .. i } end
	draw()
	local l0 = P.chat_lines
	draw()
	check(P.chat_lines - l0 <= 20, "a chat pass reads the newest lines only (" .. (P.chat_lines - l0) .. " slots for 502 lines)")
	lines[#lines + 1] = Obj { m_sSender = REAL, m_sMessage = "hello" }
	hook_for("TgClient.TgGameDC_Chat.AddChatMsg").fn(nil, { senderName = "Other", msg = "hello" })
	draw()
	eq(lines[#lines].m_sSender, "Other", "a new chat line (AddChatMsg) is masked at the next pass")
	-- no new line: the chat is read every 2 s at most (the event above does the work)
	CLOCK_STEP = 0.01
	local p0 = P.chat_passes
	for _ = 1, 100 do draw() end   -- one second at 100 frames per second
	check(P.chat_passes - p0 <= 1, "no chat event: at most one chat pass in 1 s (" .. (P.chat_passes - p0) .. ")")
	hook_for("TgClient.TgGameDC_Chat.AddChatMsg").fn(nil, { senderName = "Buddy", msg = "hi" })
	p0 = P.chat_passes
	for _ = 1, 30 do draw() end    -- 0.3 s
	eq(P.chat_passes - p0, 1, "a chat event: one chat pass within 0.25 s")
	CLOCK_STEP = 1
	lines[1].m_sSender = REAL   -- an old line the game wrote back with the real name
	CMDS.streamnick(PC, "off", { "off" })
	draw()
	CMDS.streamnick(PC, "on", { "on" })
	draw()
	draw()
	eq(lines[1].m_sSender, "Other", "masking turned on: every line is read once")
	l0 = P.chat_lines
	draw()
	check(P.chat_lines - l0 <= 20, "then the newest lines only again")

	-- nothing to do: the frame does no game work
	CMDS.streamnick(PC, "off", { "off" })
	draw()
	local c1 = P.copy_passes
	for _ = 1, 20 do draw() end
	eq(P.copy_passes - c1, 0, "masking off: no pass over the game copies")
	eq(hook_count(), #Hooks.TEXT, "masking off, match ID on: the GFx text hooks only")
	eq(native_count(), 1, "masking off, match ID on: native SetText only")
	CMDS.streamnick(PC, "on", { "on" })
	draw()
	draw()
	while #lines > 2 do table.remove(lines) end
end

section("main: masking off and on")
MOCK.toggle["Mask my name on screen"] = true
draw()
eq(CONFIG_FILE.enabled, false, "saved: off")
eq(hook_count(), #Hooks.TEXT, "name hooks removed, the GFx text hooks stay for the match ID")
eq(native_count(), 1, "native text hooks: SetText stays for the match ID")
eq(W.self_ui.m_sName, REAL, "copies restored")
eq(TOASTS[#TOASTS], "Stream Nickname: off", "toast says off")
draw()
eq(W.pri.PlayerName, REAL, "nothing rewritten while off")
eq(W.card_text(), CARD_REAL, "home screen card restored")
check(shown("Masking is off."), "status says off")
CMDS.streamnick(PC, "on", { "on" })
draw()
eq(CONFIG_FILE.enabled, true, "console 'streamnick on'")
draw()
eq(W.pri.PlayerName, "Other", "masked again")
eq(W.card_text(), "Other,Other,Other", "home screen card masked again")
MOCK.close.sn_settings = true
draw()
eq(CAPTURE, false, "window closed by its close button")

section("main: match ID after the switches go off and on in a match")
do
	local SN, P = shared.streamnick, shared.streamnick.perf
	local board, B = Gfx("")
	-- the game's C++ code sets the scoreboard label: native SetText on that object (when hooked)
	local function game_sets(text)
		local f = fstr(text)
		local h = native_hook("SET_TEXT")
		if h then h.fn(function() return 0 end, board:ptr(), f) end
		B.text = WSTR[MEM[f]]
	end
	-- a checkbox changes while the window is drawn, after that frame's pass: the next frame acts on it
	local function toggle(l) MOCK.toggle[l] = true draw() draw() end
	local function has_spot(o)
		for _, spot in ipairs(SN.id_spots) do if spot.ptr == o:ptr() then return true end end
		return false
	end
	local NAMES, COPIES, ID = "Mask my name on screen", "Also mask menus, chat and the loading screen", "Hide the match ID"
	local RAW, HIDDEN = "Match ID: 9550515", "Match ID: *******"
	KEYS["Ctrl+Shift+N"]()
	draw()
	W.pc.Pawn = Obj {}   -- in the match
	draw()
	eq(native_count(), 1, "in the match: the menu hooks (SetString, INVOKE) are removed")
	check(native_hook("INVOKE") == nil and native_hook("SET_STRING") == nil and native_hook("SET_TEXT") ~= nil, "SetText stays")
	local said = false
	for _, l in ipairs(LOG) do said = said or l:find("match started", 1, true) ~= nil end
	check(said, "log says the match started (no name, no ID)")

	game_sets(RAW)
	eq(B.text, HIDDEN, "the scoreboard label is hidden when the game sets it")
	check(has_spot(board), "the object showing it is remembered (memory only)")

	-- the bug: all three switches off, then on again, mid-match; the game does not set the label again
	toggle(NAMES)
	toggle(COPIES)
	toggle(ID)
	eq(hook_count(), 0, "all off: no event hook")
	eq(native_count(), 0, "all off: no native hook")
	eq(B.text, RAW, "match ID option off: the number is shown again on the scoreboard")
	local checks = P.id_checks
	for _ = 1, 10 do draw() end
	eq(P.id_checks, checks, "all off: the scoreboard is not looked at")
	toggle(NAMES)
	toggle(COPIES)
	eq(B.text, RAW, "names back on, match ID option still off: the number stays")
	toggle(ID)
	eq(B.text, HIDDEN, "match ID option back on: hidden again at once, without the game setting it again")
	eq(native_count(), 1, "still in the match: no menu hook")

	-- the other order: the match ID first, then the names
	toggle(ID)
	toggle(NAMES)
	eq(B.text, RAW, "option off: shown")
	toggle(ID)
	eq(B.text, HIDDEN, "option on while masking is off: hidden at once")
	eq(hook_count(), #Hooks.TEXT, "masking off, match ID on: the GFx text hooks")
	B.text = RAW    -- the game builds the label again while masking is off
	game_sets(RAW)
	eq(B.text, HIDDEN, "masking off, match ID on: a new label is still hidden")
	toggle(NAMES)

	-- later scoreboard opens: a label written without going through a hook is hidden at the next pass
	B.text = RAW
	CLOCK_STEP = 0.01
	for _ = 1, 26 do draw() end
	eq(B.text, HIDDEN, "a raw label is hidden again within 0.25 s (4 checks a second, not every frame)")
	checks = P.id_checks
	local sets = B.sets
	for _ = 1, 100 do draw() end
	check(P.id_checks - checks >= 3 and P.id_checks - checks <= 5, "about 4 checks in 1 s at 100 fps (" .. (P.id_checks - checks) .. ")")
	eq(B.sets, sets, "a label already hidden is not set again")
	CLOCK_STEP = 1

	-- an object that no longer exists is forgotten, without error
	OBJS[board:ptr()] = nil
	draw()
	check(not has_spot(board), "a destroyed object is forgotten")
	OBJS[board:ptr()] = board
	game_sets(RAW)
	check(has_spot(board), "remembered again when the game sets it")
	-- at most ID_SPOTS objects
	for i = 1, 6 do
		local o = Gfx("")
		local f = fstr("Match ID: 955051" .. i)
		native_hook("SET_TEXT").fn(function() return 0 end, o:ptr(), f)
	end
	eq(#SN.id_spots, 4, "at most 4 objects remembered")

	-- a new world (the next match's loading screen): forgotten, loading card hook back
	local old_pc = PC
	PC = world().pc
	draw()
	eq(#SN.id_spots, 0, "a new world: the objects of the last one are forgotten")
	eq(native_count(), 3, "a new world: the loading card hook is back until the match starts")
	PC = old_pc
	W.pc.Pawn = NIL
	draw()
	eq(native_count(), 3, "back in the first world, no pawn: before the match")
	-- nothing of the number in the log
	local id_logged = false
	for _, l in ipairs(LOG) do id_logged = id_logged or l:find("9550515", 1, true) ~= nil end
	check(not id_logged, "the match ID never reached the log")
	MOCK.close.sn_settings = true
	draw()
end

section("main: shortcut")
MOCK.tab = "options"
KEYS["Ctrl+Shift+N"]()
draw()
MOCK.click["Change"] = true
draw()
draw()
check(shown("Press the new shortcut"), "Change: waits for the new shortcut")
eq(KEYS["Ctrl+Shift+N"](), false, "the old shortcut does nothing while a new one is typed")
keys("Escape")
draw()
draw()
check(shown("Shortcut unchanged."), "Escape cancels")
eq(CONFIG_FILE.hotkey, "Ctrl+Shift+N", "shortcut unchanged after Escape")
MOCK.click["Change"] = true
draw()
keys("N")
draw()
draw()
check(shown("Hold Ctrl or Alt with the key"), "a key without Ctrl or Alt is refused")
eq(CONFIG_FILE.hotkey, "Ctrl+Shift+N", "shortcut unchanged without a modifier")
MOCK.click["Change"] = true
draw()
keys("Ctrl+J")
draw()
draw()
check(shown("Ctrl+J is already used by Counter & Shop Helper."), "a shortcut of Counter & Shop Helper is refused")
check(KEYS["Ctrl+J"] == nil, "a refused shortcut is not bound")
MOCK.click["Change"] = true
draw()
keys("Ctrl+Alt+F7")
draw()
draw()
check(shown("Shortcut saved: Ctrl+Alt+F7"), "new shortcut saved")
eq(CONFIG_FILE.hotkey, "Ctrl+Alt+F7", "new shortcut in the settings file")
check(KEYS["Ctrl+Shift+N"] == nil, "old shortcut unbound")
check(KEYS["Ctrl+Alt+F7"] ~= nil, "new shortcut bound")
check(shown("Default"), "Default button once the shortcut changed")
check(LOG[#LOG] == nil or not LOG[#LOG]:find(REAL, 1, true), "log free of the account name")
MOCK.close.sn_settings = true
draw()
eq(KEYS["Ctrl+Alt+F7"](), true, "the new shortcut opens the window")
draw()
check(shown("Shortcut to open this window:"), "window opened by the new shortcut")
MOCK.click["Default"] = true
draw()
draw()
check(shown("Default shortcut restored: Ctrl+Shift+N"), "Default restores the shortcut")
eq(CONFIG_FILE.hotkey, "Ctrl+Shift+N", "default shortcut saved")
check(KEYS["Ctrl+Shift+N"] ~= nil and KEYS["Ctrl+Alt+F7"] == nil, "default shortcut bound again")
MOCK.close.sn_settings = true
draw()
do
	local Keys = require("lib.sn_keys")
	eq(Keys.check("Ctrl+Shift+N"), nil, "Ctrl+Shift+N usable")
	eq(Keys.check("Alt+5"), nil, "Alt+digit usable")
	eq(Keys.check("Ctrl+F12"), nil, "Ctrl+F12 usable")
	eq(Keys.check("N"), "modifier", "a bare key needs Ctrl or Alt")
	eq(Keys.check("Shift+N"), "modifier", "Shift alone is not enough")
	eq(Keys.check("Shift+Ctrl+N"), "format", "modifiers in the usual order only")
	eq(Keys.check("Ctrl+Space"), "format", "unknown key")
	eq(Keys.check("Ctrl++N"), "format", "malformed shortcut")
	eq(Keys.check(42), "format", "not a string")
	eq(select(2, Keys.check("Ctrl+Shift+P")), "Tempest (tempest_perf)", "Tempest's profiler shortcut reserved")
	eq(Keys.check("Alt+F4"), "reserved", "Alt+F4 reserved")
	eq(Keys.check("Ctrl+Shift+F12"), "reserved", "the probe's shortcut reserved")
end

MOCK.tab = nil
section("main: hot reload")
local old_native = native_hook("SET_TEXT")
HOOKS, KEYS, CMDS = {}, {}, {}   -- Tempest drops the old event hooks, keys and command
dofile("src/scripts/main.lua")   -- the old native hooks are still there: removed before the new ones
eq(hook_count(), #Hooks.TEXT + #Hooks.ARGS + #Hooks.RETURNS, "hooks installed again")
eq(native_count(), 3, "three native hooks after a reload that kept the old ones")
check(native_hook("SET_TEXT") ~= old_native, "the old native hooks were replaced")
HOOKS, KEYS, CMDS, NATIVE_HOOKS = {}, {}, {}, {}   -- this time Tempest dropped the native hooks too
dofile("src/scripts/main.lua")
eq(native_count(), 3, "native text hooks installed again")
draw()
eq(#MOCK.windows, 0, "quick start not shown again")
eq(#shared.streamnick.names, 2, "account and Steam names kept in memory across the reload")
W.self_ui.m_sName = REAL
draw()
eq(W.self_ui.m_sName, "Other", "still masked after the reload")

section("main: French")
LANG_CODE = "FRA"
KEYS["Ctrl+Shift+N"]()
draw()
draw()
check(shown("Masquer mon nom à l'écran"), "auto language follows the game (FRA)")
check(shown("Nom du compte : trouvé (jamais affiché ici)."), "French status")
MOCK.combo = 2
draw()
eq(CONFIG_FILE.language, "en", "language saved")
draw()
check(shown("Mask my name on screen"), "English picked by hand")
MOCK.click["Show the quick start"] = true
draw()
draw()
check(shown("Stream Nickname - quick start"), "quick start can be shown again")
MOCK.click["Not now"] = true
draw()
draw()
eq(#MOCK.windows, 0, "quick start closed")
LANG_CODE = "INT"
do
	local L = require("lib.sn_lang")
	LANG_CODE, LANG_ARG = "", "FRA"
	eq(L.resolve("auto"), "fr", "no engine language: lang.language() decides")
	LANG_CODE, LANG_ARG = "INT", "FRA"
	eq(L.resolve("auto"), "en", "the engine's language comes first")
	LANG_ARG = "INT"
end

section("main: in a range and with a bad config")
PC = range_world().pc
draw()
eq(PC.PlayerReplicationInfo.PlayerName, "Player", "the range's player name is left alone")
PC = nil
draw()
check(true, "no local player: no error")
CONFIG_FILE = { enabled = true, nickname = "<script>", onboarded = true, language = "xx", game_copies = "yes" }
HOOKS, KEYS, CMDS = {}, {}, {}
dofile("src/scripts/main.lua")
eq(hook_count(), #Hooks.TEXT, "invalid nickname on disk: masking stays off (match ID hooks only)")
local Config = require("lib.sn_config")
local clean = Config.sanitize(CONFIG_FILE)
check(clean.nickname == "" and clean.enabled == false and clean.language == "auto" and clean.game_copies == true,
	"bad values replaced by defaults")
for _, bad in ipairs({ "Ctrl+J", "N", "Ctrl+Space", 5 }) do
	eq(Config.sanitize({ hotkey = bad }).hotkey, "Ctrl+Shift+N", "bad shortcut on disk -> default (" .. tostring(bad) .. ")")
end
eq(Config.sanitize({ hotkey = "Alt+K" }).hotkey, "Alt+K", "a valid shortcut on disk is kept")
CONFIG_FILE = { enabled = true, nickname = "Nick", onboarded = true, hotkey = "Alt+K" }
HOOKS, KEYS, CMDS = {}, {}, {}
dofile("src/scripts/main.lua")
check(KEYS["Alt+K"] ~= nil and KEYS["Ctrl+Shift+N"] == nil, "shortcut read from the settings file")
CONFIG_FILE = { enabled = true, nickname = "Nick", onboarded = true, hotkey = "Ctrl+K" }
HOOKS, KEYS, CMDS = {}, {}, {}
dofile("src/scripts/main.lua")
check(KEYS["Ctrl+Shift+N"] ~= nil and KEYS["Ctrl+K"] == nil, "a reserved shortcut on disk falls back to the default")

section("main: switches on in the menu, French game, next match")
do
	local saved_cfg, saved_pc = CONFIG_FILE, PC
	-- the game runs in French (the engine's language); Tempest's own language stays INT (no -language=)
	LANG_CODE, LANG_GAME = "FRA", "INT"
	CONFIG_FILE = { enabled = true, nickname = "Nick", onboarded = true, game_copies = true, match_id = true }
	HOOKS, KEYS, CMDS = {}, {}, {}
	PC = world().pc
	dofile("src/scripts/main.lua")
	draw()
	local said = false
	for _, l in ipairs(LOG) do said = said or l:find("match ID label: from the game's localization, FRA", 1, true) ~= nil end
	check(said, "the label is read in the engine's language (FRA), not Tempest's default")
	eq(native_count(), 3, "menu: native SetText, SetString and the loading card")

	-- the next match: a new world (loading screen), then the pawn
	local match = world()
	PC = match.pc
	draw()
	eq(native_count(), 3, "loading screen: the three native hooks")
	match.pc.Pawn = Obj {}
	draw()
	eq(native_count(), 1, "in the match: only the native SetText (the scoreboard)")
	check(native_hook("SET_TEXT") ~= nil, "SetText kept for the match ID")

	-- Tab: the C++ scoreboard sets "ID partie : <number>" on its text field, every frame
	local tf = Gfx("")
	local function scoreboard(text)
		local f = fstr(text)
		native_hook("SET_TEXT").fn(function() return 0 end, tf:ptr(), f)
		return WSTR[MEM[f]]
	end
	eq(scoreboard("ID partie\194\160: 987654321"), "ID partie\194\160: *********", "French scoreboard: the match ID hidden")
	eq(scoreboard("ID partie\194\160: 987654321"), "ID partie\194\160: *********", "set again next frame: still hidden")
	eq(scoreboard("Match ID: 987654321"), "Match ID: *********", "English label still known")
	eq(match.pri.PlayerName, "Nick", "the scoreboard names come from the rewritten player info")

	-- the length guard (Tab open: the scoreboard sets its cells every frame): short texts are not read
	local Native = require("lib.sn_native")
	local SN = shared.streamnick
	eq(SN.native.min_units, Native.units(REAL), "names on: the guard is the account name's length")
	local reads, read_wstr = 0, memory.read_wstr
	memory.read_wstr = function(x) reads = reads + 1 return read_wstr(x) end
	scoreboard("12")
	scoreboard("45 678")
	eq(reads, 0, "short scoreboard cells (kills, damage) are not read")
	eq(scoreboard(REAL), "Nick", "a name as long as the guard is still masked")
	CMDS.streamnick(PC, "off", { "off" })
	draw()
	eq(SN.native.min_units, Native.units("match id:") + 6, "match ID only: the shortest label + 6 digits (15)")
	reads = 0
	eq(scoreboard("Gold 123456789"), "Gold 123456789", "a 14-character text: left alone")
	eq(reads, 0, "and not read")
	eq(scoreboard("ID partie\194\160: 987654321"), "ID partie\194\160: *********", "the match ID still hidden")
	eq(reads, 1, "only the match ID text is read")
	memory.read_wstr = read_wstr
	CMDS.streamnick(PC, "on", { "on" })
	draw()

	CONFIG_FILE, PC, LANG_CODE = saved_cfg, saved_pc, "INT"
end

section("sn_alias: made-up names")
do
	local Alias = require("lib.sn_alias")
	local seen, kinds, longest = {}, 0, 0
	for _ = 1, 500 do
		local name = Alias.new(function(n) return seen[n] ~= nil end)
		if seen[name] or not name:find("^%a[%a_]+%d*$") then kinds = kinds + 1 end
		seen[name] = true
		longest = math.max(longest, #name)
	end
	eq(kinds, 0, "500 names: all different, letters, at most one number at the end")
	check(longest <= 20, "as short as a real name (" .. longest .. ")")
end

section("main: other players' names")
do
	local saved_cfg, saved_pc = CONFIG_FILE, PC
	local SN = shared.streamnick
	SN.others, SN.aliases = {}, {}
	CONFIG_FILE = { enabled = true, nickname = "Nick", onboarded = true, game_copies = true, match_id = true }
	HOOKS, KEYS, CMDS = {}, {}, {}
	local m = world()
	PC = m.pc
	dofile("src/scripts/main.lua")
	local function native(target, text)
		local f = fstr(text)
		if target == "SET_TEXT" then
			native_hook(target).fn(function() return 0 end, 0x9000, f)
		else
			native_hook(target).fn(function() return 0 end, 0x9000, fstr("text"), f)
		end
		return WSTR[MEM[f]]
	end
	draw()
	eq(native("SET_TEXT", "Buddy"), "Buddy", "off by default: the others keep their names")
	eq(#SN.others, 0, "off: the others' names are not even collected")

	KEYS["Ctrl+Shift+N"]()
	draw()
	MOCK.toggle["Disguise other players' names"] = true
	draw()
	eq(CONFIG_FILE.others, true, "saved: on")
	draw()
	-- champion select: the name is written as soon as it arrives, before any pass
	m.friend.m_sName = "Late"
	local late = native("SET_TEXT", "Late")
	check(late ~= "Late" and #late > 2, "a name written before the next pass is disguised at once")
	eq(native("SET_STRING", "Late"), late, "the same made-up name everywhere")
	local fan = native("SET_TEXT", REAL .. "Fan")
	check(fan ~= REAL .. "Fan" and fan ~= late, "each player has their own")
	eq(native("SET_TEXT", REAL), "Nick", "own name: still the nickname")
	local pal = native("SET_TEXT", "PalOne")
	check(pal ~= "PalOne", "friends list: disguised")
	check(native("SET_TEXT", "Steam Pal") ~= "Steam Pal", "a Steam friend's name with a space too")
	eq(native("SET_TEXT", "PalOne invites you"), pal .. " invites you", "an invitation from a friend")
	eq(native("SET_TEXT", "palone"), "palone", "friends: same letter case only")
	check(native("SET_TEXT", "PastFoe") ~= "PastFoe", "a past match opened in the history: disguised")
	eq(native("SET_TEXT", "*****"), "*****", "a private account stays as the game shows it")
	eq(native("SET_TEXT", "1234567890"), "**********", "match history: the match ID hidden")
	eq(native("SET_TEXT", "12345678"), "12345678", "a shorter number is not a match ID")
	eq(native("SET_TEXT", "08/12/2026 20:28"), "08/12/2026 20:28", "dates left alone")
	eq(native("SET_TEXT", "BotBuddy"), "BotBuddy", "a bot keeps its name")
	eq(native("SET_TEXT", "Later"), "Later", "whole words only")

	m.pc.Pawn = Obj {}
	draw()
	eq(native_count(), 1, "in the match: the native SetText only")
	local foe = native("SET_TEXT", "Zed_Real")
	check(foe ~= "Zed_Real", "scoreboard: opponent disguised")
	eq(native("SET_TEXT", "[FOE] Zed_Real"), foe, "with their clan tag")
	eq(SN.native.min_units, 4, "the guard is the shortest name: short cells are still skipped")
	local kill = { KillerName = "Zed_Real", KilledName = REAL }
	hook_for("TgGame.TgPlayerController.AddKillAlert").fn(nil, kill)
	check(kill.KillerName == foe and kill.KilledName == "Nick", "kill feed")
	local chat = { senderName = "Zed_Real", msg = "gg Late" }
	hook_for("TgClient.TgGameDC_Chat.AddChatMsg").fn(nil, chat)
	check(chat.senderName == foe and chat.msg == "gg " .. late, "chat: sender and quoted name")
	local mute = { sPlayerName = foe }
	hook_for("TgClient.UIGameMoviePlayer.usc_toggle_player_mute").fn(nil, mute)
	eq(mute.sPlayerName, "Zed_Real", "muting a disguised player reaches the real one")
	check(m.foe.PlayerName == "Zed_Real" and m.friend.m_sName == "Late" and m.mm_fan.m_sName == REAL .. "Fan",
		"the game's own data about the others is never written")

	-- the next match: same player, same made-up name; the list does not grow for ever
	local n = world()
	PC = n.pc
	draw()
	eq(native("SET_TEXT", "Zed_Real"), foe, "same made-up name in the next match")
	for i = 1, 40 do
		n.friend.m_sName = "Guest" .. i
		native("SET_TEXT", "Guest" .. i)
	end
	check(#SN.others <= 32, "at most 32 players looked for in every text")
	eq(native("SET_TEXT", "Late"), late, "someone met long ago keeps their made-up name")

	-- works alone, and off again
	CMDS.streamnick(PC, "off", { "off" })
	draw()
	eq(native("SET_TEXT", "Zed_Real"), foe, "works with the own name left alone")
	eq(native("SET_TEXT", REAL), REAL, "own name back")
	MOCK.toggle["Disguise other players' names"] = true
	draw()
	eq(native("SET_TEXT", "Zed_Real"), "Zed_Real", "off: the real names are back")
	eq(native("SET_TEXT", "PalOne"), "PalOne", "off: friends too")
	eq(native("SET_TEXT", "1234567890"), "**********", "match history: hidden without any name masking")
	for _, l in ipairs(LOG) do
		check(not l:find("Zed_Real", 1, true) and not l:find(foe, 1, true), "no other player's name in the log")
	end
	for _, v in pairs(CONFIG_FILE) do check(v ~= "Zed_Real" and v ~= foe, "nor in the settings file") end
	CONFIG_FILE, PC = saved_cfg, saved_pc
end

section("main: names chosen for the party")
do
	local saved_cfg, saved_pc = CONFIG_FILE, PC
	local SN = shared.streamnick
	SN.others, SN.aliases, SN.party = {}, {}, {}
	CONFIG_FILE = { enabled = false, nickname = "", onboarded = true, match_id = false, party_2 = 12, party_3 = "a<b" }
	HOOKS, KEYS, CMDS = {}, {}, {}
	local m = world()
	PC = m.pc
	dofile("src/scripts/main.lua")
	local function native(text)
		local f = fstr(text)
		native_hook("SET_TEXT").fn(function() return 0 end, 0x9000, f)
		return WSTR[MEM[f]]
	end
	draw()
	eq(native_count() + hook_count(), 0, "no name chosen: nothing hooked")
	eq(#SN.party, 0, "no name chosen: the party is not read")

	KEYS["Ctrl+Shift+N"]()
	draw()
	check(shown("Names for your party"), "the section is in the settings window")
	check(not shown("Buddy"), "the window never shows the real name")
	MOCK.tab = "nickname"
	draw()
	check(shown("Mask my name on screen") and not shown("just for fun") and not shown("Language"), "first tab alone")
	MOCK.tab = "options"
	draw()
	check(shown("Language") and shown("Status") and not shown("just for fun"), "last tab: language, shortcut, status")
	MOCK.click["Change"] = true
	draw()
	check(shown("Press the new shortcut"), "typing a new shortcut")
	MOCK.tab = "party"
	draw()
	check(shown("just for fun") and shown("Close") and not shown("Mask my name"), "the party has its own tab")
	MOCK.tab = nil
	eq(KEYS["Ctrl+Shift+N"](), true, "changing tab cancels the shortcut being typed: the old one works")
	KEYS["Ctrl+Shift+N"]()
	draw()
	MOCK.type_in = { ["##sn_party_1"] = "a<b" }
	draw()
	check(shown("Letters, digits"), "an invalid name is explained")
	MOCK.click["Apply##sn_party"] = true
	draw()
	eq(CONFIG_FILE.party_1 or "", "", "and not saved")
	MOCK.type_in = { ["##sn_party_1"] = " Tupper " }
	draw()
	MOCK.click["Apply##sn_party"] = true
	draw()
	eq(CONFIG_FILE.party_1, "Tupper", "saved, trimmed")
	eq(CONFIG_FILE.party_2, "", "an unusable saved name is dropped")
	eq(CONFIG_FILE.party_3, "", "an invalid saved name too")
	eq(native("Buddy"), "Tupper", "the first other member, without any masking on")
	eq(native("Buddy joined the party"), "Tupper joined the party", "inside a text")
	eq(native("Buddyx"), "Buddyx", "whole words only")
	eq(native("PalOne"), "PalOne", "everyone else keeps their name")
	eq(m.friend.m_sName, "Buddy", "the game's own data is not written")
	m.friend.m_sName = "Newcomer"
	eq(native("Newcomer"), "Tupper", "someone new in that place: renamed before the next pass")
	m.friend.m_sName = "Buddy"
	draw()

	-- with the made-up names on: the chosen name wins
	MOCK.toggle["Disguise other players' names"] = true
	draw()
	draw()
	eq(native("Buddy"), "Tupper", "the chosen name goes before the made-up one")
	check(native("PalOne") ~= "PalOne", "the others still get a made-up name")
	MOCK.toggle["Disguise other players' names"] = true
	draw()

	-- in a match, where the game may not list the party
	m.friend.bIsSelf = true
	m.pc.Pawn = Obj {}
	draw()
	draw()
	eq(native("Buddy"), "Tupper", "kept in the match")
	eq(SN.native.min_units, 5, "the guard is the party name: short cells are still skipped")
	local mute = { sPlayerName = "Tupper" }
	hook_for("TgClient.UIGameMoviePlayer.usc_toggle_player_mute").fn(nil, mute)
	eq(mute.sPlayerName, "Buddy", "muting a renamed member reaches the real one")

	-- a hot reload keeps it; an empty box removes it
	HOOKS, KEYS, CMDS = {}, {}, {}
	dofile("src/scripts/main.lua")
	draw()
	eq(native("Buddy"), "Tupper", "after a hot reload")
	KEYS["Ctrl+Shift+N"]()
	draw()
	MOCK.type_in = { ["##sn_party_1"] = "" }
	draw()
	MOCK.click["Apply##sn_party"] = true
	draw()
	eq(CONFIG_FILE.party_1, "", "removed")
	eq(native_count() + hook_count(), 0, "nothing hooked any more")
	for _, l in ipairs(LOG) do check(not l:find("Buddy", 1, true), "no member's name in the log") end
	for _, v in pairs(CONFIG_FILE) do check(v ~= "Buddy", "nor in the settings file") end
	CONFIG_FILE, PC = saved_cfg, saved_pc
end

section("languages")
local L = require("lib.sn_lang")
local Config = require("lib.sn_config")
eq(#Config.LANGUAGES, 9, "Auto + 8 languages")
for _, code in ipairs(Config.LANGUAGES) do
	if code ~= "auto" then
		check(L.native(code) ~= nil, code .. " has its own name")
		for k in pairs(L.en) do check(L[code][k] ~= nil, code .. " has " .. k) end
		for k in pairs(L[code]) do check(L.en[k] ~= nil, "en has " .. k .. " (" .. code .. ")") end
		L.set(code)
		check(L.t("st_hooks", 13, 13):find("13", 1, true) ~= nil, code .. ": st_hooks formats")
		check(L.t("credit", "Machi Konno", "machi.konno"):find("machi.konno", 1, true) ~= nil, code .. ": credit names the author")
		for _, k in ipairs({ "set_h", "key_label", "key_change", "key_default", "key_press", "key_saved",
				"key_cancelled", "key_need_mod", "key_reserved", "key_restored" }) do
			check(type(L[code][k]) == "string" and L[code][k] ~= "", code .. ": Settings text " .. k)
		end
		local r = L.t("key_reserved", "Ctrl+J", "Counter & Shop Helper")
		check(r:find("Ctrl+J", 1, true) and r:find("Counter & Shop Helper", 1, true), code .. ": key_reserved names the shortcut and its owner")
		check(L.t("key_saved", "Alt+K"):find("Alt+K", 1, true) ~= nil, code .. ": key_saved names the shortcut")
	end
end
L.set("en")
for _, k in ipairs({ "ob_limit", "ob_flash", "set_copies_help" }) do
	check(not L.en[k]:lower():find("real name", 1, true) and not L.en[k]:lower():find("real account name", 1, true), "en " .. k .. ": real username, not real name")
	check(not L.fr[k]:find("vrai nom", 1, true), "fr " .. k .. " : vrai pseudo, pas vrai nom")
end
check(L.fr.ob_flash:find("ton vrai pseudo", 1, true) ~= nil and L.fr.ob_limit:find("vrai pseudo de ton compte", 1, true) ~= nil, "fr : « ton vrai pseudo » / « vrai pseudo de ton compte », au tutoiement")
for code, game in pairs({ en = "INT", fr = "FRA", de = "DEU", it = "ITA", ru = "RUS", zh = "CHN", ja = "JPN", ko = "KOR" }) do
	LANG_CODE = game
	eq(L.resolve("auto"), code, "auto: " .. game .. " -> " .. code)
end
LANG_CODE = "POL"
eq(L.resolve("auto"), "en", "a language the mod does not have: English")
LANG_CODE = "INT"
eq(L.resolve("ja"), "ja", "a language picked by hand is kept")

section("sn_fonts: fonts for Cyrillic and CJK")
do
	local Fonts = require("lib.sn_fonts")
	local store = {}
	UI_READY = false
	local set = Fonts.tick(store, "ja", L, 0)
	eq(set.state, "pending", "nothing loaded before the UI is up")
	UI_READY = true
	FONTS_ADDED, QUEUED = {}, {}
	set = Fonts.tick(store, "ja", L, 1)
	eq(set.state, "queued", "load queued once the UI is up")
	eq(#FONTS_ADDED, 0, "no font added inside the frame")
	run_queued()
	eq(set.state, "loaded", "fonts added from tempest.queue")
	eq(#FONTS_ADDED, 8, "regular and bold: base font + 3 CJK merges each")
	check(FONTS_ADDED[1].path:find("segoeui.ttf", 1, true) and FONTS_ADDED[1].opts.ranges == Fonts.BASE_RANGES, "base font first, Latin + Cyrillic ranges")
	check(FONTS_ADDED[2].path:find("YuGothM", 1, true) and FONTS_ADDED[2].opts.merge, "the set's own CJK font merged first")
	local r = FONTS_ADDED[2].opts.ranges
	local function covers(ranges, cp)
		for i = 1, #ranges - 1, 2 do if ranges[i] <= cp and cp <= ranges[i + 1] then return true end end
		return false
	end
	check(covers(r, 0x8A00) and covers(r, 0x30AF), "Japanese glyphs of the texts included (言, ク)")
	check(not covers(r, 0x4E00 + 1), "glyphs not used by the texts left out")
	eq(r[#r], 0, "glyph ranges end with 0")
	set = Fonts.tick(store, "ja", L, 1.1)
	eq(set.state, "ready", "usable from the next frame")
	local used = nil
	Fonts.with(set, "bold", function() used = MOCK.font_used end)
	check(used == set.bold, "bold font pushed while drawing")
	-- a hot reload or a lost event: a queued load that never ran is queued again, then given up
	check(Fonts.RETRY < 10 and Fonts.TRIES == 3, "retry delay under 10 s, 3 tries")
	local ko = Fonts.tick(store, "ko", L, 100)
	QUEUED = {}
	Fonts.tick(store, "ko", L, 101)
	eq(ko.tries, 1, "not queued again before the delay")
	Fonts.tick(store, "ko", L, 110)
	eq(ko.tries, 2, "a load that never ran is queued again")
	QUEUED = {}
	Fonts.tick(store, "ko", L, 120)
	QUEUED = {}
	Fonts.tick(store, "ko", L, 130)
	eq(ko.state, "failed", "given up after 3 tries: default font")
	QUEUED = {}
	local drawn = false
	Fonts.with(ko, "regular", function() drawn = true end)
	check(drawn, "a failed set still draws (default font)")
	-- a missing font file: ui.add_font gives nil, nothing is merged into it, the default font stays
	MISSING_FONTS["C:\\Windows\\Fonts\\segoeui.ttf"] = true
	FONTS_ADDED = {}
	local latin = Fonts.tick(store, "ru", L, 40)
	run_queued()
	MISSING_FONTS = {}
	eq(latin.regular, nil, "missing regular font: none")
	eq(#FONTS_ADDED, 5, "no CJK merge into a missing base font (1 + bold 1 + 3)")
	eq(Fonts.group("fr"), "latin", "French, German, Italian, Russian: the Latin / Cyrillic set")
	eq(Fonts.group("zh"), "zh", "Chinese: its own set")
end

section("main: every language in the windows")
PC = W.pc
for _, code in ipairs({ "de", "it", "ru", "zh", "ja", "ko" }) do
	CONFIG_FILE = { enabled = true, nickname = "Nick", onboarded = true, game_copies = true, language = code }
	HOOKS, KEYS, CMDS = {}, {}, {}
	dofile("src/scripts/main.lua")
	KEYS["Ctrl+Shift+N"]()
	draw()
	draw()
	check(shown(L[code].set_enabled), code .. ": settings window in its language")
	check(shown(L[code].set_copies), code .. ": the screens option in its language")
	check(shown(L[code].st_name_seen), code .. ": status in its language")
	check(shown("Machi Konno") and shown("machi.konno"), code .. ": footer credits the author")
	KEYS["Ctrl+Shift+N"]()
	draw()
end
CONFIG_FILE.language = "auto"

section("timing (informative, this PC, game's Lua 5.1 without the game)")
do
	-- 20 scoreboard-like texts set 500 times each (10,000 calls): the old path (every text masked
	-- every time) against the current path (the hook with its cache).
	local Text = require("lib.sn_text")
	local M = require("lib.sn_matchid")
	local m = Text.context({ REAL, STEAM }, "Nick", "CLAN")
	local texts = {}
	for i = 1, 19 do texts[i] = "Player" .. i .. "  " .. (i * 7) .. "/" .. i .. "/" .. (i * 3) end
	texts[20] = "Match ID: 1234567890"
	local seen = {}
	local t0 = REAL_CLOCK()
	for _ = 1, 500 do
		for i = 1, 20 do M.mask((Text.mask(texts[i], m)), seen) end
	end
	local old = (REAL_CLOCK() - t0) * 1000
	local hook = hook_for("GFxUI.GFxObject.SetString").fn
	t0 = REAL_CLOCK()
	for _ = 1, 500 do
		for i = 1, 20 do hook(SB, { S = texts[i] }) end
	end
	local new = (REAL_CLOCK() - t0) * 1000
	note(string.format("INFO 10,000 texts: %.1f ms without the cache, %.1f ms with it, i.e. %.4f -> %.4f ms per text",
		old, new, old / 10000, new / 10000))
	check(new < old, "the cached hook path is faster than masking every text")
end

section("privacy")
for _, s in ipairs(LOG) do EVERYTHING[#EVERYTHING + 1] = s end
for _, s in ipairs(TOASTS) do EVERYTHING[#EVERYTHING + 1] = s end
for _, v in pairs(CONFIG_FILE) do EVERYTHING[#EVERYTHING + 1] = tostring(v) end
local leaks = 0
for _, s in ipairs(EVERYTHING) do
	if s:lower():find(REAL:lower(), 1, true) or s:lower():find(STEAM:lower(), 1, true) then
		leaks = leaks + 1
		note("LEAK " .. s)
	end
end
eq(leaks, 0, "the account and Steam names never reached the log, a toast, the config or a window (" .. #EVERYTHING .. " strings)")
check(SAVES > 0, "config saved during the run")
local id_leaks = 0
for _, s in ipairs(LOG) do if s:find("1234567890", 1, true) then id_leaks = id_leaks + 1 end end
for _, v in pairs(CONFIG_FILE) do if tostring(v):find("1234567890", 1, true) then id_leaks = id_leaks + 1 end end
eq(id_leaks, 0, "the match ID never reached the log or the config")

-- ------------------------------------------------------------------ report
note(passed .. " passed, " .. failed .. " failed")
local f = io.open(REPORT, "w")
if f then
	f:write(table.concat(lines, "\n"), "\n")
	f:close()
end
if failed > 0 then error(failed .. " test(s) failed, see " .. REPORT) end

-- Stream Nickname: the quick start and the settings window (Tempest's ui API, called directly).
--
-- Same look as Counter & Shop Helper: its palette and spacing, a bold title, sections under
-- separator headers, a footer with the version and the author. Fonts: lib/sn_fonts.lua.
-- Neither window ever shows the account name: only whether it was found.

local Text = require("lib.sn_text")
local Config = require("lib.sn_config")
local L = require("lib.sn_lang")
local Fonts = require("lib.sn_fonts")
local Keys = require("lib.sn_keys")

local V = {}

local WIDTH = 540
local C = {
	ACCENT = { 1.0, 0.80, 0.35, 1 }, DIM = { 0.66, 0.68, 0.74, 1 }, GOOD = { 0.55, 0.85, 0.55, 1 },
	WARN = { 1.0, 0.70, 0.35, 1 }, BAD = { 1.0, 0.50, 0.42, 1 },
}
local COLORS = {
	WindowBg = { 0.07, 0.08, 0.11, 0.96 }, PopupBg = { 0.09, 0.10, 0.14, 0.98 }, Border = { 0.24, 0.26, 0.34, 0.8 },
	TitleBg = { 0.09, 0.10, 0.14, 1 }, TitleBgActive = { 0.13, 0.14, 0.20, 1 },
	FrameBg = { 0.14, 0.15, 0.21, 1 }, FrameBgHovered = { 0.20, 0.22, 0.30, 1 }, FrameBgActive = { 0.26, 0.28, 0.38, 1 },
	Button = { 0.19, 0.21, 0.29, 1 }, ButtonHovered = { 0.30, 0.33, 0.45, 1 }, ButtonActive = { 0.62, 0.46, 0.16, 1 },
	Header = { 0.19, 0.21, 0.29, 1 }, HeaderHovered = { 0.30, 0.33, 0.45, 1 }, HeaderActive = { 0.62, 0.46, 0.16, 1 },
	Tab = { 0.13, 0.14, 0.20, 1 }, TabHovered = { 0.30, 0.33, 0.45, 1 }, TabSelected = { 0.62, 0.46, 0.16, 1 },
	CheckMark = { 1.0, 0.80, 0.35, 1 }, Separator = { 0.26, 0.28, 0.36, 1 },
	Text = { 0.93, 0.93, 0.95, 1 }, TextDisabled = { 0.62, 0.64, 0.70, 1 },
}
local VARS = {
	WindowRounding = { 8 }, FrameRounding = { 5 }, PopupRounding = { 6 }, GrabRounding = { 4 },
	WindowPadding = { 16, 12 }, FramePadding = { 8, 5 }, ItemSpacing = { 8, 7 }, WindowBorderSize = { 1 },
}

-- Runs fn with the mod's colours and spacing pushed. They are popped even when fn raises, so an
-- error in a window never leaves the game's own UI in the mod's theme; the error is raised again.
local function themed(fn)
	local nc, nv = 0, 0
	for name, c in pairs(COLORS) do
		ui.push_color(ui.Col[name], c[1], c[2], c[3], c[4])
		nc = nc + 1
	end
	for name, v in pairs(VARS) do
		ui.push_var(ui.StyleVar[name], v[1], v[2])
		nv = nv + 1
	end
	local ok, err = pcall(fn)
	ui.pop_var(nv)
	ui.pop_color(nc)
	if not ok then error(err, 0) end
end

local function para(s)
	ui.text_wrapped("%s", s)
end

local function para_colored(c, s)
	ui.push_text_wrap_pos(0)
	ui.text_colored(c[1], c[2], c[3], c[4], "%s", s)
	ui.pop_text_wrap_pos()
end

local function heading(s)
	ui.spacing()
	ui.separator_text(s)
end

-- The window's title in bold and its one-line summary.
local function header(A)
	Fonts.with(A.fonts, "bold", function()
		ui.text_colored(C.ACCENT[1], C.ACCENT[2], C.ACCENT[3], C.ACCENT[4], "%s", L.t("title_settings"))
	end)
	para_colored(C.DIM, L.t("subtitle"))
end

-- The version and the author, under a separator.
local function footer(A)
	ui.spacing()
	ui.separator()
	ui.text_disabled("%s", L.t("title_settings") .. "  ·  v" .. A.version .. "  ·  " .. L.t("credit", A.author, A.discord))
end

-- Centred, auto height, the first time a window appears.
local function place()
	local sw, sh = ui.screen()
	ui.set_next_window_pos(sw / 2, sh / 2, ui.Cond.Appearing, 0.5, 0.5)
	ui.set_next_window_size(WIDTH, 0, ui.Cond.Appearing)
end

-- The nickname box: edits A.draft; returns the valid nickname or nil and why.
local function nickname_box(A)
	ui.set_next_item_width(280)
	local v, changed = ui.input_text_with_hint("##sn_nick", L.t("nick_hint"), A.draft, 80)
	if changed then A.draft = v end
	return Text.validate(A.draft)
end

local function nickname_error(A, why)
	if why and Text.trim(A.draft) ~= "" then para_colored(C.BAD, L.t("err_" .. why)) end
end

-- Auto (the game's language) and the 8 languages, each in its own name.
local function language_picker(A)
	local labels, index = {}, 1
	for i, code in ipairs(Config.LANGUAGES) do
		labels[i] = code == "auto" and L.t("lang_auto", L.native(A.game_language)) or L.native(code)
		if code == A.cfg.language then index = i end
	end
	ui.set_next_item_width(280)
	local picked, changed = ui.combo("##sn_language", index, labels)
	if changed then A.set_language(Config.LANGUAGES[picked]) end
end

local function onboarding(A)
	place()
	local open = ui.window(L.t("title_onboarding") .. "###sn_onboarding",
		{ open = true, flags = ui.WindowFlags.NoCollapse }, function()
			header(A)
			ui.spacing()
			para(L.t("ob_intro"))
			heading(L.t("ob_what_h"))
			para(L.t("ob_what"))
			heading(L.t("ob_limit_h"))
			para(L.t("ob_limit"))
			ui.spacing()
			para_colored(C.WARN, L.t("ob_flash"))
			heading(L.t("set_language"))
			language_picker(A)
			heading(L.t("nick_label"))
			local nick, why = nickname_box(A)
			nickname_error(A, why)
			ui.spacing()
			ui.begin_disabled(nick == nil)
			if ui.button(L.t("btn_start")) and nick then A.start(nick) end
			ui.end_disabled()
			ui.same_line()
			if ui.button(L.t("btn_later")) then A.close() end
			ui.spacing()
			para_colored(C.DIM, L.t("reopen", A.cfg.hotkey, A.command))
			footer(A)
		end)
	if open == false then A.close() end
end

-- One line per check: found in green, still waiting in amber, not available in red.
local function status(A)
	local cfg, S = A.cfg, A.S
	heading(L.t("status_h"))
	if not cfg.enabled then
		para_colored(C.DIM, L.t("st_off"))
		return
	end
	if #S.names - (S.platform_seen and 1 or 0) > 0 then
		para_colored(C.GOOD, L.t("st_name_seen"))
	else
		para_colored(C.WARN, L.t("st_name_wait"))
	end
	if S.platform_seen then
		para_colored(C.GOOD, L.t("st_platform_seen"))
	else
		para_colored(C.WARN, L.t("st_platform_wait"))
	end
	local h = A.hooks
	if h then
		para_colored(#h.ids == h.total and C.GOOD or C.WARN, L.t("st_hooks", #h.ids, h.total))
		for _, f in ipairs(h.failed) do para_colored(C.BAD, L.t("st_failed", f.spec)) end
	end
	if cfg.game_copies then
		para(L.t("st_copies", A.shown))
		if S.native then
			para_colored(C.GOOD, L.t("st_native_on", S.native.rewritten))
		else
			para_colored(C.BAD, L.t("st_native_off"))
		end
	end
end

-- The shortcut row: the current shortcut, Change (then the next keys typed make the new one), Default.
local function shortcut(A)
	local cfg = A.cfg
	ui.text("%s", L.t("key_label"))
	ui.same_line()
	ui.text_colored(C.ACCENT[1], C.ACCENT[2], C.ACCENT[3], C.ACCENT[4], "%s", A.typing_key and "..." or cfg.hotkey)
	if not A.typing_key then
		ui.same_line()
		if ui.button(L.t("key_change")) then A.typing_key, A.key_msg = true, nil end
		if cfg.hotkey ~= Keys.DEFAULT then
			ui.same_line()
			if ui.button(L.t("key_default")) then
				A.set_hotkey(Keys.DEFAULT)
				A.key_msg, A.key_ok = L.t("key_restored", Keys.DEFAULT), true
			end
		end
	end
	if A.typing_key then
		para_colored(C.ACCENT, L.t("key_press"))
		local typed = Keys.poll()
		if typed == "cancel" then
			A.typing_key, A.key_msg, A.key_ok = false, L.t("key_cancelled"), true
		elseif typed then
			A.typing_key = false
			local ok, why, who = A.set_hotkey(typed)
			if ok then
				A.key_msg, A.key_ok = L.t("key_saved", typed), true
			elseif why == "reserved" then
				A.key_msg, A.key_ok = L.t("key_reserved", typed, who), false
			else
				A.key_msg, A.key_ok = L.t("key_need_mod"), false
			end
		end
	end
	if A.key_msg then para_colored(A.key_ok and C.GOOD or C.BAD, A.key_msg) end
end

-- The names chosen for the party members: one box per place, two per line, one Apply for all.
local function party_tab(A)
	para_colored(C.DIM, L.t("party_help"))
	local names, why, changed = {}, nil, false
	for i = 1, Config.PARTY do
		if i % 2 == 0 then ui.same_line() end
		ui.text("%s", tostring(i))
		ui.same_line()
		ui.set_next_item_width(220)
		local v, typed = ui.input_text_with_hint("##sn_party_" .. i, L.t("party_hint", i), A.party_draft[i], 80)
		if typed then A.party_draft[i] = v end
		local name, err = Text.validate(A.party_draft[i])
		if err and err ~= "empty" then why = err end
		names[i] = name or ""
		if names[i] ~= A.cfg["party_" .. i] then changed = true end
	end
	local ready = changed and not why
	ui.begin_disabled(not ready)
	if ui.button(L.t("btn_apply") .. "##sn_party") and ready then A.set_party(names) end
	ui.end_disabled()
	if why then para_colored(C.BAD, L.t("err_" .. why)) end
end

local function nickname_tab(A)
	local cfg = A.cfg
	ui.begin_disabled(cfg.nickname == "")
	local on, toggled = ui.checkbox(L.t("set_enabled"), cfg.enabled)
	ui.end_disabled()
	if toggled then A.set_enabled(on) end
	if cfg.enabled then para_colored(C.GOOD, L.t("st_on", cfg.nickname)) end

	heading(L.t("nick_label"))
	local nick, why = nickname_box(A)
	ui.same_line()
	ui.begin_disabled(nick == nil or nick == cfg.nickname)
	if ui.button(L.t("btn_apply")) and nick then A.apply_nickname(nick) end
	ui.end_disabled()
	nickname_error(A, why)

	heading(L.t("set_screens_h"))
	local copies, copies_changed = ui.checkbox(L.t("set_copies"), cfg.game_copies)
	if copies_changed then A.set_game_copies(copies) end
	para_colored(C.DIM, L.t("set_copies_help"))
	local hide_id, hide_id_changed = ui.checkbox(L.t("set_match_id"), cfg.match_id)
	if hide_id_changed then A.set_match_id(hide_id) end
	para_colored(C.DIM, L.t("set_match_id_help"))
	local others, others_changed = ui.checkbox(L.t("set_others"), cfg.others)
	if others_changed then A.set_others(others) end
	para_colored(C.DIM, L.t("set_others_help"))
end

local function options_tab(A)
	ui.text("%s", L.t("set_language"))
	ui.same_line()
	language_picker(A)
	ui.spacing()
	shortcut(A)
	status(A)
	ui.spacing()
	if ui.button(L.t("btn_tutorial")) then A.open("onboarding") end
end

local function settings(A)
	place()
	ui.set_next_window_size(WIDTH, 0, ui.Cond.Always)   -- the height follows the tab
	local open = ui.window(L.t("title_settings") .. "###sn_settings",
		{ open = true, flags = ui.WindowFlags.NoCollapse }, function()
			header(A)
			ui.spacing()
			ui.tab_bar("sn_tabs", function()
				-- leaving the last tab cancels a shortcut being typed: it would block the old one
				ui.tab_item(L.t("nick_label") .. "###sn_tab_nickname", function()
					A.typing_key = false
					nickname_tab(A)
				end)
				ui.tab_item(L.t("party_h") .. "###sn_tab_party", function()
					A.typing_key = false
					party_tab(A)
				end)
				ui.tab_item(L.t("set_h") .. "###sn_tab_options", function() options_tab(A) end)
			end)
			ui.spacing()
			if ui.button(L.t("btn_close")) then A.close() end
			footer(A)
		end)
	if open == false then A.close() end
end

function V.draw(A)
	if not A.view then return end
	Fonts.with(A.fonts, "regular", function()
		themed(function()
			if A.view == "onboarding" then
				onboarding(A)
			else
				settings(A)
			end
		end)
	end)
end

return V

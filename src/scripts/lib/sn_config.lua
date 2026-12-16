-- Stream Nickname: settings (tempest.config / tempest.save_config).
--
-- The file holds the nickname, the names chosen for the party, five switches, the language and the
-- shortcut, nothing else: no real name and no match ID is ever written to disk (learnt from the game
-- each session, memory only).

local Text = require("lib.sn_text")
local Keys = require("lib.sn_keys")

local C = {}

C.LANGUAGES = { "auto", "en", "fr", "de", "it", "ru", "zh", "ja", "ko" }

C.PARTY = 4   -- party members besides the player

C.DEFAULTS = {
	enabled = false,     -- masking on
	nickname = "",       -- what the screen shows instead of the account name
	onboarded = false,   -- the quick start was finished once
	game_copies = true,  -- also rewrite the game's own copies of the name (menus, party, loading screen)
	match_id = true,     -- hide the match ID (scoreboard) while masking is on (lib/sn_matchid.lua)
	others = false,      -- made-up names for the other players of the match and party (lib/sn_alias.lua)
	party_1 = "",        -- the names chosen for the party members, by place in the party ("" = none)
	party_2 = "",
	party_3 = "",
	party_4 = "",
	language = "auto",   -- the mod's windows: auto (the game's language) or one of C.LANGUAGES
	hotkey = Keys.DEFAULT,   -- the shortcut that opens the settings window (lib/sn_keys.lua)
}

local function bool(v, default)
	if type(v) == "boolean" then return v end
	return default
end

-- Any table -> valid settings. An invalid nickname is dropped and turns masking off; an unusable
-- shortcut goes back to the default one.
function C.sanitize(raw)
	raw = type(raw) == "table" and raw or {}
	local nick = type(raw.nickname) == "string" and Text.validate(raw.nickname) or nil
	local lang = "auto"
	for _, l in ipairs(C.LANGUAGES) do
		if raw.language == l then lang = l end
	end
	local clean = {
		enabled = bool(raw.enabled, C.DEFAULTS.enabled) and nick ~= nil,
		nickname = nick or "",
		onboarded = bool(raw.onboarded, C.DEFAULTS.onboarded),
		game_copies = bool(raw.game_copies, C.DEFAULTS.game_copies),
		match_id = bool(raw.match_id, C.DEFAULTS.match_id),
		others = bool(raw.others, C.DEFAULTS.others),
		language = lang,
		hotkey = Keys.check(raw.hotkey) == nil and raw.hotkey or Keys.DEFAULT,
	}
	for i = 1, C.PARTY do
		local name = raw["party_" .. i]
		clean["party_" .. i] = type(name) == "string" and Text.validate(name) or ""
	end
	return clean
end

function C.read()
	return C.sanitize(tempest.config(C.DEFAULTS))
end

function C.save(cfg)
	local clean = C.sanitize(cfg)
	tempest.save_config(clean)
	return clean
end

return C

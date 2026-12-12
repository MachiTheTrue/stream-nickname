-- Stream Nickname: the text on its way to the screen (Tempest hooks, local only).
--
-- Three kinds of hook, all of which only edit text that is about to be shown:
--   TEXT     GFx natives (tempest.before): every string a game script, or another mod, hands to a
--            Scaleform movie. Covers the scripted HUD: scoreboard (Tab), team bars, kill feed, chat,
--            end-of-match screens.
--   ARGS     script functions that receive names to show (tempest.before): chat lines, kill / assist
--            alerts.
--   RETURNS  script functions that return a name to show (tempest.on, ReturnValue): names over
--            pawns, message names, team rosters, the platform display name.
-- Nothing here calls the game or changes game state. A handler never returns false (no call is
-- cancelled).
--
-- A spec Tempest refuses (for example a native it cannot detour) raises when the hook is set: that
-- one call is protected so the others still install, and the settings window lists what failed.
--
-- Only what the switches need is installed (H.enable's `names`): the match ID alone needs the TEXT
-- hooks, not the name functions. A text that held the match ID tells main.lua which GFx object shows
-- it (on_id), so the ID can be hidden again on that object when the option comes back on; a new chat
-- line tells it that the chat copies changed (on_chat): the chat is reread right after, not polled.

local H = {}

H.TEXT = {
	{ spec = "GFxUI.GFxObject.SetString", param = "S", member = "Member" },
	{ spec = "GFxUI.GFxObject.SetText", param = "Text", spot = true },
	{ spec = "GFxUI.GFxObject.SetElementString", param = "S" },
	{ spec = "GFxUI.GFxObject.SetElementMemberString", param = "S" },
	{ spec = "GFxUI.GFxMoviePlayer.SetVariableString", param = "S" },
}

H.ARGS = {
	{ spec = "TgClient.TgGameDC_Chat.AddChatMsg", params = { "senderName", "msg" }, chat = true },
	{ spec = "TgClient.TgGameDC_Chat.AddLocalChatMsg", params = { "senderName", "msg" }, chat = true },
	{ spec = "TgGame.TgPlayerController.AddKillAlert", params = { "KillerName", "KilledName" } },
	{ spec = "TgGame.TgPlayerController.AddAssistAlert", params = { "KillerName", "KilledName" } },
	-- the other way round: muting a player shown under a made-up name must reach the real one
	{ spec = "TgClient.UIGameMoviePlayer.usc_toggle_player_mute", params = { "sPlayerName" }, real = true },
}

H.RETURNS = {
	{ spec = "TgGame.TgRepInfo_Player.GetPlayerNameForMsgDisplay" },
	{ spec = "TgGame.TgPawn.GetPlayerNameForRender" },
	{ spec = "TgGame.TgRepInfo_TaskForce.GetPlayerName" },
	{ spec = "TgClient.UIGameMoviePlayer.GetPlayerDisplayName" },
}

-- Every hook, in install order, with its kind; `names` false: the TEXT hooks only.
function H.all(names)
	local out = {}
	for _, h in ipairs(H.TEXT) do out[#out + 1] = { kind = "text", h = h } end
	if names == false then return out end
	for _, h in ipairs(H.ARGS) do out[#out + 1] = { kind = "args", h = h } end
	for _, h in ipairs(H.RETURNS) do out[#out + 1] = { kind = "returns", h = h } end
	return out
end

-- p[name] masked when it changes; returns the original and the match ID flag when it does.
local function edit(p, name, mask)
	local v = p[name]
	if type(v) == "string" then
		local masked, changed, id = mask(v)
		if changed then
			p[name] = masked
			return v, masked, id
		end
	end
end

local function handler(kind, h, o)
	local mask = o.mask
	if kind == "text" then
		if h.spot or h.member then
			return function(obj, p)
				local raw, masked, id = edit(p, h.param, mask)
				if id then o.on_id(obj:ptr(), h.member and p[h.member] or nil, raw, masked) end
			end
		end
		return function(_, p) edit(p, h.param, mask) end
	elseif kind == "args" then
		if h.real then
			return function(_, p) p.sPlayerName = o.real(p.sPlayerName) end
		end
		return function(_, p)
			for _, name in ipairs(h.params) do edit(p, name, mask) end
			if h.chat then o.on_chat() end
		end
	end
	return function(_, p) edit(p, "ReturnValue", mask) end
end

-- Install the hooks; o = { mask = fn(s) -> masked, changed, id; on_id = fn(ptr, member, raw, shown);
-- on_chat = fn(); real = fn(name) -> the real name behind a made-up one; names = false for the TEXT hooks only }. Returns the state for disable() and the
-- settings window: { ids = { ... }, failed = { { spec, why }, ... }, total = n, names = bool }.
function H.enable(o)
	local state = { ids = {}, failed = {}, total = 0, names = o.names ~= false }
	for _, e in ipairs(H.all(o.names)) do
		state.total = state.total + 1
		local set = e.kind == "returns" and tempest.on or tempest.before
		local ok, id = pcall(set, e.h.spec, handler(e.kind, e.h, o))
		if ok and id then
			state.ids[#state.ids + 1] = id
		else
			state.failed[#state.failed + 1] = { spec = e.h.spec, why = tostring(id) }
		end
	end
	return state
end

function H.disable(state)
	if not state then return end
	for _, id in ipairs(state.ids) do tempest.off(id) end
	state.ids = {}
end

return H

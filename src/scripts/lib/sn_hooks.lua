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

local H = {}

H.TEXT = {
	{ spec = "GFxUI.GFxObject.SetString", param = "S" },
	{ spec = "GFxUI.GFxObject.SetText", param = "Text" },
	{ spec = "GFxUI.GFxObject.SetElementString", param = "S" },
	{ spec = "GFxUI.GFxObject.SetElementMemberString", param = "S" },
	{ spec = "GFxUI.GFxMoviePlayer.SetVariableString", param = "S" },
}

H.ARGS = {
	{ spec = "TgClient.TgGameDC_Chat.AddChatMsg", params = { "senderName", "msg" } },
	{ spec = "TgClient.TgGameDC_Chat.AddLocalChatMsg", params = { "senderName", "msg" } },
	{ spec = "TgGame.TgPlayerController.AddKillAlert", params = { "KillerName", "KilledName" } },
	{ spec = "TgGame.TgPlayerController.AddAssistAlert", params = { "KillerName", "KilledName" } },
}

H.RETURNS = {
	{ spec = "TgGame.TgRepInfo_Player.GetPlayerNameForMsgDisplay" },
	{ spec = "TgGame.TgPawn.GetPlayerNameForRender" },
	{ spec = "TgGame.TgRepInfo_TaskForce.GetPlayerName" },
	{ spec = "TgClient.UIGameMoviePlayer.GetPlayerDisplayName" },
}

-- Every hook, in install order, with its kind.
function H.all()
	local out = {}
	for _, h in ipairs(H.TEXT) do out[#out + 1] = { kind = "text", h = h } end
	for _, h in ipairs(H.ARGS) do out[#out + 1] = { kind = "args", h = h } end
	for _, h in ipairs(H.RETURNS) do out[#out + 1] = { kind = "returns", h = h } end
	return out
end

local function edit(p, name, mask)
	local v = p[name]
	if type(v) == "string" then
		local masked, changed = mask(v)
		if changed then p[name] = masked end
	end
end

local function handler(kind, h, mask)
	if kind == "text" then
		return function(_, p) edit(p, h.param, mask) end
	elseif kind == "args" then
		return function(_, p)
			for _, name in ipairs(h.params) do edit(p, name, mask) end
		end
	end
	return function(_, p) edit(p, "ReturnValue", mask) end
end

-- Install every hook; `mask(s)` -> masked, changed. Returns the state for disable() and status():
-- { ids = { ... }, failed = { { spec, why }, ... }, total = n }.
function H.enable(mask)
	local state = { ids = {}, failed = {}, total = 0 }
	for _, e in ipairs(H.all()) do
		state.total = state.total + 1
		local set = e.kind == "returns" and tempest.on or tempest.before
		local ok, id = pcall(set, e.h.spec, handler(e.kind, e.h, mask))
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

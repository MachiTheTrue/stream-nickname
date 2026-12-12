-- Stream Nickname: the game's own copies of the local player's name (reflection, local only).
--
-- Where the name lives on the client (Paladins 8.1.5839.0, TgClient / TgGame classes):
--   UI data (menus, party, champion select, loading screen; Scaleform reads these natively):
--     myHUD.m_pMovie.m_UIDataManager.m_Social.m_Party[i]            UIDataPlayer, bIsSelf, m_sName
--     myHUD.m_pMovie.m_UIDataManager.m_Match.MatchMembers[i]        UIData_MatchMember, m_sName
--        .pPlayerData                                               UIDataPlayer, bIsSelf, m_sName
--   Match (scoreboard, kill feed, chat):
--     PlayerController.PlayerReplicationInfo                        TgRepInfo_Player, PlayerName,
--                                                                   c_PlayerNameWithTag, r_ClanTag
--
-- The account name is learnt from the UI data's self entries only (bIsSelf): a locally hosted
-- range names its player "Player", which must never be taken for the account name. The player info
-- is rewritten only when it holds a name learnt there.
--
-- Writing these fields changes what this PC shows. They are display copies the server fills in
-- (the player info is replicated server -> client and never sent back); the only game function called
-- here is LocalPlayer.GetNickname (read only), so nothing is requested from the server. The originals
-- are kept in memory and written back when masking is turned off.

local Text = require("lib.sn_text")

local G = {}

-- o.name, or nil when o is nil or has no such property.
local function field(o, name)
	if o == nil or not o:has(name) then return nil end
	return o[name]
end

local function key(slot)
	return tostring(slot.o:ptr()) .. "." .. slot.prop
end

-- A slot's text: a property, or for a "text" slot what a GFx text field shows.
local function read(slot)
	if slot.kind == "text" then return slot.o:GetText() end
	return slot.o[slot.prop]
end

local function write(slot, s)
	if slot.kind == "text" then slot.o:SetText(s) else slot.o[slot.prop] = s end
end

local function listed(list, v)
	for _, x in ipairs(list) do
		if Text.same(x, v) then return true end
	end
	return false
end

-- The places holding the local player's name now, as { o, prop, kind }, and the player info.
--   "ui": a UI data copy of the account (learnt from, rewritten)
--   "pri": the player info's name (rewritten when it holds a learnt name)
--   "tagged": the player info's "[TAG] Name" copy (rewritten when it contains a learnt name)
function G.slots(pc)
	local out = {}
	local function add(o, prop, kind)
		if o and o:has(prop) then out[#out + 1] = { o = o, prop = prop, kind = kind } end
	end
	local dm = field(field(field(pc, "myHUD"), "m_pMovie"), "m_UIDataManager")
	local party = field(field(dm, "m_Social"), "m_Party")
	if party then
		for _, p in party:items() do
			if p and field(p, "bIsSelf") then add(p, "m_sName", "ui") end
		end
	end
	local members = field(field(dm, "m_Match"), "MatchMembers")
	if members then
		for _, mm in members:items() do
			local pd = mm and field(mm, "pPlayerData")
			if pd and field(pd, "bIsSelf") then
				add(mm, "m_sName", "ui")
				add(pd, "m_sName", "ui")
			end
		end
	end
	local pri = field(pc, "PlayerReplicationInfo")
	add(pri, "PlayerName", "pri")
	add(pri, "c_PlayerNameWithTag", "tagged")
	-- the lobby HUD keeps the name for its "call to arms" panel, on the live HUD and on the class
	-- default object
	add(field(pc, "myHUD"), "m_PlayerCTAName", "pri")
	if not G.lobby_cdo then G.lobby_cdo = tempest.default_object("TgClient.TgLobbyHUD") end
	add(G.lobby_cdo, "m_PlayerCTAName", "pri")
	return out, pri
end

-- Chat lines kept by the UI data (m_UIDataManager.m_Chat.m_AllChatData[].ChatData[], TgChatData): the
-- chat windows are redrawn from them. Own lines carry the account name as m_sSender; any line can quote
-- it in m_sMessage. New lines are added at the end, so only the last `tail` lines of each channel are
-- read (nil = every line, once when masking starts or the name or nickname changes, see main.lua):
-- the cost stays the same however long the chat grows.
function G.chat_slots(pc, tail)
	local out = {}
	local dm = field(field(field(pc, "myHUD"), "m_pMovie"), "m_UIDataManager")
	local all = field(field(dm, "m_Chat"), "m_AllChatData")
	if not all then return out end
	for _, channel in all:items() do
		local lines = channel and channel.ChatData
		if lines then
			local n = #lines
			for i = tail and math.max(1, n - tail + 1) or 1, n do
				local cd = lines[i]
				if cd and cd:has("m_sSender") then
					out[#out + 1] = { o = cd, prop = "m_sSender", kind = "pri" }
					if cd:has("m_sMessage") then out[#out + 1] = { o = cd, prop = "m_sMessage", kind = "tagged" } end
				end
			end
		end
	end
	return out
end

-- The player card of the home screen (bottom right: UIProfileMini.m_PlayerName, UIComponent_PlayerName).
-- The game's C++ code writes the name on it once, when the lobby opens, and does not look at m_sName
-- again until the party changes: a nickname set later would not show. It fills two things: the plain
-- name (a clip with its text field) and the layers of the VIP name (text fields).
function G.home_slots(pc)
	local out = {}
	local movie = field(field(pc, "myHUD"), "m_pMovie")
	if not (movie and movie:has("m_Scenes")) then return out end
	local card = field(movie:map("m_Scenes", "name", "object"):get("UIProfileMini"), "m_PlayerName")
	if not card then return out end
	local function add(o)
		if o then out[#out + 1] = { o = o, prop = "text", kind = "text" } end
	end
	local plain = card.m_mcNameStandard
	add(plain and plain:GetObject("TF"))
	for _, layer in card.m_mcNamePaidBattlePassStrokes:items() do add(layer) end
	return out
end

-- Learn the account name(s) and the clan tag. S.names / S.tag live in memory only. A value that is
-- (or was, this session) the nickname is never learnt. true when something new was learnt.
function G.learn(slots, pri, S, nick, platform)
	local changed = false
	for _, slot in ipairs(slots) do
		if slot.kind == "ui" then
			local v = slot.o[slot.prop]
			if type(v) == "string" and v ~= "" and not Text.same(v, nick) and not listed(S.retired, v)
				and not listed(S.names, v) then
				S.names[#S.names + 1] = v
				changed = true
			end
		end
	end
	if G.learnable(platform, S, nick) then
		S.names[#S.names + 1] = platform
		S.platform_seen = true
		changed = true
	end
	local tag = field(pri, "r_ClanTag")
	if type(tag) == "string" and tag ~= "" and tag ~= S.tag then
		S.tag = tag
		changed = true
	end
	return changed
end

-- A platform name worth masking: not empty, not the range's "Player", not a nickname of this session,
-- not already known.
function G.learnable(name, S, nick)
	return type(name) == "string" and #name >= 2 and name ~= "Player" and not Text.same(name, nick)
		and not listed(S.retired, name) and not listed(S.names, name)
end

-- The platform (Steam) display name of the local player: Engine.LocalPlayer.GetNickname(), a read-only
-- call. The main menu shows it, and the lobby's player info holds it, so it is masked like the
-- account name. nil when there is no local player object yet.
function G.platform_name(pc)
	local lp = field(pc, "Player")
	if not (lp and lp:is_a("Engine.LocalPlayer")) then return nil end
	local name = lp:GetNickname()
	if type(name) == "string" and name ~= "" then return name end
	return nil
end

-- Show the nickname in every slot that holds the account name. Returns how many slots show it.
function G.apply(slots, S, m, nick)
	local shown = 0
	for _, slot in ipairs(slots) do
		local v = read(slot)
		local new
		if slot.kind == "tagged" or slot.kind == "text" then
			local masked, changed = Text.mask(v, m)
			if changed then new = masked end
		elseif listed(S.names, v) then
			new = nick
		end
		if new and new ~= v then
			S.orig[key(slot)] = v
			write(slot, new)
			v = new
		end
		if type(v) == "string" and v:find(m.nick_pat) then
			shown = shown + 1
		end
	end
	return shown
end

-- Put the account name back wherever the slot still shows `nick` (masking off, nickname changed).
function G.restore(slots, S, nick)
	for _, slot in ipairs(slots) do
		local v = read(slot)
		local k = key(slot)
		local orig = S.orig[k] or (slot.kind ~= "tagged" and S.names[1]) or nil
		if type(v) == "string" and nick ~= "" and Text.same(v, nick) and orig then
			write(slot, orig)
		end
		S.orig[k] = nil
	end
end

return G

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
local Alias = require("lib.sn_alias")

local G = {}

G.MAX_OTHERS = 24   -- other players remembered at a time (a match and a party, twice over)

-- o.name, or nil when o is nil or has no such property.
local function field(o, name)
	if o == nil or not o:has(name) then return nil end
	return o[name]
end

local function key(slot)
	return tostring(slot.o:ptr()) .. "." .. slot.prop
end

-- The game's UI data (party, match members, chat), or nil outside its HUD.
local function ui_data(pc)
	return field(field(field(pc, "myHUD"), "m_pMovie"), "m_UIDataManager")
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
	local dm = ui_data(pc)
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
	local dm = ui_data(pc)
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

-- The other people of the party and of the match, as { name, tag } (bots left out). Read only: their
-- names are never written into the game's data, which the game uses to invite, mute or report them.
function G.others(pc)
	local out = {}
	local function add(name, tag)
		if type(name) == "string" and #name >= Text.MIN_REAL then out[#out + 1] = { name = name, tag = tag } end
	end
	local dm = ui_data(pc)
	local party = field(field(dm, "m_Social"), "m_Party")
	if party then
		for _, p in party:items() do
			if p and not p.bIsSelf then add(p.m_sName) end
		end
	end
	local members = field(field(dm, "m_Match"), "MatchMembers")
	if members then
		for _, mm in members:items() do
			local pd = mm and mm.pPlayerData
			if pd and not pd.bIsSelf then add(mm.m_sName) end
		end
	end
	local own = field(pc, "PlayerReplicationInfo")
	local pris = field(field(field(pc, "WorldInfo"), "GRI"), "PRIArray")
	if own and pris then
		for _, pri in pris:items() do
			if pri and pri:ptr() ~= own:ptr() and not pri.bBot then add(pri.PlayerName, field(pri, "r_ClanTag")) end
		end
	end
	return out
end

-- Give each new player of `list` (G.others) a made-up name, the same one all session. S.others holds
-- the latest players { name, tag, alias }; memory only. true when something changed.
function G.learn_others(list, S, nick)
	local changed = false
	for _, p in ipairs(list) do
		local known
		for _, o in ipairs(S.others) do
			if o.name == p.name then known = o end
		end
		if known then
			if p.tag and p.tag ~= "" and p.tag ~= known.tag then known.tag, changed = p.tag, true end
		elseif not listed(S.names, p.name) and not Text.same(p.name, nick) then
			local alias = S.aliases[p.name] or Alias.new(function(name)
				if Text.same(name, nick) or listed(S.names, name) then return true end
				for _, other in ipairs(list) do
					if Text.same(other.name, name) then return true end
				end
				for _, used in pairs(S.aliases) do
					if Text.same(used, name) then return true end
				end
				return false
			end)
			S.aliases[p.name] = alias
			if #S.others >= G.MAX_OTHERS then table.remove(S.others, 1) end
			S.others[#S.others + 1] = { name = p.name, tag = p.tag, alias = alias }
			changed = true
		end
	end
	return changed
end

-- The real name behind a made-up one, or the text itself.
function G.real_name(name, S)
	for _, o in ipairs(S.others) do
		if Text.same(o.alias, name) then return o.name end
	end
	return name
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

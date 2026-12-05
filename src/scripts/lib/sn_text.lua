-- Stream Nickname: the nickname rules and the text mask. Pure Lua, no game and no Tempest call.
--
-- mask(s, m) swaps every whole-word occurrence of the account name for the nickname:
--   - case-insensitive (a screen that upper-cases the name before showing it is masked too);
--   - whole word only: the name is not replaced inside a longer word ("Bob" stays in "Bobby" and in
--     "xBob"), so other players whose names merely contain the account name keep their names.
--     Letters outside ASCII count as word characters for the same reason;
--   - a clan tag written right before the name ("[TAG] Bob", "[tag]Bob") goes with it: the tag
--     would link the screen back to the account as well;
--   - text that already holds the nickname is left alone where the nickname is, so a nickname that
--     contains the account name ("Bob TV") is never masked twice ("Bob TV TV").

local T = {}

T.MAX_CHARS = 20   -- nickname length, in characters (UTF-8 code points)
T.MIN_REAL = 2     -- shorter account names are never searched in text: too many false hits

local function utf8_ok(s)
	local i, n = 1, #s
	while i <= n do
		local b = s:byte(i)
		local extra = b < 0x80 and 0 or (b >= 0xC2 and b <= 0xDF) and 1 or (b >= 0xE0 and b <= 0xEF) and 2
			or (b >= 0xF0 and b <= 0xF4) and 3 or nil
		if not extra then return false end
		for k = 1, extra do
			local c = s:byte(i + k)
			if not c or c < 0x80 or c > 0xBF then return false end
		end
		i = i + extra + 1
	end
	return true
end

function T.chars(s)
	local _, n = s:gsub("[^\128-\191]", "")
	return n
end

function T.trim(s)
	local out = tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")
	return out
end

-- The nickname as it will be shown, or nil and why ("empty", "chars", "long"). Markup characters
-- are refused: the nickname is written into the game's HTML text fields as it is.
function T.validate(s)
	s = T.trim(s)
	if s == "" then return nil, "empty" end
	if s:find("[%c<>&\"'\\%%]") or not utf8_ok(s) then return nil, "chars" end
	if T.chars(s) > T.MAX_CHARS then return nil, "long" end
	return s
end

-- Same text, ASCII case ignored (string.lower only changes ASCII bytes).
function T.same(a, b)
	return type(a) == "string" and type(b) == "string" and a:lower() == b:lower()
end

-- A Lua pattern matching `s` literally, ASCII letters in either case: "a.b" -> "[aA]%.[bB]".
function T.ci_pattern(s)
	local escaped = s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
	local out = escaped:gsub("%a", function(c)
		return "[" .. c:lower() .. c:upper() .. "]"
	end)
	return out
end

local function wordy(s, i)
	local b = s:byte(i)
	if not b then return false end
	return b >= 0x80 or b == 0x5F or (b >= 0x30 and b <= 0x39) or (b >= 0x41 and b <= 0x5A) or (b >= 0x61 and b <= 0x7A)
end

local function overlaps(ranges, a, b)
	for _, r in ipairs(ranges) do
		if a <= r[2] and b >= r[1] then return true end
	end
	return false
end

-- What mask() needs, built once per change: nil when there is nothing to mask.
--   names: the account names seen this session; nick: the nickname; tag: the clan tag or nil.
function T.context(names, nick, tag)
	if type(nick) ~= "string" or nick == "" then return nil end
	local list = {}
	for _, name in ipairs(names or {}) do
		if type(name) == "string" and #name >= T.MIN_REAL and not T.same(name, nick) then
			list[#list + 1] = name
		end
	end
	if #list == 0 then return nil end
	table.sort(list, function(a, b) return #a > #b end)   -- longest first: "BobTV" before "Bob"
	local pats = {}
	for i, name in ipairs(list) do pats[i] = T.ci_pattern(name) end
	return {
		pats = pats,
		nick = nick,
		nick_pat = T.ci_pattern(nick),
		tag_pat = type(tag) == "string" and tag ~= "" and ("%[" .. T.ci_pattern(tag) .. "%]%s*$") or nil,
	}
end

-- s with the account name(s) swapped for the nickname; the second result says whether it changed.
function T.mask(s, m)
	if type(s) ~= "string" or not m then return s, false end
	local first
	for _, p in ipairs(m.pats) do
		if s:find(p) then
			first = true
			break
		end
	end
	if not first then return s, false end

	local keep, pos = {}, 1
	while true do
		local a, b = s:find(m.nick_pat, pos)
		if not a then break end
		keep[#keep + 1] = { a, b }
		pos = b + 1
	end

	local hits = {}
	for _, p in ipairs(m.pats) do
		pos = 1
		while true do
			local a, b = s:find(p, pos)
			if not a then break end
			if not wordy(s, a - 1) and not wordy(s, b + 1) and not overlaps(keep, a, b) and not overlaps(hits, a, b) then
				local from = a
				if m.tag_pat and a > 1 then
					from = s:sub(1, a - 1):find(m.tag_pat) or a
				end
				hits[#hits + 1] = { from, b }
			end
			pos = b + 1
		end
	end
	if #hits == 0 then return s, false end

	table.sort(hits, function(x, y) return x[1] < y[1] end)
	local out, last = {}, 1
	for _, h in ipairs(hits) do
		out[#out + 1] = s:sub(last, h[1] - 1)
		out[#out + 1] = m.nick
		last = h[2] + 1
	end
	out[#out + 1] = s:sub(last)
	return table.concat(out), true
end

return T

-- Stream Nickname: the match ID on its way to the screen. No game call; the label comes from the
-- game's localization through Tempest's lang API (M.setup, once at load).
--
-- The scoreboard (Tab) shows the game's PALADINS_MATCH_ID message ("Match ID: %d" in English),
-- formatted by the game's script before it reaches Scaleform. Match-history sites list every player
-- of a match from that number. mask() replaces the digits after the label with asterisks of the same
-- length. A fake number is never shown: it could be the ID of a real match of other players.
--
-- A number seen after the label is remembered for the session (memory only, never written to the
-- settings file or the log), so the same number shown alone on another screen is hidden too (by the
-- event hooks; the native hooks skip texts shorter than a label and MIN_DIGITS digits, see main.lua).

local M = {}

M.KEY = "PALADINS_MATCH_ID"
M.FALLBACK = "Match ID:"   -- only when the game's localization gives no usable message
M.MIN_DIGITS = 6           -- shorter numbers are never remembered (scores, gold, levels...)
M.MAX_SEEN = 20
M.MIN_ALONE = 9            -- the match history shows the ID alone in its cell: a bare number this long is one

M.labels = { M.FALLBACK:lower() }

-- "Match ID: %d" -> "match id:" (the text before %d, without trailing spaces), or nil.
function M.label(message)
	if type(message) ~= "string" then return nil end
	local label = message:match("^(.-)%%d")
	if not label then return nil end
	while true do
		if label:sub(-2) == "\194\160" then
			label = label:sub(1, -3)
		elseif label:find("%s$") then
			label = label:sub(1, -2)
		else
			break
		end
	end
	if label == "" then return nil end
	return label:lower()
end

-- Reads the label from the game's localization: `find` is lang.find, `codes` the languages to read,
-- the game's own first (the engine's, as "FRA": Tempest's default is the -language= argument, often
-- absent), then "INT" (the client falls back to English). Returns "lang" or "fallback".
function M.setup(find, codes)
	local labels, have = {}, {}
	for _, code in ipairs(codes) do
		local row = find("NAME", M.KEY, code)
		local label = row and M.label(row.MESSAGE)
		if label and not have[label] then
			labels[#labels + 1], have[label] = label, true
		end
	end
	if #labels == 0 then
		M.labels = { M.FALLBACK:lower() }
		return "fallback"
	end
	M.labels = labels
	return "lang"
end

-- Index of the first byte after the spaces (and no-break spaces, UTF-8 C2 A0) that start at i.
local function skip_spaces(s, i)
	while true do
		if s:find("^[ \t]", i) then
			i = i + 1
		elseif s:sub(i, i + 1) == "\194\160" then
			i = i + 2
		else
			return i
		end
	end
end

local function remember(seen, digits)
	if not seen or #digits < M.MIN_DIGITS then return end
	for _, d in ipairs(seen) do
		if d == digits then return end
	end
	if #seen >= M.MAX_SEEN then table.remove(seen, 1) end
	seen[#seen + 1] = digits
end

-- A text that is only a match ID (the match history) -> asterisks, or nil.
function M.alone(s)
	return #s >= M.MIN_ALONE and s:find("^%d+$") and string.rep("*", #s) or nil
end

-- s with the match ID hidden; the second result says whether it changed. `seen` (a list kept in
-- memory) learns the numbers found after the label and is searched for them on its own.
function M.mask(s, seen)
	if type(s) ~= "string" or not s:find("%d%d%d%d%d") then return s, false end
	local low = s:lower()
	local hits = {}
	for _, label in ipairs(M.labels) do
		local pos = 1
		while true do
			local _, e = low:find(label, pos, true)
			if not e then break end
			local a, b = s:find("^%d+", skip_spaces(s, e + 1))
			if a then
				hits[#hits + 1] = { a, b }
				remember(seen, s:sub(a, b))
			end
			pos = e + 1
		end
	end
	for _, id in ipairs(seen or {}) do
		local pos = 1
		while true do
			local a, b = s:find(id, pos, true)
			if not a then break end
			if not s:sub(a - 1, a - 1):find("%d") and not s:sub(b + 1, b + 1):find("%d") then
				hits[#hits + 1] = { a, b }
			end
			pos = b + 1
		end
	end
	if #hits == 0 then return s, false end

	table.sort(hits, function(x, y) return x[1] < y[1] end)
	local out, last = {}, 1
	for _, h in ipairs(hits) do
		if h[1] >= last then
			out[#out + 1] = s:sub(last, h[1] - 1)
			out[#out + 1] = string.rep("*", h[2] - h[1] + 1)
			last = h[2] + 1
		end
	end
	out[#out + 1] = s:sub(last)
	return table.concat(out), true
end

return M

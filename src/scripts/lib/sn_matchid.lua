-- Stream Nickname: the match ID on its way to the screen. Pure Lua, no game and no Tempest call.
--
-- The scoreboard (Tab) shows "Match ID: 1234567890" (the game's PALADINS_MATCH_ID text, formatted by
-- the game's script before it is handed to Scaleform). Public match-history sites take that number
-- and list every player of the match, so a viewer could find the account from it. mask() replaces
-- the digits after the label with asterisks of the same length. A fake number is never shown: it
-- could be the ID of a real match of other players.
--
-- A number seen after the label is remembered for the session (memory only, never written to the
-- settings file or the log), so the same number shown alone on another screen is hidden too.

local M = {}

M.MIN_DIGITS = 6   -- shorter numbers are never remembered (scores, gold, levels...)
M.MAX_SEEN = 20

-- The label in each of the game's languages (Lang_*.json, PALADINS_MATCH_ID, without "%d"), with
-- upper-case copies for the scripts lower() cannot fold. ASCII letters are compared case-insensitively.
M.LABELS = {
	"match id:", "match-id:", "id partie\194\160:", "id partie :", "id partie:", "id de partida:",
	"id da partida:", "identyfikator meczu:", "\232\169\166\229\144\136id:",          -- 試合ID:
	"id \208\188\208\176\209\130\209\135\208\176:", "id \208\156\208\144\208\162\208\167\208\144:",   -- ID матча / МАТЧА
	"kar\197\159\196\177la\197\159ma kimli\196\159i:",                                   -- Karşılaşma Kimliği:
	"kar\197\158ila\197\158ma k\196\176ml\196\176\196\158\196\176:",                    -- KARŞILAŞMA KİMLİĞİ:
}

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

local function hidden(digits)
	return string.rep("*", #digits)
end

local function remember(seen, digits)
	if not seen or #digits < M.MIN_DIGITS then return end
	for _, d in ipairs(seen) do
		if d == digits then return end
	end
	if #seen >= M.MAX_SEEN then table.remove(seen, 1) end
	seen[#seen + 1] = digits
end

-- s with the match ID hidden; the second result says whether it changed. `seen` (a list kept in
-- memory) learns the numbers found after the label and is searched for them on its own.
function M.mask(s, seen)
	if type(s) ~= "string" or not s:find("%d%d%d%d%d") then return s, false end
	local low = s:lower()
	local hits = {}
	for _, label in ipairs(M.LABELS) do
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
			out[#out + 1] = hidden(s:sub(h[1], h[2]))
			last = h[2] + 1
		end
	end
	out[#out + 1] = s:sub(last)
	return table.concat(out), true
end

return M

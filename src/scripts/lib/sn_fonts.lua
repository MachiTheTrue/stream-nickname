-- Stream Nickname: the windows' fonts, so the Russian, Chinese, Japanese and Korean texts are drawn
-- (ImGui's default font has Latin-1 only). Windows' own TTFs through ui.add_font; no font is shipped.
--
-- One set per script: "latin" (Segoe UI: Latin, Greek, Cyrillic, punctuation) or "zh" / "ja" / "ko"
-- (the same, with the Windows font of that language merged in). From a CJK font only the glyphs
-- really shown are taken: that language's texts, plus the CJK languages' own names (language list).
-- Each set has a regular and a bold font.
--
-- ui.add_font runs from tempest.queue once the UI is up (ui.ready()), outside a frame being built,
-- and a font is usable from the next frame. Until then, and when a font file is missing (ui.add_font
-- returns nil), the default font is used. Sets live in `shared`, so a hot reload reuses them instead
-- of growing the font atlas; a queued load that never ran is queued again (at most TRIES times).

local F = {}

F.SIZE = 16
F.TRIES = 3
F.RETRY = 3   -- seconds before a queued load that never ran is queued again
local DIR = "C:\\Windows\\Fonts\\"   -- a missing file: ui.add_font returns nil, the default font stays
local BASE = { "segoeui.ttf", "segoeuib.ttf" }   -- regular, bold
local CJK = { zh = { "msyh.ttc", "msyhbd.ttc" }, ja = { "YuGothM.ttc", "YuGothB.ttc" },
	ko = { "malgun.ttf", "malgunbd.ttf" } }
local CJK_ORDER = { "zh", "ja", "ko" }
F.BASE_RANGES = { 0x0020, 0x024F, 0x0370, 0x03FF, 0x0400, 0x052F, 0x2000, 0x206F, 0 }

-- Code points >= U+2E80 (CJK, kana, Hangul, full-width forms) of a UTF-8 string, added to `out`.
local function cjk_points(s, out)
	local i = 1
	while i <= #s do
		local c = s:byte(i)
		local len = c >= 0xF0 and 4 or c >= 0xE0 and 3 or c >= 0xC0 and 2 or 1
		if len > 1 then
			local cp = c % (2 ^ (7 - len))
			for k = 1, len - 1 do cp = cp * 64 + (s:byte(i + k) or 0) % 64 end
			if cp >= 0x2E80 then out[cp] = true end
		end
		i = i + len
	end
	return out
end

-- A set of code points -> ImGui glyph ranges { a, b, a2, b2, ..., 0 }, neighbours merged.
local function to_ranges(points)
	local list = {}
	for cp in pairs(points) do list[#list + 1] = cp end
	table.sort(list)
	local r = {}
	for _, cp in ipairs(list) do
		if #r > 0 and r[#r] == cp - 1 then r[#r] = cp else r[#r + 1] = cp; r[#r + 1] = cp end
	end
	r[#r + 1] = 0
	return r
end

-- The glyphs a set takes from the font of CJK language `lg`.
function F.glyphs(L, group, lg)
	local points = cjk_points(L.native(lg), {})
	if lg == group then
		for _, s in pairs(L.strings(lg)) do cjk_points(s, points) end
	end
	return to_ranges(points)
end

-- The set a language is drawn with.
function F.group(lang)
	return CJK[lang] and lang or "latin"
end

-- Adds the regular and bold fonts of `set` (from tempest.queue). A CJK font is merged into the base
-- font added just before it, so the order matters; nothing is merged into a missing base font.
local function add_set(set, L)
	if set.state ~= "queued" then return end
	set.state = "loading"
	local order = { CJK[set.group] and set.group or nil }   -- the set's own language first
	for _, lg in ipairs(CJK_ORDER) do
		if lg ~= set.group then order[#order + 1] = lg end
	end
	for i, kind in ipairs({ "regular", "bold" }) do
		local font = ui.add_font(DIR .. BASE[i], F.SIZE, { ranges = F.BASE_RANGES })
		if font then
			for _, lg in ipairs(order) do
				ui.add_font(DIR .. CJK[lg][i], F.SIZE, { merge = true, ranges = F.glyphs(L, set.group, lg) })
			end
		end
		set[kind] = font
	end
	set.state = "loaded"
end

-- Every frame a window is open: moves the set of `lang` through pending -> queued -> loaded -> ready.
-- `store` is a table kept in `shared`; `now` is os.clock().
function F.tick(store, lang, L, now)
	local group = F.group(lang)
	local set = store[group] or { group = group, state = "pending", tries = 0 }
	store[group] = set
	local stale = set.state == "queued" and now - set.queued_at > F.RETRY
	if (set.state == "pending" and ui.ready()) or (stale and set.tries < F.TRIES) then
		set.state, set.queued_at, set.tries = "queued", now, set.tries + 1
		tempest.queue(function() add_set(set, L) end)
	elseif stale then
		set.state = "failed"
	elseif set.state == "loaded" then
		set.state = "ready"
	end
	return set
end

-- Runs fn with the regular or bold font of `set` (the default font until it is ready).
function F.with(set, kind, fn)
	local font = set and set.state == "ready" and set[kind]
	if font then
		ui.with_font(font, fn)
	else
		fn()
	end
end

return F

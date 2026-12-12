-- Stream Nickname: made-up player names, shown instead of the other players' names. Pure Lua.
--
-- They must pass for real accounts, so they mix the usual shapes: an invented word ("Velkaro"), two
-- words ("QuietHeron", "quiet_heron"), a word and a number ("heron27"). The words are this file's
-- own: no name of a player, a champion or a bot is used.

local A = {}

local FIRST = { "Quiet", "Lazy", "Lucky", "Rusty", "Frosty", "Sleepy", "Velvet", "Crimson", "Hollow", "Salty",
	"Misty", "Silent", "Golden", "Wild", "Tiny", "Cosmic", "Dusty", "Amber", "Clever", "Stormy", "Mellow",
	"Copper", "Northern", "Lunar" }
local LAST = { "Heron", "Otter", "Badger", "Maple", "Comet", "Walrus", "Pickle", "Lantern", "Sparrow", "Biscuit",
	"Falcon", "Cactus", "Moose", "Pepper", "Nomad", "Waffle", "Beetle", "Harbor", "Magpie", "Noodle", "Tundra",
	"Willow", "Panda", "Cricket" }
local START = { "Vel", "Tor", "Kay", "Mir", "Zan", "Dro", "Lun", "Bre", "Sol", "Nix", "Fen", "Ald", "Tav", "Ori",
	"Jor", "Hal" }
local MIDDLE = { "ka", "ri", "do", "ne", "mi", "lo", "va", "se", "ta", "ze" }
local ENDING = { "ro", "n", "x", "ra", "th", "s", "lo", "ko", "rin", "dor", "na", "ky" }
local NUMBERS = { 7, 12, 17, 21, 23, 27, 31, 34, 42, 47, 53, 56, 64, 72, 76, 81, 92, 95, 99, 404 }

local function pick(list)
	return list[math.random(#list)]
end

local function invented()
	return pick(START) .. pick(MIDDLE) .. pick(ENDING)
end

local SHAPES = {
	invented,
	invented,
	function() return invented() .. pick(NUMBERS) end,
	function() return pick(FIRST) .. pick(LAST) end,
	function() return pick(FIRST):lower() .. "_" .. pick(LAST):lower() end,
	function() return pick(LAST):lower() .. pick(NUMBERS) end,
	function() return pick(LAST) .. pick(NUMBERS) end,
}

-- A made-up name that `taken(name)` does not refuse.
function A.new(taken)
	local name
	repeat name = pick(SHAPES)() until not taken(name)
	return name
end

return A

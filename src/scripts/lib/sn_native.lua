-- Stream Nickname: screen text pushed by the game's native (C++) code (Win64 client, local only).
--
-- Menus, party, champion select, the HUD chat and the 5v5 loading screen card get their names from
-- C++ code that never goes through a script, so the event hooks (lib/sn_hooks.lua) cannot see them.
-- All of that text reaches Scaleform through three engine functions; this file detours them
-- (memory.hook) and, before the call goes on, rewrites a text argument that holds a masked name,
-- through the engine's own FString assignment (the new text is allocated by the game's allocator,
-- which frees it later). Other players' names are left alone (the same mask as everywhere else).
--
-- Win64 client 8.1.5839.0 (Binaries\Win64\Paladins.exe):
--   SET_TEXT       RVA 0xc342a0   UGFxObject::SetText(this, const FString& text, ctx)
--   SET_STRING     RVA 0xc340f0   UGFxObject::SetString(this, const FString& member, const FString& s, ctx)
--   INVOKE         RVA 0x16ddd80  this, const FString* method, const TArray<ASValue>* args
--                                 (the transition movie's invoke: the 5v5 loading screen card)
--   FSTRING_ASSIGN RVA 0x28e860   FString& FString::operator=(const FString&)
--   ASValue: 0x20 bytes; Type byte at +0 (4 = string), FString at +0x10 (Data, Num, Max)
-- Every signature must match exactly once, or no hook is installed (logged, the rest of the mod runs).
--
-- Cost: every call of a hooked function is a round trip through Lua, and in a match the HUD calls
-- them often. So only the functions the screen needs are hooked (N.want: main.lua drops INVOKE, the
-- loading card, once the match has started), a call returns at once while there is nothing to mask
-- (N.tune), and a text too short to hold what is masked is skipped before its characters are read.

local N = {}

N.SIGS = {
	SET_TEXT = "40 57 48 81 EC 10 01 00 00 48 C7 44 24 60 FE FF FF FF 48 89 9C 24 30 01 00 00 "
		.. "48 8B 05 ? ? ? ? 48 33 C4 48 89 84 24 00 01 00 00 48 8B DA 48 8B F9 8B 81 80 00 00 00 25 8F 00 00 00 3C 0A",
	SET_STRING = "40 55 53 56 57 41 56 48 8D 6C 24 D0 48 81 EC 30 01 00 00 48 C7 45 80 FE FF FF FF "
		.. "48 8B 05 ? ? ? ? 48 33 C4 48 89 45 20 49 8B C0 48 8B FA 48 8B F1 45 33 F6 4C 89 74 24 30 48 8D 4C 24 38",
	INVOKE = "48 8B C4 55 57 41 54 41 56 41 57 48 8B EC 48 81 EC 80 00 00 00 48 C7 45 A0 FE FF FF FF "
		.. "48 89 58 10 48 89 70 18 4D 8B F8 4C 8B E2 4C 8B F1 48 8B 01 FF 50 10 85 C0 0F 84",
	FSTRING_ASSIGN = "48 89 5C 24 08 57 48 83 EC 20 48 8B FA 48 8B D9 48 3B CA 74 ? 8B 52 08 89 51 0C 89 51 08",
}
N.ARG_SIZE = 0x20
N.ARG_STRING = 4
N.ARG_TEXT = 0x10
N.MAX_ARGS = 32
N.MAX_CHARS = 1024

-- FString at `addr` (Data, Num with the NUL, Max) -> text, or nil. A text shorter than `min`
-- characters (it cannot hold a masked name or a match ID) is never read.
local function fstring(addr, min)
	if not memory.readable(addr, 16) then return nil end
	local num = memory.read_i32(addr + 8)
	if num < 2 or num > N.MAX_CHARS or num - 1 < (min or 1) then return nil end
	local data = memory.read_ptr(addr)
	if data == 0 or not memory.readable(data, num * 2) then return nil end
	-- the text ends at its NUL; num * 2 covers `max` read as characters or as bytes
	return memory.read_wstr(data, num * 2)
end
N.fstring = fstring

-- UTF-16 code units of a UTF-8 string.
local function units(s)
	local n = 0
	for i = 1, #s do
		local b = s:byte(i)
		if b < 0x80 or b >= 0xC0 then n = n + 1 end
		if b >= 0xF0 then n = n + 1 end
	end
	return n
end
N.units = units

-- dst (an FString) = s, through the engine's assignment: a temporary FString in our own buffers is
-- copied by the game, then our buffers are released, also when the call raises.
local function assign(fn, dst, s)
	local n = units(s) + 1
	local buf, tmp = memory.alloc(n * 2 + 2), memory.alloc(16)
	memory.write_wstr(buf, s)
	memory.write_u64(tmp, buf)
	memory.write_i32(tmp + 8, n)
	memory.write_i32(tmp + 12, n)
	local ok, err = pcall(memory.call, fn, dst, tmp)
	memory.free(tmp)
	memory.free(buf)
	if not ok then error(err, 0) end
end

-- The string arguments of an invoke call (at most MAX_ARGS are looked at).
local function invoke_texts(args)
	local out = {}
	if not memory.readable(args, 16) then return out end
	local data, num = memory.read_ptr(args), memory.read_i32(args + 8)
	if data == 0 or num < 1 then return out end
	for i = 0, math.min(num, N.MAX_ARGS) - 1 do
		local arg = data + i * N.ARG_SIZE
		if memory.readable(arg, N.ARG_SIZE) and memory.read_u8(arg) == N.ARG_STRING then
			out[#out + 1] = arg + N.ARG_TEXT
		end
	end
	return out
end

-- Each hooked function: its argument count. SET_TEXT and SET_STRING set the text of one GFx object
-- (`this`): when that text held the match ID, st.on_id learns which object shows it.
N.TARGETS = {
	SET_TEXT = { args = 2 },
	SET_STRING = { args = 3 },
	INVOKE = { args = 3 },
}

-- The FString at `addr` masked in place. Returns the original and the masked text, and the match ID
-- flag, when it changed.
local function rewrite_at(st, mask, addr)
	local text = fstring(addr, st.min_units)
	if not text then return nil end
	local masked, changed, id = mask(text)
	if not changed then return nil end
	assign(st.fn.FSTRING_ASSIGN, addr, masked)
	st.rewritten = st.rewritten + 1
	return text, masked, id
end

-- One call of a hooked function: rewrites each text that holds something masked. Returns a label
-- for the log when a text was rewritten (for an invoke, the ActionScript method; never a player name).
function N.rewrite(st, target, mask, this, a, b)
	if target == "INVOKE" then
		local hit = false
		for _, addr in ipairs(invoke_texts(b)) do
			if rewrite_at(st, mask, addr) then hit = true end
		end
		return hit and (fstring(a) or "invoke") or nil
	end
	local raw, masked, id = rewrite_at(st, mask, target == "SET_TEXT" and a or b)
	if not raw then return nil end
	if id and st.on_id then st.on_id(this, target == "SET_STRING" and fstring(a) or nil, raw, masked) end
	return target == "SET_TEXT" and "SetText" or "SetString"
end

-- true when the call has nothing worth reading: nothing to mask, or (SetText / SetString) a text
-- shorter than st.min_units. Checked before anything else, as the hook runs thousands of times a
-- second with the scoreboard open.
local function skip(st, target, a, b)
	if st.min_units == math.huge then return true end
	if target == "INVOKE" then return false end
	local text = target == "SET_TEXT" and a or b
	return not memory.readable(text, 16) or memory.read_i32(text + 8) - 1 < st.min_units
end

local function install(st, target)
	local mask, log = st.mask, st.log
	local ok, id = pcall(memory.hook, st.fn[target], function(_, this, a, b)
		if skip(st, target, a, b) then return end
		local done, r = pcall(N.rewrite, st, target, mask, this, a, b)
		if not done then
			st.errors = st.errors + 1
			if st.errors == 1 then log("native text: %s", tostring(r)) end
		elseif r and not st.seen[r] then
			st.seen[r] = true   -- once per call kind, so a text redrawn every frame does not flood the log
			log("native text: name rewritten (%s)", r)
		end
	end, { args = N.TARGETS[target].args })
	if ok then st.ids[target] = id end
	return ok, id
end

-- Find the functions and hook the `targets` (a set of N.TARGETS names; nil: all). `mask(s)` ->
-- masked, changed, id; `log(fmt, ...)`; `on_id(this, member, raw, shown)` or nil. Returns the state
-- for want(), tune() and disable(), or nil and the reason (then nothing stays hooked).
function N.enable(mask, log, on_id, targets)
	if tempest.status().arch ~= "x64" then return nil, "Win64 client only" end
	local st = { fn = {}, ids = {}, seen = {}, rewritten = 0, errors = 0, min_units = math.huge,
		mask = mask, log = log, on_id = on_id }
	for name, sig in pairs(N.SIGS) do
		local hits = memory.scan(sig, 2)
		if #hits ~= 1 then return nil, string.format("signature %s matched %d times", name, #hits) end
		st.fn[name] = hits[1]
	end
	local ok, why = N.want(st, targets)
	if not ok then
		N.disable(st)
		return nil, why
	end
	return st
end

-- Hook the `targets` (nil: all) and unhook the others. A hook Tempest refuses: nil and the reason.
function N.want(st, targets)
	for target in pairs(N.TARGETS) do
		local on = targets == nil or targets[target] == true
		if on and not st.ids[target] then
			local ok, why = install(st, target)
			if not ok then return nil, string.format("hook %s refused (%s)", target, tostring(why)) end
		elseif not on and st.ids[target] then
			memory.unhook(st.ids[target])
			st.ids[target] = nil
		end
	end
	return true
end

-- The shortest text worth reading, in characters: math.huge while there is nothing to mask.
function N.tune(st, min_units)
	if st then st.min_units = min_units end
end

-- Remove the hooks of `st` that are still installed (a hot reload may already have removed them): only
-- an id Tempest lists on that hook's own address is removed.
function N.disable(st)
	if not (st and st.ids) then return end
	for _, h in ipairs(memory.hooks()) do
		for target, id in pairs(st.ids) do
			if h.id == id and h.addr == st.fn[target] then memory.unhook(id) end
		end
	end
	st.ids = nil
end

return N

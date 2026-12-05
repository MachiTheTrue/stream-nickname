-- Stream Nickname: the shortcut that opens the window, and changing it from the settings window.
--
-- A shortcut is Ctrl and / or Alt (Shift optional) + one key of the list below, written the way
-- tempest.on_key reads it ("Ctrl+Shift+N"). Ctrl or Alt is required, so typing in the chat never
-- opens the window. Shortcuts that other tools already use are refused (K.RESERVED).
-- While a new shortcut is being typed, the window listens to ImGui's key state (ui.key_pressed).

local K = {}

K.DEFAULT = "Ctrl+Shift+N"

-- Keys that can be used: { ImGui name (ui.Key), Tempest name }.
K.KEYS = {}
for c = 65, 90 do K.KEYS[#K.KEYS + 1] = { string.char(c), string.char(c) } end
for i = 0, 9 do K.KEYS[#K.KEYS + 1] = { tostring(i), tostring(i) } end
for i = 1, 12 do K.KEYS[#K.KEYS + 1] = { "F" .. i, "F" .. i } end

-- Shortcuts already taken: Windows, Tempest's profiler, the author's other mod (its default keys)
-- and the dev probe.
K.RESERVED = {
	["Alt+F4"] = "Windows",
	["Ctrl+Shift+P"] = "Tempest (tempest_perf)",
	["Ctrl+J"] = "Counter & Shop Helper", ["Ctrl+H"] = "Counter & Shop Helper",
	["Ctrl+O"] = "Counter & Shop Helper", ["Ctrl+L"] = "Counter & Shop Helper",
	["Ctrl+K"] = "Counter & Shop Helper",
	["Ctrl+Shift+F12"] = "Stream Nickname Probe",
}

local NAMES = {}
for _, k in ipairs(K.KEYS) do NAMES[k[2]] = true end

-- The spec of a key with its modifiers, always in the same order: "Ctrl+Shift+Alt+N".
local function make(ctrl, shift, alt, key)
	return (ctrl and "Ctrl+" or "") .. (shift and "Shift+" or "") .. (alt and "Alt+" or "") .. key
end

-- "Ctrl+Shift+N" -> nil when usable, else why: "format", "modifier" or "reserved" (and by whom).
function K.check(spec)
	if type(spec) ~= "string" then return "format" end
	local mods, key = {}, nil
	for part in spec:gmatch("[^+]+") do
		if key then mods[key] = true end
		key = part
	end
	if not key or not NAMES[key] or make(mods.Ctrl, mods.Shift, mods.Alt, key) ~= spec then return "format" end
	if not (mods.Ctrl or mods.Alt) then return "modifier" end
	if K.RESERVED[spec] then return "reserved", K.RESERVED[spec] end
	return nil
end

local function down(name)
	return ui.key_down(ui.Key[name])
end

local function pressed(name)
	return ui.key_pressed(ui.Key[name], false)
end

-- One frame of typing a new shortcut: "cancel" (Escape), or the spec typed, or nil (nothing yet).
function K.poll()
	if pressed("Escape") then return "cancel" end
	for _, k in ipairs(K.KEYS) do
		if pressed(k[1]) then
			return make(down("LeftCtrl") or down("RightCtrl"), down("LeftShift") or down("RightShift"),
				down("LeftAlt") or down("RightAlt"), k[2])
		end
	end
	return nil
end

return K

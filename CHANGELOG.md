# Changelog — Stream Nickname

Target game build: **8.1.5839.0** (Wekono's Wake Hotfix 1). Author: **Machi Konno** (Discord: **machi.konno**).

One `## X.Y.Z — YYYY-MM-DD` section per version, newest first. Versions follow Semantic Versioning (`MAJOR.MINOR.PATCH`); `src/manifest.toml` is the reference and `check-version.ps1` checks that every file says the same.

## 0.6.0 — 2026-12-16
Choose the names of your party members (player suggestion).

- **Names for your party:** four boxes in the settings, one per place in the party (without you). The member in that place is shown under the name you typed. Works with or without the other options; a chosen name goes before a made-up one. An empty box keeps the real username.
- **Settings window in three tabs:** your nickname, your party's names, settings (language, shortcut, status). The window was too long for one page; its height follows the tab.
- **Local only:** each player chooses names in their own copy of the mod; nothing is sent to the other players.
- **Privacy:** the settings file holds the chosen names and their places, never the members' real usernames, and the window does not show those either.
- **In a match:** the places read before the match are kept, because the match may not list the party.
- **Limits:** a name already on screen changes when the game writes it again; a member whose real username is an ordinary word also changes that word; do not give a member the real username of another one.
- **Cost:** nothing is read or hooked for it while the boxes are empty.
- **Checked in game** with a party of two and a match against bots: champion select, name above the character, chat, voice chat, scoreboard and kill feed. Measured cost: 0.04 to 0.16 ms per frame (1% at most). Not checked: the order of the places with three players or more.
- **Tests:** 3412 checks.

## 0.5.1 — 2026-12-12
Match history and friends list.

- **Match history:** *Hide the match ID* also hides the IDs of the profile's history. They are shown alone in their cell, without a label: before a match, a text that is only a number of 9 digits or more is shown as asterisks. A change of the option shows when the page is opened again.
- **Friends:** *Disguise other players' names* also covers the friends list, blocked players and the texts that name them (an invitation), and the players of a past match opened in the history. The lists are read every 5 seconds, in the menus only; names are looked up by whole word and same letter case, so the cost does not grow with the number of friends.
- **Cost:** the native text hook reads a text's length once instead of twice. Measured in the main menu with every option on: 0.10 -> 0.09 ms per frame (0.5%), every text from the cache. In a match with *Disguise other players' names* off (the default), the length guard is the one of 0.4.4.
- **Log:** `home screen card: n name field(s)` when the nickname is applied (no name in it).
- **Tests:** 3186 checks.

## 0.5.0 — 2026-12-12
New option: disguise the other players' names (player suggestion).

- **Disguise other players' names** (off by default): everyone else in the match and the party is shown under a made-up player name (`Zanrith`, `clever_pepper`, `Sparrow42`), so viewers cannot look them up. A player keeps the same made-up name until the game is closed; their clan tag is hidden with the name. Bots keep theirs. Works with or without the own-name masking.
- **Display only:** only text on its way to the screen changes. The game's own data about the other players is never written, because the game uses it to invite, mute or report; the mute action gets the real name back.
- **Champion select:** a player's name is written once, as soon as it arrives, so the party and match lists are read at that moment (new texts only, before the match), then 4 times a second.
- **Cost:** nothing is read or hooked for it while the option is off. With it on, the native `SetText` guard drops to the shortest name of the players.
- **Limits:** a name already on screen changes when the game writes it again; a player whose name is an ordinary word also changes that word; friends list, profiles and match history are not covered.
- **Tests:** 3164 checks.

## 0.4.5 — 2026-12-12
The home screen's player card follows the nickname at once (player report).

- **Home screen (bottom right):** after turning masking on or changing the nickname, the card kept the previous name until the party tab was opened. The game's C++ code writes the name on that card once, when the lobby opens, and only again when the party changes, so no hook saw it. The card's name fields are now rewritten when the account name is found, when a switch changes and when the nickname changes, and get the real name back when masking is turned off. They are reached through script properties (`UIProfileMini.m_PlayerName`) and are never polled.
- **Tests:** a card written before the nickname, nickname change, game copies off and on, masking off and on, no read between changes. **Tests:** 3024 checks.

## 0.4.4 — 2026-12-07
Cheaper native hook with the scoreboard open (Tab).

- **Length guard:** with Tab open the scoreboard sets every cell through `UGFxObject::SetText` each frame (about 7,600 calls a second, measured in 0.4.3). A text shorter than what can be masked is now skipped before it is read. For a name, that is the name's own length. For the match ID, it is the shortest label from the game's localization plus 6 digits (`Match ID: 123456` = 15 characters), instead of 6. Short cells (kills, damage, timers) are no longer read.
- **Earlier exit:** that length check now runs first in the hook, before the protected call and the rewrite. A skipped call costs two memory reads.
- The number of calls (`calls/s` in the profiler) is the game's own: it stays while the hook is installed. Removing the hook while Tab is open would show the match ID for a moment.
- **Tests:** short scoreboard cells are not read, a name as long as the guard and the match ID are still masked. **Tests:** 2956 checks.

## 0.4.3 — 2026-12-07
The match ID is hidden in every game language, and fewer native hooks in a match.

- **Match ID not hidden in a French (or other non-English) game:** since 0.4.1 the label was read with `lang.find` in Tempest's default language, which is the `-language=` start argument and otherwise English. A game in French showed `ID partie : 987654321`, which matched no label. The label is now read in the engine's language (`GetLanguage`, the same one the mod's windows use), then in English. In the game files, the C++ scoreboard formats `PALADINS_MATCH_ID` (message 804888) and sets it on its `MatchIDTF` text field through `UGFxObject::SetText`, which the native hook sees.
- **Fewer native hooks in a match:** with Tab open, the scoreboard sets its texts every frame (about 8,000 calls a second on each native hook in 0.4.2). In a match only the native `SetText` stays (the match ID). `SetString` and the loading-card invoke are only hooked in the menus, before the match, and only with name masking on. With *Hide the match ID* alone, `SetText` is the only native hook.
- **Tests:** a French game with every switch on from the menu, then a new match: the scoreboard's match ID is hidden, and only one native hook is left. French test rows repaired. **Tests:** 2942 checks.

## 0.4.2 — 2026-12-07
Fixes from the in-game profile of 0.4.1 (Tempest profiler, Ctrl+Shift+P) and the match ID switch bug.

- **Match ID bug:** turning the switches off and on during a match left the number visible, even after reopening Tab or Escape. The scoreboard is built by the game's C++ code, which sets the label at its own moments, not each time Tab opens it; once the option came back on, nothing wrote the label again. The hooks now remember which GFx object showed the match ID (memory only, at most 4 objects, forgotten on the next map); every switch change hides it again on that object at the next frame, turning the option off shows the number again, and while the option is on the object is checked 4 times a second (no per-frame work).
- **Match ID independent of name masking:** *Hide the match ID* works with *Mask my name on screen* off (before, it needed it on). With names off, only the GFx text hooks and the native SetText / SetString stay installed.
- **Only the hooks the screen needs:** the loading-card hook (native invoke, called very often by the HUD) is removed once the match has started (the controller has a pawn) and comes back on the next map.
- **Chat by event:** the chat copies are reread right after `AddChatMsg` / `AddLocalChatMsg`, with a safety pass every 2 s (before: every 0.25 s).
- **Native hooks:** a call returns before any work while there is nothing to mask; no table is built per call; the text length is read before its pointer.
- **Checks:** `check_lua.py` checks the poll rates (copies ≤ 4 a second, chat safety pass ≥ 1 s), the chat event, the loading-card hook scope, the match ID refresh, and that the scoreboard is never read from `frame()` itself. New tests reproduce the mid-match OFF → ON bug in both orders, the restore when the option is off, the 4 checks a second, a destroyed object, a new map. **Tests:** 2924 checks.

## 0.4.1 — 2026-12-07
Fixes from the Tempest review of 0.4.0: cost per frame and per text, the match ID label from the game.

- **Match ID label:** read from the game's localization with `lang.find("NAME", "PALADINS_MATCH_ID")` (the game's language, then English); the translations copied into the mod are gone. `Match ID:` is only a fallback when the localization gives no usable message.
- **Text hooks (SetText / SetString, event and native):** every result is cached (the interface sets the same texts again and again; the cache is cleared when the names, the nickname or an option change, and kept under 256 texts); the hooks return at once when there is nothing to mask; the native hooks skip a text too short to hold the account name or a match ID before reading it.
- **on_draw:** the pass over the game's copies of the name runs at most every 0.25 s instead of every frame (and at once after a change); nothing runs while masking is off.
- **Chat:** only the 10 newest lines of each channel are read; every line is read once only when masking starts or the name, the nickname or the copies option changes. The cost no longer grows with the chat.
- **Checks:** `check_lua.py` refuses copied game texts in `sn_matchid.lua` and checks the cache, the early return, the throttled pass, the chat tail and the native length filter. New tests: `lang.find` lookup and fallbacks, cache hits, passes per second, chat reads with 500 lines. **Tests:** 2001 checks.

## 0.4.0 — 2026-12-05
Match ID protection and a privacy-only license.

- **Match ID:** new option *Hide the match ID* (on by default, works while masking is on): the scoreboard's `Match ID: …` shows asterisks of the same length instead of the number, with the game's label in every language (`Lang_*.json`, `PALADINS_MATCH_ID`). A number seen after the label is remembered for the session (memory only) and hidden when shown alone. No fake ID is shown: an invented number could be a real match of other players. New `lib/sn_matchid.lua`; the setting is `match_id` in the settings file. Texts in the 8 languages.
- **License:** `LICENSE` (now also at the root of the repository) adds an acceptable-use clause to the MIT License: privacy and anonymity only; no cheating, hacks, bug exploits, ban or sanction evasion, harassment, impersonation or illegal use.
- **Tempest scan:** no more `uses load(` warnings: `Config.load` is now `Config.read`, the font loader is `add_set`, and a comment was reworded. `check_lua.py` now refuses `load(`, `loadstring` and `dofile`.
- **Tests:** 1574 checks.

## 0.3.3 — 2026-12-05
Ready for the Tempest review: 8 languages, a clearer window, a neutral description.

- **Languages:** English, Français, Deutsch, Italiano, Русский, 简体中文, 日本語, 한국어, and Auto (the game's language: the engine's `GetLanguage`, then `lang.language()`). A game language the mod does not have shows English.
- **Fonts:** new `lib/sn_fonts.lua` loads Windows' own fonts (Segoe UI; Microsoft YaHei, Yu Gothic or Malgun Gothic merged in, limited to the glyphs of the texts) from `tempest.queue` once the UI is up, so Cyrillic and CJK texts are drawn. A missing font file leaves the default font; no font is shipped.
- **Window:** the look of Counter & Shop Helper (palette, spacing, bold title, sections under headers, footer with the version and the author); status lines in green / amber / red; the language list shows each language in its own name.
- **Option renamed:** "Also mask menus, chat and the loading screen", with a note saying it rewrites the local copies of the name and drives the native hooks; turned off, the scoreboard and kill feed stay masked.
- **Texts:** the quick start and the README say that in-game friends, servers, replays and match history keep the account's real username ("real username", "vrai pseudo" in French, worded naturally in each language).
- **Settings section:** language, the shortcut that opens the window and the quick start, under one header. The shortcut can be changed (Change, then press the new keys; Escape cancels) and reset to `Ctrl+Shift+N`. It needs Ctrl or Alt, so typing in the chat never opens the window; shortcuts of Windows (`Alt+F4`), Tempest's profiler, Counter & Shop Helper's defaults and the dev probe are refused. Saved in the settings file (`hotkey`); an unusable value goes back to the default. New `lib/sn_keys.lua`.
- **Credits:** author and Discord (`machi.konno`) in the window footer, the README and the MIT license.
- `check_lua.py` checks the 8 languages (same keys and arguments, each script's characters only, no English left in a translation).
- Tests: 1510 checks (Settings section and shortcut change included).

## 0.3.2 — 2026-12-05
The menus, party, champion select, chat and loading screen show the nickname again, without any Scaleform path.

In game, 0.3.1 showed the real name in the main menu, party, champion select, the HUD chat, the kill feed and on the 5v5 card: the game's C++ code pushes those texts into Scaleform itself, before the mod has learnt the names, and never redraws them (the game copies were right, the screen was not). Removing `sn_screen.lua` had uncovered them.

- **Native text hooks (Win64):** `lib/sn_native.lua` now detours the three engine functions that carry that text to Scaleform: `UGFxObject::SetText` and `UGFxObject::SetString` (RVA `0xc342a0` / `0xc340f0` in 8.1.5839.0, the C++ side of the GFx natives, about 600 callers) and the transition movie's invoke (5v5 card). Before the call goes on, a text holding your account or Steam name is rewritten with the engine's own string copy. Each signature must match exactly once and every hook must be accepted, or none is installed (all or nothing, logged).
- **Invoke:** every string argument is looked at (at most 32), not only the name argument of three known methods; the log names the ActionScript method the first time a name is rewritten there (never the name).
- **Bounds:** at most 1024 characters read per text, at most 32 arguments per call; a text above the bound is left alone. The log says each kind of rewrite once, not every frame.
- **Status:** "Menus, chat and loading screen: active (n name(s) rewritten)" replaces the card line.
- **Steam name:** asked every second until found (then every 10 s), so fewer menus are written before the mod knows it. A text the game wrote before the names were known keeps the real name until the game writes it again.
- Tests: 407 checks.

## 0.3.1 — 2026-12-05
Clean-up for the Tempest review: no game data written in the code, the documented APIs called directly.

- **Removed `lib/sn_screen.lua`:** the mod no longer reads or writes Scaleform fields by hard-coded path (about 80 paths, 15 fixed chat lines, every frame). The menus, party, champion select and chat now get the nickname from the game's own copies of the name (reflection), the text hooks and the chat lines kept by the UI data. A menu already on screen when masking is turned on shows the nickname at its next refresh.
- **Removed** the match history records looked up by a guessed object name (`Transient.UIData_PlayerMatchRecord_0..9`): match history and profiles are not covered.
- **Language:** the engine's language first, then `lang.language()` when the engine gives none.
- **Code:** no defensive "does this object have `has`?" tests (every property walked is an object property), comments describe the code only.
- **Native hook:** the temporary buffers are released even when the engine's string copy raises; a hot reload removes the previous hook (only if `memory.hooks()` still lists it on the invoke address) before installing its own; the hook now follows the "Also rewrite the game's own copies of my name" setting.
- **Package:** README tells about the native hook (Win64 client only, signature for build 8.1.5839.0); original icon (`icon.png`, 512 × 512, drawn by `tests/make_icon.py`); MIT License.
- `check_lua.py` refuses Scaleform paths, objects found by name and defensive method tests.
- Tests: 392 checks.

## 0.3.0 — 2026-12-05
The loading screen card shows the nickname.

The 0.2.6 captures (2026-12-04 and 2026-12-05) settled it: the 5v5 card is in no scene of the HUD and its names come from no script property. The lobby HUD's native builder fills it from the match start packet, calling the transition movie's invoke method with `asc_SetFriend` / `asc_SetEnemy (nIndex, sName, …)`, then `asc_PlayerReady (sName)` as players load.

- **Native hook (Win64):** `lib/sn_native.lua` detours that invoke method (`memory.hook`, found by signature, RVA `0x16ddd80` in 8.1.5839.0) and, before the call goes on, rewrites the name argument when it holds your account or Steam name. The new text is written with the engine's own string copy (`FString::operator=`), so the game's allocator owns it. Other players' names and every other call are left alone. A signature that does not match exactly once leaves the card alone (Tempest log: `loading screen card: not available, …`); the Win32 client is not covered.
- **Status:** the settings window says whether the card hook is active and how many names it rewrote.
- **Removed:** the 0.2.3 to 0.2.6 searches for the card (HUD levels, `LoadScene` hook, likely scene names, scene table) and their `loading screen scene` log line.
- **Rule change:** raw memory is allowed in `lib/sn_native.lua` only (`check_lua.py`).
- Tests: 418 checks (fake address space for the hook).

## 0.2.6 — 2026-11-30
The loading screen card, found through the HUD's scene table.

The 0.2.5 capture showed every lobby scene unloaded and every match scene loaded on the way into a match, but no scene whose movie is a transition: the 5v5 card is a scene of the HUD movie opened earlier and only shown / hidden (`UIMoviePlayer.ShowTransitionScene`), so `LoadScene` never announced it to the mod.

- **Scene table:** every 2 seconds the mod goes through the HUD movie's scenes (`UIGameMoviePlayer.m_Scenes`) and the one holding a `TransitionScreen` is the loading screen card, whatever its name and even when it was opened before the mod. Its name fields (`Blue0..4.Name` / `Red0..4.Name`) are then rewritten every frame when they hold your name. Log: `loading screen scene: <name> (scene table)`.
- Tests: 404 checks.

## 0.2.5 — 2026-11-30
The 5v5 loading screen card.

0.2.4 masked every screen tested except the loading screen card. Its movie (`transition.transitionvs`, card fields `TransitionScreen.Blue0..4.Name` / `Red0..4.Name`, filled from the game's C++ code) was not on the HUD movie's levels tried in 0.2.3, and the dev probe's travel event never fired on the way into a match. In the last session the game drew frames before and after a 2.1 s pause while the map loaded, so the card can be rewritten while it is shown.

- **Loading screen scenes:** the game opens its screens with `LoadScene(sName, sPath, nDepth)`. The mod listens to it (`tempest.on("LoadScene")`) and keeps the name of every scene whose movie path is a transition; every frame, that scene's card fields (`SceneManagerInstance.<scene>.view.TransitionScreen.Blue0..4.Name` / `Red0..4.Name`) are rewritten when they hold your name. A few likely scene names are tried too, for a screen opened before the mod. Other players' names are left alone. Log: `loading screen scene: <name>`.
- Tests: 395 checks.

## 0.2.4 — 2026-11-30
Top left of champion select.

In champion select the real name was seen at the top left. The first blue slot (`TeamBlue.Player0`) holds only the name widget, already masked in the 0.2.2 capture; the same capture still showed the main menu card's `NameStandard.TF`, which stays on screen there and is masked since 0.2.3. The two titles of that area are rewritten too when they hold a masked name: the page header `UIHeader.view.UIHeader.Header.HeaderTitle.TF` and champion select's `Header.Title.TF`.

- Tests: 383 checks.

## 0.2.3 — 2026-11-30
The main menu card, for real.

The 0.2.2 capture found the field the main menu card actually shows for an account without VIP: `UIProfileMini…Player.NameVIP.NameStandard.TF`, inside the name widget, next to its four VIP layers. 0.2.2 targeted `Player.Name`, which the movie defines but the game does not fill.

- **Every name widget:** its `NameStandard.TF` field is rewritten with the four VIP layers (main menu, party, champion select, profile and match history).
- **5v5 loading screen, first try:** `TransitionScreen.Blue0..4.Name` / `Red0..4.Name` are looked for on the HUD movie's levels `_level0` to `_level5`; a path that does not exist costs one read. Where the game really loads that movie is being measured by the dev probe.
- Tests: 381 checks.

## 0.2.2 — 2026-11-30
The main menu name, champion select and match history.

The 0.2.1 capture showed every "VIP name" layer of the main menu card already holding the nickname while the card still showed the real name: an account without VIP sees a plain text field next to the VIP widget, `UIProfileMini.Player.Name`, which the probe's scan could not see (it has no script-side object). The movies' instance trees (`Scripts/swf_tree.py` on the exported `.gfx` files) list every text field by path.

- **Main menu:** the plain name field `UIProfileMini.view.UIProfileMini.Player.Name` is rewritten too.
- **Champion select:** `UIMatchLobby.view.UIMatchLobby.TeamBlue.Player0..4.NameVIP` and `TeamRed.Player0..4.NameVIP` (4 layers each); only your own name is ever changed, so a skin change that makes the game redraw your name is corrected at the next frame.
- **Party, friends, blocked:** the details panel of the selected player (`…Party|Friends|Blocked.Details.Name.TF`).
- **Match history:** `UIData_PlayerMatchRecord.sPlayer`. No declared property leads to the records, so they are looked up by name (`Transient.UIData_PlayerMatchRecord_0` to `_9`, `tempest.find_object`) every 2 seconds; restored when masking is turned off.
- Not covered yet: the 5v5 loading screen (`TransitionScreen.Blue0..4.Name`), a separate movie; the dev probe's *Find movies* button locates it.
- Tests: 377 checks.

## 0.2.1 — 2026-11-30
Screens the game draws by itself now follow too.

The 0.2.0 test in game (dev probe capture of 2026-11-30, with a screen-by-screen checklist) showed the game's data already holding the nickname, while the main menu (bottom right), the party, the profile and the chat still showed the real name: those screens get their text from the game's C++ code, straight into the Scaleform movie, and only redraw when the game refreshes them (for example after another skin is picked in champion select).

- **Name fields on screen** (new `lib/sn_screen.lua`): every frame, for the scenes that are on screen, the known name fields are read back from the movie and rewritten when they hold your account name or your Steam name (`GetVariableString` / `SetVariableString` on their path): main menu name (`UIProfileMini`), party list (`UISocial`, members 0 to 4), profile and match history (`UIProfile`), match chat lines (`UIHudChat` Output0 to Output14), lobby chat lines (`UILobbyChat` tabs). A "VIP name" is drawn four times (Base, Mask, Stroke0, Stroke1): every layer is rewritten. Scenes that are not on screen are not read.
- **More game copies:** the lobby HUD's `m_PlayerCTAName` (live HUD and its class default object), and the chat lines kept by the UI data (`TgChatData.m_sSender` of your own lines, your name quoted in `m_sMessage`), read four times per second. All restored when masking is turned off.
- Settings window: *Name fields rewritten on screen: n*.
- Not covered yet, being measured with the dev probe: champion select's player names and the 5v5 loading screen (a separate movie the HUD does not reference).
- Tests: 364 checks (screen fields with their four layers, scenes not on screen left unread, a field the game writes again rewritten at the next pass, chat lines, lobby chat, CTA name and default object, restore).

## 0.2.0 — 2026-11-30
The Steam name is masked too.

- **Platform (Steam) name:** the main menu shows the Steam name, which is not the Paladins account name, and the lobby's player info holds it as well (seen with the dev probe: an 11-character name in `PlayerName`, neither the account name nor the nickname). The mod now asks the game for it, `LocalPlayer.GetNickname()` (read only, once every 10 seconds), and masks it everywhere the account name is masked: text on its way to the screen, name functions, the game's own copies (a player info holding it shows the nickname).
- Same rules as the account name: whole words, any letter case, kept in memory only, never written to the settings file, the log or a window; "Player" (the local range) and the nickname are never taken for it.
- Settings window: a status line *Steam name: found (never shown here)* / *not found yet*. The quick start says both names are replaced.
- Tests: 332 checks (Steam name learnt, masked in text and in capitals, lobby player info rewritten and restored, asked once and not every frame, never leaked).

## 0.1.0 — 2026-11-29
First version: one feature, the local player's account name replaced by a nickname on this PC's screen.

- **Quick start on first launch:** what the mod changes, what it cannot change (other players, servers, replays and other streams still see the real name), the nickname box (20 characters, no markup characters) and *Start masking*.
- **Settings window** (`Ctrl+Shift+N`, console `streamnick`, `streamnick on` / `off`): on / off, nickname, game copies on / off, language (Auto, English, Français), status (account name found or not, copies showing the nickname, screen text hooks active and any that Tempest refused).
- **Screen text:** every string the game's scripts hand to a Scaleform movie (`GFxObject.SetString` / `SetText` / `SetElementString` / `SetElementMemberString`, `GFxMoviePlayer.SetVariableString`), chat lines and kill / assist alerts, and the names returned by `GetPlayerNameForMsgDisplay`, `GetPlayerNameForRender`, `TgRepInfo_TaskForce.GetPlayerName` and `GetPlayerDisplayName`. Whole words only, any letter case, clan tag removed with the name; other players' names are left alone.
- **Game copies** (on by default): the self entries of the UI data (`m_Social.m_Party`, `m_Match.MatchMembers` and their `pPlayerData`, which the menus, party, champion select and loading screen read natively) and the local player info (`PlayerName`, `c_PlayerNameWithTag`), rewritten in memory and written back when masking is turned off.
- **Privacy:** the account name is learnt from the self entries (`bIsSelf`) and kept in memory only, never written to the settings file, the log or a window. Nothing is sent, no game function is called.
- **Tests:** `tests/check_lua.py` (structure, texts, Tempest API rules, local-only and privacy rules, manifest) and `tests/run_lua_tests.ps1` (314 checks with the game's Lua 5.1, mocked Tempest and game objects). Not yet checked in game.

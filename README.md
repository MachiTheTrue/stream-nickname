<h1 align="center">Stream Nickname</h1>

<p align="center">
  A Lua mod for <b>Paladins 8.1</b> (Wekono's Wake, build 8.1.5839.0) · by <b>Machi Konno</b> · Discord: <code>machi.konno</code><br>
  Requires <b>Tempest Scripting</b> 1.1.0 or later · <a href="CHANGELOG.md">Changelog</a> · <a href="LICENSE">License</a>
</p>

> 🇫🇷 **En français :** le mod est traduit en jeu (8 langues, dont le français). Les notes techniques, l'audit des écrans et les limites sont en français dans [DEVELOPPEMENT.md](DEVELOPPEMENT.md).

- **Current version:** 0.6.0

## What's new in 0.6.0
- 😄 **Names for your party:** give each friend in your party any name you like, just for fun. Only you see it; your friends choose theirs in their own copy of the mod.
- 🗂️ **Settings in three tabs:** your nickname, your party, settings.

## What's new in 0.5.1
- 🎭 **Disguise other players' names** (new option, off by default): your friends, your party and the other players of your match appear under believable made-up names, so viewers cannot look them up.
- 🔒 **Match IDs hidden in your match history too**, not only on the scoreboard.
- 🏠 **Home screen:** your player card shows the nickname as soon as you press *Apply*, without changing tabs.
- ⚡ **Lighter:** less work on each text the game shows.

**To try the disguise:** open the settings (`Ctrl+Shift+N` by default) and tick *Disguise other players' names*.

## Overview
Stream Nickname shows a nickname of your choice **instead of your account name and your Steam name, on your own screen only**. It is made for streams (Twitch, Kick…) and Discord screen shares.

It rewrites your name in:
- the main menu, lobby and party;
- champion select and the lobby chat;
- the 5v5 loading card;
- the team list and scoreboard during a match;
- the chat and the kill feed;
- the match ID on the scoreboard (`Tab`), hidden with asterisks.

> ⚠️ **Local only.** The mod changes what *your* PC shows, nothing else. Other players in your match or party, your in-game friends, the game's servers, replays, match history and other people's streams still show your account's real username. No gameplay advantage, nothing sent over the network. Turn it on before you go live: a screen the game refreshes on its own can show your real username for a moment.

Other players' names stay as they are, unless you turn on *Disguise other players' names* or choose names for your party.

## Quick use
- **First launch:** a short quick start explains what the mod does and does not do, and asks for your nickname (20 characters at most; letters, digits, spaces and `- _ .`). *Start masking* turns it on.
- **Open the settings:** `Ctrl+Shift+N` by default (the screenshots below use `Ctrl+Y`). You can change the shortcut in the window's *Settings* section; shortcuts already used by Windows, Tempest or Counter & Shop Helper are refused, and *Default* brings the original one back. The console command `streamnick` opens the window too.
- **Main options:**
  - **Mask my name on screen:** turns masking on or off (also `streamnick on` / `streamnick off` in the console).
  - **Your nickname:** type it and press *Apply*.
  - **Also mask menus, chat and the loading screen** (on by default): rewrites the local copies of your name that these screens use and turns on the native text hooks. Turned off, those screens keep your real username; the scoreboard and kill feed stay masked.
  - **Hide the match ID** (on by default): the scoreboard and the match history show asterisks instead of the match ID (see below).
  - **Disguise other players' names** (off by default): your friends and everyone else in your match and party get a made-up player name, the same one until you close the game, so viewers cannot look them up. Only the text on your screen changes. Turn it off before you report or add someone. A name already on screen changes when the game writes it again.
  - **Names for your party** (second tab): one box per party member, in the party's order (without you). Type a name and press *Apply*; empty keeps the real username. Only you see these names. Do not give a member the real username of another one.
  - **Status:** shows whether your names were found (never the names themselves) and how many text hooks are active.
  - **Settings:** language (Auto, English, Français, Deutsch, Italiano, Русский, 简体中文, 日本語, 한국어), shortcut, quick start.

## Match ID protection
The scoreboard (`Tab`) shows the match ID (`Match ID: …`, `ID partie : …` in French). Match-history sites can list every player of a match from that number, so a viewer could find your account with it.

- **In the game:** with *Hide the match ID* on (the default; it works even with name masking off), the number is replaced with asterisks of the same length (`Match ID: **********`). The label is read from the game's own localization (`lang.find("NAME", "PALADINS_MATCH_ID", …)`) in the language the game runs in, then in English. A number seen after the label is remembered for the session (in memory only) and hidden too if a screen shows it on its own. Turning the option off and on during a match takes effect at once on the scoreboard already shown (the mod remembers, in memory only, which interface object shows the number).
- **No fake number:** the mod never shows an invented ID, because a made-up number could be the ID of a real match of other players.
- **Tempest:** the mod never writes the match ID to the Tempest log, the settings file or its own windows. Text drawn by another mod through the game's interface is masked like the game's own text. Tempest's own interface and the ImGui windows of other mods are outside this mod's reach; as far as checked, Tempest does not show a match ID.

## Screenshots
Other players' names are blurred in these pictures.

### 1. Menu & live settings
Mod settings open over the main menu with `Nyaloo!!` active at the bottom right.

![Menu & live settings](assets/screenshots/01-menu-live-settings.png)

### 2. Settings window
Change your nickname, mask menus/chat/loading screen, check hook status, and press `Ctrl+Y`.

![Settings window](assets/screenshots/02-settings-window.png)

### 3. Lobby & champion select
Masked name (`Nyaloo!!`) shown in the team list and lobby chat.

![Lobby & champion select](assets/screenshots/03-lobby-champion-select.png)

### 4. Loading card
Masked name (`Nyaloo!!`) and title shown on your 5v5 loading card.

![Loading card](assets/screenshots/04-loading-card.png)

### 5. In-match team list
Masked name (`Nyaloo!!`) and title kept in the team list during a match.

![In-match team list](assets/screenshots/05-in-match-team-list.png)

### 6. Kill feed
Masked name (`NYALOO!!`) shown in the kill feed during combat.

![Kill feed](assets/screenshots/06-kill-feed.png)

## Acceptable use
Stream Nickname is made **only to protect your privacy and anonymity** (for example on stream). It is **not** to be used to cheat, hack, exploit bugs, evade bans or other sanctions, harass, deceive or impersonate anyone, or for anything illegal. These rules are part of the license: see [LICENSE](LICENSE).

## Performance
The text hooks see every text the game's interface sets, so they are kept as cheap as possible:
- a text seen before (the same scoreboard row or menu label, set again every frame) costs one table lookup: each result is cached, and the cache is cleared when the names, the nickname or an option change;
- with nothing to mask the hooks return at once, and the native hooks skip a text too short to hold your name or a match ID (its label plus 6 digits) before reading it, so the scoreboard's short cells cost almost nothing;
- only the hooks the current screen needs are installed: in a match (where the scoreboard sets its texts every frame), only one native hook stays, the one that hides the match ID; the menu and loading-card native hooks come back before the next match;
- the chat is reread right after a new line arrives (the game's `AddChatMsg` event), with a safety pass every 2 seconds; only the newest lines are read, so a long chat costs the same as a short one;
- the game's copies of your name are rewritten at most 4 times per second, not every frame (the game fills them natively, with no event to hook);
- with every switch off, no hook is installed and the frame does no game work.

You can check the cost in game with Tempest's profiler (`tempest_perf`, or `Ctrl+Shift+P`).

## Privacy
- Your account name and your Steam (platform) name are learnt from the game each session and kept **in memory only**: they are never written to the settings file, the Tempest log or the mod's windows (the status only says *found*).
- The settings file holds your nickname, the names you chose for your party (never the real ones), the language, the shortcut and five switches. Match IDs are never written anywhere.
- Win64 client: text the game's C++ code pushes to the screen (main menu, party, champion select, chat, the 5v5 loading card) is masked through three native hooks (Tempest's `memory` API, found by byte signature for build 8.1.5839.0). The "Also mask menus, chat and the loading screen" setting turns them off too. On the Win32 client, or after a game update that moves them, those screens keep your real username and the rest of the mod still works.
- Nothing is sent anywhere and no game file is changed.

## Known limits
- Screens the game fills in natively from data the mod does not rewrite (friends list, search, leaderboards, match history, profiles) are not covered.
- A text already on screen when masking is turned on keeps the real username until the game writes it again (turn masking on before going live).
- The login screen is never touched: it holds your login name, which the mod leaves alone on purpose.
- Text outside the game (Steam overlay, Discord presence, the window title) is not covered.

## Installation
Install the signed `.tempest` package with the Tempest Launcher (or `tempest-cli mod install`). Tempest Scripting 1.1.0 or later must be installed.

## Repository layout
- `src/`: the mod itself (manifest, Lua scripts, icon, package README, license).
- `tests/`: `check_lua.py` (static checks) and the Lua test suite (`run_lua_tests.ps1`).
- `assets/screenshots/`: the pictures above.
- `check-version.ps1`: checks that the version is the same everywhere.

## Credits
Made by **Machi Konno** (Discord: `machi.konno`). Built on Tempest Scripting. Released under the [MIT License](LICENSE) with an acceptable-use clause (privacy only, no cheating or illegal use).

<h1 align="center">Stream Nickname</h1>

<p align="center">
  A Lua mod for <b>Paladins 8.1</b> (Wekono's Wake, build 8.1.5839.0) · by <b>Machi Konno</b> · Discord: <code>machi.konno</code><br>
  Requires <b>Tempest Scripting</b> 1.1.0 or later · <a href="CHANGELOG.md">Changelog</a> · <a href="src/LICENSE">MIT License</a>
</p>

> 🇫🇷 **En français :** le mod est traduit en jeu (8 langues, dont le français). Les notes techniques, l'audit des écrans et les limites sont en français dans [DEVELOPPEMENT.md](DEVELOPPEMENT.md).

- **Current version:** 0.3.3

## Overview
Stream Nickname shows a nickname of your choice **instead of your account name and your Steam name, on your own screen only**. It is made for streams (Twitch, Kick…) and Discord screen shares.

It rewrites your name in:
- the main menu, lobby and party;
- champion select and the lobby chat;
- the 5v5 loading card;
- the team list and scoreboard during a match;
- the chat and the kill feed.

> ⚠️ **Local only.** The mod changes what *your* PC shows, nothing else. Other players in your match or party, your in-game friends, the game's servers, replays, match history and other people's streams still show your account's real username. No gameplay advantage, nothing sent over the network. Turn it on before you go live: a screen the game refreshes on its own can show your real username for a moment.

Other players' names are never changed.

## Quick use
- **First launch:** a short quick start explains what the mod does and does not do, and asks for your nickname (20 characters at most; letters, digits, spaces and `- _ .`). *Start masking* turns it on.
- **Open the settings:** `Ctrl+Shift+N` by default (the screenshots below use `Ctrl+Y`). You can change the shortcut in the window's *Settings* section; shortcuts already used by Windows, Tempest or Counter & Shop Helper are refused, and *Default* brings the original one back. The console command `streamnick` opens the window too.
- **Main options:**
  - **Mask my name on screen:** turns masking on or off (also `streamnick on` / `streamnick off` in the console).
  - **Your nickname:** type it and press *Apply*.
  - **Also mask menus, chat and the loading screen** (on by default): rewrites the local copies of your name that these screens use and turns on the native text hooks. Turned off, those screens keep your real username; the scoreboard and kill feed stay masked.
  - **Status:** shows whether your names were found (never the names themselves) and how many text hooks are active.
  - **Settings:** language (Auto, English, Français, Deutsch, Italiano, Русский, 简体中文, 日本語, 한국어), shortcut, quick start.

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

## Privacy
- Your account name and your Steam (platform) name are learnt from the game each session and kept **in memory only**: they are never written to the settings file, the Tempest log or the mod's windows (the status only says *found*).
- The settings file holds your nickname, the language, the shortcut and three switches.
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
Made by **Machi Konno** (Discord: `machi.konno`). Built on Tempest Scripting. Released under the [MIT License](src/LICENSE).

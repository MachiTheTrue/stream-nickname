# Stream Nickname

**Paladins 8.1 (8.1.5839.0) · Lua mod · requires Tempest Scripting 1.1.0 or later**

Shows a nickname of your choice instead of your account name and your Steam name, on your own
screen only. Useful for streams (Twitch, Kick...) and Discord screen shares. It can be turned on or
off at any time (`Ctrl+Shift+N` by default).

## What's new in 0.6.0
- **Names for your party:** give each member of your party the name you like (settings, second tab). Only you
  see it; your friends choose theirs in their own copy of the mod.
- **Settings in three tabs:** your nickname, your party, settings.

Since 0.4.4 (in 0.5.1):
- **Disguise other players' names** (off by default): friends, party and other players under made-up names.
- **Match IDs** also hidden in your match history.
- **Home screen:** your player card follows the nickname as soon as you press *Apply*.

## What it changes
Your name in the main menu and lobby, your party, champion select, the 5v5 loading screen, the
scoreboard (Tab), team bars, chat and kill feed. Other players' names stay as they are
unless you turn on the option that disguises them.

## What it does not change
The change is visual and local to this PC. Other players in your match or party, your in-game
friends, the game's servers, replays and match history still show your account's real username. The mod
gives no gameplay advantage, sends nothing over the network and changes no game file.

Turn it on before going live: a text the game wrote before the mod knew your name keeps it until the
game writes it again. Your own name in match history and profiles is not covered.

## How it works
- **Game copies of your name:** the copies used by the menus, party, champion select and chat are
  rewritten in this PC's memory through Tempest's reflection API; the originals come back when
  masking is turned off.
- **Text on its way to the screen:** edited in Tempest event hooks (`tempest.before` /
  `tempest.on`); no game call is ever cancelled.
- **Text pushed by the game's C++ code (Win64 client only):** the main menu, party, champion select,
  chat and the 5v5 loading screen get their text from native code. The mod uses three native hooks
  (Tempest's `memory` API) on the engine functions that pass text to Scaleform
  (`UGFxObject::SetText`, `UGFxObject::SetString` and the loading screen's invoke), and rewrites only
  your name with the engine's own string copy. Reads are bounded and the hooks are installed all
  together or not at all. They are found by byte signature for build 8.1.5839.0: after a game
  update that changes them, those screens keep your real username (the Tempest log says
  `native text: not available`) and the rest still works.
- The option **"Also mask menus, chat and the loading screen"** turns off both the game copies and
  the native hooks.

## Match ID
The scoreboard (Tab) and the match history show the match ID, which match-history sites can use to list every player of
the match. The option **"Hide the match ID"** (on by default, also with name masking off) shows asterisks
instead of the number; the label is read from the game's own localization (lang.find). No fake number is shown (it could belong to a real
match of other players). Match IDs are kept in memory only, never written to the log or the settings.

## Other players' names
The option **"Disguise other players' names"** (off by default) shows your friends and everyone else in
your match and party under a made-up player name, the same one until you close the game, so viewers cannot look
them up. Only text on its way to the screen is edited; the game's data about other players is never
changed. Their names are kept in memory only, never written to the log or the settings. Turn it off
before you report or add someone. Other players' profiles are not covered.

## Names for your party
In the settings, type the name you want for each member of your party (the numbers follow the party's order,
without you) and press Apply. Just for fun: only you see these names, and your friends choose theirs in their
own copy of the mod. An empty box keeps the real username. The real usernames are never written to the settings.

## Keys, commands, languages
- `Ctrl+Shift+N`: settings (on / off, nickname, status, and a Settings section for the language, the
  shortcut and the quick start). The shortcut can be changed there: Ctrl or Alt + a letter, a digit
  or F1-F12; shortcuts already used by Windows, Tempest or Counter & Shop Helper are refused.
- Console: `streamnick`, `streamnick on`, `streamnick off`
- Languages: English, Français, Deutsch, Italiano, Русский, 简体中文, 日本語, 한국어, or Auto (the
  game's language). The windows use Windows' own fonts (Segoe UI, and Microsoft YaHei, Yu Gothic or
  Malgun Gothic for Chinese, Japanese and Korean).

## Privacy
Your account name and your Steam name are kept in memory for the session only: never written to the
settings file, the log or the mod's windows. The settings file holds your nickname, the names you
chose for your party, the language, the shortcut and five switches.

## Acceptable use
Made only to protect your privacy and anonymity (for example on stream). Do not use it to cheat,
hack, exploit bugs, evade bans or other sanctions, harass, deceive or impersonate anyone, or for
anything illegal. These rules are part of the license (see LICENSE).

## Credits and license
Created by **Machi Konno** (Discord: `machi.konno`). MIT License with an acceptable-use clause (see
LICENSE): you may reuse, modify and share the code, keeping the copyright notice that credits the
author, for privacy only (no cheating, no illegal use).

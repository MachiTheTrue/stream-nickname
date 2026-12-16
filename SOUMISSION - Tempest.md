# Stream Nickname 0.6.0 - textes de soumission Tempest

Textes prêts à copier-coller (en anglais, langue des modérateurs). Le résumé, les tags et le changelog
ne sont pas des champs du manifeste : Tempest les prend comme options de `mod publish`. La description
longue est `src/README.md`, embarquée dans le `.tempest` et affichée par le Launcher.

## Fiche
| Champ | Valeur |
|---|---|
| Mod ID | `paladins-streamnickname-81` (ne jamais le changer) |
| Nom | Stream Nickname |
| Version | 0.6.0 (0.4.4 en ligne ; 0.5.1 envoyée le 2026-12-12) |
| Auteur | Machi Konno (lien : `Discord: machi.konno`) |
| Dépendance | `tempest-scripting>=1.1.0` |
| Compatibilité | patch `8.1` (build 8.1.5839.0) |
| Licence | MIT + clause d'usage (vie privée uniquement, ni triche ni usage illégal) (`src/LICENSE`) |
| Paquet | `dist\Paladins-StreamNickname-8.1-0.6.0.tempest`, signé `machi-konno-v2` (`80AD2C078946FE3019DB48BCE76DD8DAD1490829`) |

## Résumé (`--summary`, une ligne, 140 caractères au plus)
```
Shows a nickname instead of your account and Steam name, on your own screen only, for streams and screen shares. 8 languages.
```

## Tags (`--tags`)
```
ui,streaming,privacy,quality-of-life
```

## Changelog (`--changelog`)
```
Name your party: show each party member under a nickname you choose, on your screen only. Settings window in three tabs. New option (off by default): disguise friends' and other players' names. Match IDs also hidden in the match history. The home screen card follows your nickname at once. Lighter text hook.
```

## Nouveautés pour les joueurs (à coller sur Tempest si la page permet de modifier le changelog)
```
What's new since 0.4.4
- NEW: Names for your party. Choose the nickname shown for each member of your party (settings, second tab). It only changes your own screen: each player sets their own.
- The settings window now has three tabs.
- NEW OPTION: Disguise other players' names (off by default). Your friends, your party and the other players of your match appear under believable made-up names, so viewers cannot look them up. Tick it in the settings (Ctrl+Shift+N by default).
- Match IDs are now hidden in your match history too, not only on the scoreboard.
- Home screen: your player card shows the nickname as soon as you press Apply.
- Lighter: less work on each text the game shows.
```

## Commande de publication
```powershell
$C = "$env:LOCALAPPDATA\Programs\tempest-launcher-electron\resources\binaries\tempest.exe"   # outil du Launcher, toujours à jour
$P = "C:\Claude Vault\Projets\Paladins - Stream Nickname\dist\Paladins-StreamNickname-8.1-0.6.0.tempest"
& $C mod publish $P --patch 8.1 --summary "Shows a nickname instead of your account and Steam name, on your own screen only, for streams and screen shares. 8 languages." --tags "ui,streaming,privacy,quality-of-life" --changelog "Name your party: show each party member under a nickname you choose, on your screen only. Settings window in three tabs. New option (off by default): disguise friends' and other players' names. Match IDs also hidden in the match history. The home screen card follows your nickname at once. Lighter text hook." --repository "https://github.com/MachiTheTrue/stream-nickname"
```

## Message aux modérateurs
```
Hi! Submitting Stream Nickname 0.6.0 (paladins-streamnickname-81), by Machi Konno (Discord: machi.konno).

New since 0.4.4
- "Names for your party": the user types a name for each place of the party (empty by default). Same display-only path as the option below; nothing is sent to other players, and the members' real usernames are never written to the config, the log or the window. Checked in game with a party of two and a match against bots: 0.04 to 0.16 ms/frame (1% at most).
- Settings window in three tabs.
- Option "Disguise other players' names" (off by default): friends and the other players of the match and party are shown under a made-up player name, so viewers cannot look them up. Display only: the game's own data about them is never written, and muting a player still uses the real username.
- "Hide the match ID" also hides the IDs of the profile's match history.
- The home screen's player card follows the nickname at once.
- Cost: main menu with every option on 0.09 ms/frame (0.5%). The lists are read 4 times a second at most (friends: every 5 s, menus only), every text result is cached. In a match with the new option off, the length guard is the one of 0.4.4. With it on, the guard drops to the shortest player name; that case has not been measured with Tab open yet.

What it does
- Shows a nickname of the user's choice instead of their account name and Steam name, on their own screen only. Meant for streamers and Discord screen shares. It can be turned on or off at any time (Ctrl+Shift+N by default, changeable in the window, or the console command "streamnick").

Scope: strictly local and visual
- Other players, in-game friends, the game's servers, replays and match history still see the account's real username. Other players' names are only changed on screen, with an option that is off by default (see below); the game's data about them is never written.
- No gameplay advantage, no network access, no game file changed, no server call that touches the name. The account and Steam names are kept in memory only (never written to the config, the log or the mod's windows).

How it works (official Tempest APIs)
- Reflection: rewrites the client-side display copies of the user's own name (UI data, own PlayerReplicationInfo), restored when masking is turned off.
- Event hooks (tempest.before / tempest.on) on GFxObject.SetString / SetText and similar text and name functions; they only edit the text and never cancel a call.
- No hard-coded Scaleform paths, no objects looked up by guessed names, no shipped game data or game art.
- Native hooks, documented in the package README (Win64 only, build 8.1.5839.0): the main menu, party, champion select, chat and 5v5 loading screen get the name from C++ code that never goes through a script. The mod hooks, with the memory API, the three engine functions that pass that text to Scaleform (UGFxObject::SetText, UGFxObject::SetString and the loading screen's invoke). It rewrites only a text that holds the user's own name, through the engine's own FString assignment. Each signature must match exactly once and all hooks are installed together or not at all. Reads are bounded (1024 characters, 32 arguments) and temporary buffers are always freed. If a game update moves them, those screens simply keep the real username and the rest of the mod keeps working. An option turns them off.

UI
- English, French, German, Italian, Russian, Simplified Chinese, Japanese, Korean, plus Auto (the game's language). The windows use Windows' own fonts through ui.add_font; no font is shipped.

Match ID
- An option (on by default) hides the match ID on the scoreboard with asterisks, so viewers cannot look the account up on match-history sites. No fake ID is shown. Match IDs stay in memory only.
- The label is read with lang.find("NAME", "PALADINS_MATCH_ID"); no game text is copied into the mod ("Match ID:" is only a fallback when the localization gives none).

Changes after the 0.4.0 review (performance)
- Text hooks: each result is cached (the UI sets the same texts every frame), they return at once when there is nothing to mask, and the native SetText / SetString hooks skip a text too short to hold the name or a match ID before reading it.
- on_draw: the game's copies of the name are rewritten at most 4 times per second instead of every frame; nothing runs while masking is off.
- Chat: only the newest lines are read, so the cost no longer grows with the chat.

Changes after the 0.4.1 profile (cinnamonBE's advice: rewrite after the events, poll a few times a second at most)
- Only the hooks the screen needs: the loading-card hook (invoke) is removed once the match starts and comes back for the next loading screen; with name masking off, only the text hooks the match ID needs stay.
- Chat: reread right after AddChatMsg / AddLocalChatMsg (event), with a safety pass every 2 s instead of 4 times a second.
- The UI data and player-info copies are filled by native code (no script event to hook): they stay polled, at most 4 times a second, never every frame.
- Match ID: the GFx object that showed it is remembered (memory only); turning the option off and on mid-match hides it again at once on that object, then 4 checks a second while the option is on (no per-frame work).
- Checked with the Tempest profiler (Ctrl+Shift+P) in the main menu, champion select and in a match with Tab open and closed.
- 0.4.3: in a match only the native SetText hook stays (the scoreboard sets its texts every frame with Tab open); the match ID label is read with lang.find in the engine's language (GetLanguage), then INT.
- Measured in 0.4.4 (profiler, after Reset, in a match): Tab closed 0.028 ms/frame (0.2%); Tab open 0.097 ms/frame (0.6%) — the ~7,500 calls/s are the scoreboard's own SetText calls with Tab open, each skipped after two memory reads when too short.
- 0.4.4: the native SetText hook skips, before any other work, a text shorter than the user's name or the match ID label plus 6 digits (the scoreboard sets its short cells every frame with Tab open).

License: MIT with an acceptable-use clause (privacy only; no cheating, exploits, ban evasion, harassment, impersonation or illegal use). Thanks for reviewing!
```

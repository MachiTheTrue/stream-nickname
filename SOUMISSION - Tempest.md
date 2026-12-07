# Stream Nickname 0.4.1 - textes de soumission Tempest

Textes prêts à copier-coller (en anglais, langue des modérateurs). Le résumé, les tags et le changelog
ne sont pas des champs du manifeste : Tempest les prend comme options de `mod publish`. La description
longue est `src/README.md`, embarquée dans le `.tempest` et affichée par le Launcher.

## Fiche
| Champ | Valeur |
|---|---|
| Mod ID | `paladins-streamnickname-81` (ne jamais le changer) |
| Nom | Stream Nickname |
| Version | 0.4.1 |
| Auteur | Machi Konno (lien : `Discord: machi.konno`) |
| Dépendance | `tempest-scripting>=1.1.0` |
| Compatibilité | patch `8.1` (build 8.1.5839.0) |
| Licence | MIT + clause d'usage (vie privée uniquement, ni triche ni usage illégal) (`src/LICENSE`) |
| Paquet | `dist\Paladins-StreamNickname-8.1-0.4.1.tempest`, signé `machi-konno-v2` (`80AD2C078946FE3019DB48BCE76DD8DAD1490829`) |

## Résumé (`--summary`, une ligne)
```
Shows a nickname instead of your account and Steam name on your own screen only, for streams and screen shares. Local and visual, toggle any time. 8 languages.
```

## Tags (`--tags`)
```
ui,streaming,privacy,quality-of-life
```

## Changelog (`--changelog`)
```
First public version: local nickname on your own screen (menus, party, champion select, loading screen, scoreboard, chat, kill feed), 8 languages.
```

## Commande de publication (à lancer par toi, après validation)
```powershell
$C = "C:\FiF Project\Tools\TempestStudio\1.0.0-alpha.10\tempest-cli.exe"
$P = "C:\FiF Project\Mods\Paladins-8.1\Mods\Paladins-StreamNickname-8.1\dist\Paladins-StreamNickname-8.1-0.4.1.tempest"
& $C mod publish $P --patch 8.1 --summary "Shows a nickname instead of your account and Steam name on your own screen only, for streams and screen shares. Local and visual, toggle any time. 8 languages." --tags "ui,streaming,privacy,quality-of-life" --changelog "First public version: local nickname on your own screen (menus, party, champion select, loading screen, scoreboard, chat, kill feed), 8 languages."
```

## Message aux modérateurs
```
Hi! Submitting Stream Nickname 0.4.1 (paladins-streamnickname-81), by Machi Konno (Discord: machi.konno).

What it does
- Shows a nickname of the user's choice instead of their account name and Steam name, on their own screen only. Meant for streamers and Discord screen shares. It can be turned on or off at any time (Ctrl+Shift+N by default, changeable in the window, or the console command "streamnick").

Scope: strictly local and visual
- Other players, in-game friends, the game's servers, replays and match history still see the account's real username. Other players' names are never changed.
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

License: MIT with an acceptable-use clause (privacy only; no cheating, exploits, ban evasion, harassment, impersonation or illegal use). Thanks for reviewing!
```

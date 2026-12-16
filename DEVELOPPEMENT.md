# Stream Nickname — notes de développement

Notes techniques : audit des écrans, architecture, limites, tests et validation en jeu. La présentation pour les joueurs est dans [README.md](README.md), l'historique dans [CHANGELOG.md](CHANGELOG.md).

| | |
|---|---|
| Nom affiché | **Stream Nickname** (commande `streamnick`, préfixe de log `[streamnick]`) |
| id | `paladins-streamnickname-81` |
| Version | 0.6.0 (voir [CHANGELOG.md](CHANGELOG.md)) |
| Auteur | Machi Konno (Discord : machi.konno) |
| Type | Mod Lua, dépend de `tempest-scripting>=1.1.0` |
| Portée | **une seule fonction** : le nom du compte du joueur local remplacé par un pseudo sur l'écran de ce PC |
| État | `check_lua.py` OK, `run_lua_tests.ps1` 3186/3186 (Lua 5.1 du jeu, Tempest et objets du jeu simulés). **Vérifié en jeu (0.4.3–0.4.4, client français)** : ID de partie masqué, pseudo masqué dans l'interface et le chat, coût mesuré (voir « Mesure de la 0.4.4 ») ; le reste : [À valider en jeu](#à-valider-en-jeu) |

## Audit (build 8.1.5839.0)
Sources : `types/tempest.d.lua` (Tempest Scripting 1.1.0), chaînes de `Tempest.Scripting32.dll`, listes d'exports `Work\Extracted\8.1.5839.0\upk\*_ls.txt` et `upk ls` de `GFxUI.upk` (lecture seule).

### Ce que Tempest permet
- **Hooks de fonctions** : `tempest.before` (avant l'appel, paramètres modifiables) et `tempest.on` (après, `ReturnValue`). Trois mécanismes dans la DLL : *event hook* (ProcessEvent), *script hook* (ProcessInternal, fonctions UnrealScript) et *native hooks* (table GNatives : une native appelée depuis le script). Limites relevées dans la DLL : « out-param natives stay unhookable » ; une native refusée lève « cannot hook native … ».
- **Réflexion** : lecture et écriture des propriétés (`obj.Prop = v`), `Object:has`, tableaux `:items()`.
- **Ce que Tempest ne voit pas** : un texte que le C++ du jeu pousse directement dans Scaleform sans passer par une UFunction. Aucune API ne permet de réécrire ce texte-là ; seule la donnée qu'il lit peut être changée.

### Où le jeu garde le nom du joueur local
| Donnée | Classe / chemin | Lu par |
|---|---|---|
| Entrée « moi » du groupe | `myHUD.m_pMovie.m_UIDataManager.m_Social.m_Party[i]` (`UIDataPlayer`, `bIsSelf`, `m_sName`) — présente même en solo (constat de *while-you-wait*) | menu principal, groupe (Scaleform, gestionnaire de données natif) |
| Membres de la partie | `…m_UIDataManager.m_Match.MatchMembers[i]` (`UIData_MatchMember.m_sName`, `.pPlayerData` = `UIDataPlayer`) | sélection des champions, écran de chargement |
| Infos du joueur en partie | `PlayerController.PlayerReplicationInfo` (`TgRepInfo_Player.PlayerName`, `c_PlayerNameWithTag`, `r_ClanTag`) — répliqué serveur → client, jamais renvoyé | tableau des scores, fil des éliminations, chat, noms au-dessus des personnages |
| Identifiant de connexion | `UIGameMoviePlayer.m_sUserName` | écran de connexion, reconnexion — **jamais touché** |

### Fonctions qui font passer un nom vers l'écran
| Fonction | Paramètres | Utilisation |
|---|---|---|
| `GFxUI.GFxObject.SetString` / `SetText` / `SetElementString` / `SetElementMemberString`, `GFxMoviePlayer.SetVariableString` | `S` / `Text` | tout texte qu'un script (du jeu ou d'un mod) donne à un film Scaleform : HUD scripté (`UIHudTeam` et son `pPlayerName`), tableau de fin de partie, alertes |
| `TgGameDC_Chat.AddChatMsg` / `AddLocalChatMsg` | `senderName`, `msg` | lignes de chat en partie |
| `TgPlayerController.AddKillAlert` / `AddAssistAlert` | `KillerName`, `KilledName` | alertes d'élimination |
| `TgRepInfo_Player.GetPlayerNameForMsgDisplay`, `TgPawn.GetPlayerNameForRender`, `TgRepInfo_TaskForce.GetPlayerName`, `UIGameMoviePlayer.GetPlayerDisplayName` | `ReturnValue` | noms des messages, noms rendus, listes d'équipe, nom d'affichage de la plateforme |

Écartés : `PlayerReplicationInfo.GetHumanReadableName` (sert aussi à la logique et aux journaux du moteur), `PlayerController.SetName` / `ServerChangeName` / `SetPlayerName` (envoient ou remplacent le nom : interdits par `check_lua.py`).

### Leçon reprise du Cosmetic Viewer (1.5.4)
Des valeurs écrites par un mod dans `UIData_LoadoutItem` ont été renvoyées au compte. Ici, seules des **copies d'affichage du nom** sont écrites (`m_sName` des entrées `bIsSelf`, `PlayerName` du PRI) : le client ne renvoie pas son propre nom (un changement de nom passe par un achat et une requête dédiée, que le mod n'appelle jamais). Le réglage *game copies* permet de couper entièrement les écritures ; les hooks de texte, eux, n'écrivent rien dans le jeu.

## Couverture par écran
**Depuis la 0.3.1, le mod ne lit ni n'écrit plus aucun champ Scaleform par son chemin.** Les 0.2.1 à 0.3.0 réécrivaient à chaque image environ 80 champs déjà à l'écran (`lib/sn_screen.lua`, chemins relevés par la sonde). Retiré en 0.3.1 pour la revue de Tempest (critère de Tom : pas de données du jeu codées en dur), avec la recherche des enregistrements d'historique par nom deviné (`Transient.UIData_PlayerMatchRecord_0..9`).

**0.3.2 : hooks natifs du texte.** Le test en jeu de la 0.3.1 (capture de la sonde du 2026-12-05 05:07) a montré le vrai nom au menu principal (`UIProfileMini/Player/NameVIP/NameVIP/{Base,Mask,Stroke0,Stroke1}`), au groupe, à la sélection des champions, dans le chat du HUD (`UIHud/UIHudChat/Output/Output0`), au fil des éliminations et sur la carte 5v5, alors que toutes les copies de données tenaient le pseudo : le C++ pousse ces textes dans Scaleform avant que le mod n'apprenne les noms (Steam à 12,8 s, compte à 26 s ; scènes chargées vers 8,85 s) et ne les redessine jamais. Désassemblage (capstone) : les deux natives GFx passent par `UGFxObject::SetText(this, const FString&, ctx)` (RVA `0xc342a0`, seule fonction qui référence la chaîne large `htmlText`) et `UGFxObject::SetString(this, const FString& membre, const FString& s, ctx)` (RVA `0xc340f0`) ; environ 600 fonctions C++ les appellent (dont l'assistant RVA `0xc36680` « enfant + SetText »). `lib/sn_native.lua` les détourne avec l'invocation de la carte 5v5, et réécrit chaque argument texte qui contient le nom.

Ce qui reste, par couche :
| Écran | Couche (0.3.2) |
|---|---|
| Menu principal, groupe, sélection des champions | copies du jeu (`m_Party` « moi », `MatchMembers` + `pPlayerData`, `m_PlayerCTAName`) + **hooks natifs** `SetText` / `SetString` (texte poussé par le C++) |
| Tableau des scores, barres d'équipe, fil des éliminations, fin de partie | hooks de texte GFx, arguments et retours + copie du PRI |
| Chat (partie et salon) | `AddChatMsg` / `AddLocalChatMsg` + lignes gardées par `m_Chat.m_AllChatData` (`TgChatData`, objets) + hooks natifs `SetText` / `SetString` |
| Écran de chargement 5v5 | **hook natif** (`lib/sn_native.lua`, Win64, relié au réglage *game copies*). La carte n'est dans aucune scène du HUD ni aucune propriété de script (captures du 2026-11-30, du 2026-12-04 et du 2026-12-05) : le constructeur natif du HUD du salon (`TgLobbyHUD`, vtable 0xa88, paquet GO_PLAY, RVA `0x16d1920`) appelle la méthode d'invocation du film de transition (singleton, vtable `0x2f704e0` + 0xc0 → RVA `0x16ddd80`, `this, const FString* méthode, const TArray<ASValue>* args`) avec `asc_SetFriend` / `asc_SetEnemy` (nom = argument 2) et `asc_PlayerReady` (argument 1) ; depuis 0.3.2, tout argument chaîne (32 au plus) est examiné. ASValue : 0x20 octets, type à +0 (4 = chaîne), FString à +0x10. Le hook réécrit l'argument nom par `FString::operator=` du moteur (RVA `0x28e860`, `appRealloc`). Signatures vérifiées uniques dans l'exe 8.1.5839.0. Non vérifié en jeu : le journal doit montrer `native text: hooks active` puis `native text: name rewritten (asc_SetFriend)` |
| Historique des parties, profil | **non couvert** (aucune référence par réflexion vers `UIData_PlayerMatchRecord`) |

**À vérifier en jeu (0.3.2)** : menu principal (bas droite), groupe, sélection des champions, chat du HUD, fil des éliminations, carte 5v5 ; coût des hooks natifs (FPS en partie).

**0.4.5 : carte du joueur de l'accueil (bas droite).** Signalé par un joueur : à l'activation, la carte gardait l'ancien nom jusqu'à l'ouverture de l'onglet Groupe. Capture du 2026-12-05 : `m_sName` tenait déjà le pseudo, les champs de la carte le vrai nom. Le C++ (RVA `0x1483c70`) écrit le nom dans `UIComponent_PlayerName.m_mcNameStandard` (enfant `TF`) et dans chaque `m_mcNamePaidBattlePassStrokes[]`, à l'ouverture du salon et quand le groupe change. `G.home_slots` atteint ces champs par réflexion (`m_pMovie.m_Scenes["UIProfileMini"].m_PlayerName`) et les réécrit une fois par changement (`A.all_due`), jamais à chaque passe. `GetObject("TF")` est le seul enfant Scaleform nommé (`check_lua.py` refuse tout autre). `UIGameMoviePlayer.ForceDirty` écarté : il redemande un rendu, il ne réécrit aucun texte. **Non vérifié en jeu.**

**0.5.0 : pseudos inventés pour les autres joueurs (option `others`, coupée par défaut).** `G.others` lit les noms (groupe, `MatchMembers` avec `pPlayerData`, `WorldInfo.GRI.PRIArray` sans `bBot`), `lib/sn_alias.lua` invente un pseudo par joueur (stable jusqu'à la fermeture, 24 joueurs gardés au plus). **Seul le texte affiché change, jamais `m_sName` ni `PlayerName` des autres** : le jeu s'en sert pour inviter, mettre en sourdine ou signaler, et un pseudo inventé pourrait viser un vrai inconnu ; `usc_toggle_player_mute` reçoit donc le vrai nom. Sélection des champions : le C++ écrit un nom une seule fois, dès son arrivée ; la liste est donc relue dans `mask` au moment d'un texte nouveau, avant la partie seulement. En partie, seul le `SetText` natif reste, avec la longueur du plus court nom comme garde (coût attendu `Tab` ouvert proche de la 0.4.3, 0,26 ms/image : **à mesurer**). **Non vérifié en jeu.**

**0.5.1 : historique et amis.** Historique (`UIComponent_ProfileInfosHistoryRow.m_mcMatch`) : l'ID est seul dans sa case, `MatchId.alone` masque un texte fait uniquement de 9 chiffres ou plus, hors partie. Amis : `m_AllFriends`, `m_PortalFriends`, `m_CrossPlatformFriends`, `m_Blocks` (`UIDataPlayer`), lus toutes les 5 s au menu ; recherche par table (`G.known`), texte entier ou mot entier, même casse. Match passé ouvert : `m_SceneStack` → `UIProfile.m_UIScene.m_pInfos.m_pHistory.m_MatchDetails.m_pList.m_ListItems[].pDisplay.m_pData.sPlayer` (chemin repris de *historyfix*). Affichage confirmé en jeu par l'utilisateur (2026-12-12).

**0.6.0 : pseudos choisis pour le groupe.** Réglages `party_1` à `party_4` (places dans `m_Social.m_Party`, sans le joueur). `G.party` lit les vrais noms, `S.renames` les relie aux pseudos choisis (mémoire seulement). Une liste vide garde les places d'avant : la partie peut ne pas lister le groupe. **Pas de synchronisation entre joueurs** : il faudrait un message codé dans le chat, visible par le groupe ; écarté.

### Mesure de la 0.5.1 (2026-12-12, `tempest.profile`, relevés de 10 s)
Menu, tout activé : 0,103 → 0,093 ms/frame (~0,5 %) après la lecture unique de la longueur dans le hook natif ; ~780 appels/s, 100 % servis par le cache. **Pas encore mesuré en partie avec l'option `others`** : la garde de longueur y descend au nom le plus court des joueurs, donc davantage de cases du tableau sont lues avec `Tab` ouvert. Option coupée (par défaut) : même garde qu'en 0.4.4 (0,097 ms `Tab` ouvert).

Tableau d'origine (0.1.0) :
| Écran | Couche | Attendu | Vérifié en jeu |
|---|---|---|---|
| Menu principal, salon, en-tête de profil | copies (`m_Party` « moi ») | pseudo | non |
| Groupe | copies (`m_Party` « moi ») | pseudo | non |
| Sélection des champions | copies (`MatchMembers` « moi » + `pPlayerData`) | pseudo | non |
| Écran de chargement | copies (`MatchMembers`) ; texte GFx si scripté | pseudo, **incertain** : `TgLobbyHUD.LobbyTransitionPlayer.sPlayerName` est une structure temporaire que le mod ne peut pas atteindre | non |
| Tableau des scores (`Tab`), barres d'équipe | texte GFx + copie du PRI | pseudo | non |
| Fil des éliminations, alertes | arguments + retours + texte GFx | pseudo | non |
| Chat en partie | arguments (`AddChatMsg`) + texte GFx | pseudo (y compris le nom tapé par d'autres dans un message) | non |
| Chat du salon | données natives `m_Chat` | **incertain** : couvert seulement si le texte passe par un script | non |
| Fin de partie | texte GFx | pseudo | non |
| Amis, recherche, classements, historique, profil consulté | — | **non couvert** en 0.1.0 (`m_Social.m_Players` est une TMap, `UIData_LeaderboardPlayer`, `UIData_SearchListEntry`) | — |
| Écran de connexion | — | **non couvert, volontairement** (`m_sUserName`) | — |
| Hors du jeu (overlay Steam, présence Discord, titre de fenêtre) | — | hors de portée de Tempest | — |

**Limite connue, non contournable avec l'API actuelle :** quand le serveur rafraîchit une donnée lue nativement (entrée de groupe, membre de partie), le jeu peut afficher le vrai nom pendant l'image qui précède la réécriture suivante (le mod réécrit à chaque image). Aucun événement Tempest ne signale cette mise à jour ; d'où le conseil « activer avant le live ».

## Règles du masque (`lib/sn_text.lua`)
- Mot entier, casse ignorée : « Bob » est masqué dans « bob joined » et « BOB », pas dans « Bobby », « xBob », « Bob2 » ni « BobÉ » (un octet ≥ 0x80 compte comme une lettre, pour ne jamais toucher le nom d'un autre joueur).
- Le tag de clan juste avant le nom (`[TAG] Bob`, `[tag]Bob`) part avec lui ; un tag placé après n'est pas touché.
- Un texte qui contient déjà le pseudo n'est pas remasqué là où le pseudo se trouve (pseudo « Bob TV » pour le compte « Bob » : jamais « Bob TV TV »).
- Un nom de compte de moins de 2 caractères n'est jamais cherché dans les textes.
- Pseudo : 20 caractères au plus, sans caractère de contrôle ni `< > & " ' \ %` (il est écrit tel quel dans les champs HTML du jeu).

## Apprentissage du nom (`lib/sn_game.lua`)
- **Nom Steam (0.2.0).** Le menu principal affiche le nom de la plateforme (Steam), différent du nom du compte Paladins ; le PRI du salon le contient aussi (relevé de la sonde du 2026-11-30 : `PlayerName` de 11 caractères, ni le compte ni le pseudo). Il est demandé au jeu par `LocalPlayer.GetNickname()` (`pc.Player`, `is_a("Engine.LocalPlayer")`), lecture seule, toutes les 10 s, puis traité comme un nom du compte (masque, copies, retours de fonctions). Jamais « Player », ni un pseudo de la session.
- Appris **uniquement** depuis les entrées `bIsSelf` des données d'interface. Le PRI n'est réécrit que s'il contient un nom appris là : le stand de tir hébergé en local appelle le joueur « Player », qui ne doit jamais être pris pour le nom du compte.
- Une valeur égale au pseudo actuel ou à un pseudo utilisé plus tôt dans la session n'est jamais apprise.
- Mémoire seulement (`shared.streamnick`, garde le nom pendant un rechargement à chaud) ; jamais dans le fichier de réglages, le journal ni une fenêtre (vérifié par les tests et par `check_lua.py`).
- Les originaux réécrits sont gardés par objet et propriété et remis quand le masquage ou les copies sont coupés, ou avant un changement de pseudo.

## Structure
```
Paladins-StreamNickname-8.1\
├─ src\                        ← ce qui est empaqueté
│  ├─ manifest.toml            référence de la version
│  ├─ README.md                texte du Launcher (anglais)
│  ├─ icon.png                 icône 512 × 512 (dessin original, généré par tests\make_icon.py)
│  ├─ LICENSE                  licence MIT
│  └─ scripts\
│     ├─ main.lua              assemble les modules, file des touches et de la commande, image
│     └─ lib\
│        ├─ sn_text.lua        règles du pseudo et masque (Lua pur)
│        ├─ sn_config.lua      réglages (tempest.config / save_config)
│        ├─ sn_game.lua        copies du nom dans le jeu : apprentissage, réécriture, restauration
│        ├─ sn_hooks.lua       hooks de texte (GFx, arguments, retours)
│        ├─ sn_native.lua      texte poussé par le C++ (3 hooks natifs Win64, seule mémoire brute)
│        ├─ sn_lang.lua        textes du mod (8 langues)
│        ├─ sn_fonts.lua       polices Windows des fenêtres (cyrillique, CJK), chargées par tempest.queue
│        ├─ sn_keys.lua        raccourci d'ouverture : validation, conflits, saisie d'un nouveau raccourci
│        ├─ sn_alias.lua       pseudos inventés pour les autres joueurs (option)
│        ├─ sn_matchid.lua     ID de partie masqué par des astérisques (libellé lu par lang.find, jamais recopié)
│        └─ sn_ui.lua          prise en main et réglages (API ui de Tempest, style de Counter & Shop Helper)
├─ tests\
│  ├─ check_lua.py             contrôles statiques
│  ├─ make_icon.py             dessine src\icon.png (Pillow)
│  ├─ lua_tests.lua            tests hors jeu (mocks Tempest / ui / objets du jeu)
│  └─ run_lua_tests.ps1        les lance avec le Lua51.dll du jeu (32 bits)
├─ dist\                       paquets .tempest générés
├─ README.md · CHANGELOG.md · DEVELOPPEMENT.md
└─ check-version.ps1           même MAJOR.MINOR.PATCH partout
```

## Règles d'API (vérifiées par `check_lua.py`)
- API Tempest documentée, appelée directement : pas de proxy de `ui`, pas de `pcall` autour d'un appel `ui` / de dessin ni de `tempest.queue`, pas de test d'existence d'une fonction `ui`, pas de repli pour `bit`.
- Trois `pcall` seulement : l'installation de chaque hook (`sn_hooks.lua`, une native que Tempest refuse lève une erreur ; les autres s'installent quand même et la fenêtre de réglages liste ceux qui manquent), la réécriture dans le hook natif (une erreur ne doit jamais atteindre l'appel du jeu) et l'appel de la copie de chaîne du moteur (les tampons temporaires sont libérés même si elle lève).
- Pas de vérification défensive inutile : les propriétés parcourues sont des `ObjectProperty` (export `TgClient_ls.txt`), donc `:has` est appelé directement.
- Aucun chemin Scaleform ni nom d'objet deviné (`check_lua.py` refuse `GetVariableString`, `SetVariableString`, `FindScene`, `find_object`).
- Local : pas de `http`, pas de FFI, pas d'accès fichier, pas de `dump_sdk`, aucun appel de fonction du jeu qui touche au nom côté serveur. `memory.*` seulement dans `lib/sn_native.lua` (décision de l'utilisateur du 2026-12-05) : un hook sur la méthode d'invocation du film de transition et la copie de chaîne du moteur, rien d'autre. Au rechargement à chaud, l'ancien hook est retiré s'il est encore listé par `memory.hooks()` sur cette adresse.
- Les rappels de touche et de commande ne font que mettre l'action en file ; elle s'exécute à l'image suivante (fil du jeu).
- Un handler de hook ne renvoie jamais `false` (aucun appel du jeu n'est annulé).

## Versions (SemVer)
`MAJOR.MINOR.PATCH`, départ à `0.1.0`. `src/manifest.toml` est la référence ; doivent dire la même chose : `local VERSION` de `main.lua`, la section du haut de `CHANGELOG.md`, la ligne *Current version* de `README.md`, la ligne *Version* et la commande d'empaquetage de ce fichier. Les tests lisent la version dans le manifeste (aucun numéro écrit en dur dans `tests\`). PATCH = correction, MINOR = nouvelle fonction ou réglage (avant 1.0), MAJOR = 1.0.0 puis changements incompatibles.

```powershell
cd "C:\FiF Project\Mods\Paladins-8.1\Mods\Paladins-StreamNickname-8.1"
powershell -ExecutionPolicy Bypass -File .\check-version.ps1 0.1.0
```

## Tests
```powershell
cd "C:\FiF Project\Mods\Paladins-8.1\Mods\Paladins-StreamNickname-8.1"
python -I -B -X utf8 tests\check_lua.py                              # doit finir par « OK »
powershell -ExecutionPolicy Bypass -File tests\run_lua_tests.ps1     # doit finir par « Lua tests: OK »
```
`run_lua_tests.ps1` lance `tests\lua_tests.lua` avec `Binaries\Win32\Lua51.dll` du jeu (autre chemin : `-Dll` ou `PALADINS_LUA51`). Rapport complet : `%TEMP%\streamnick_lua_tests.txt`.

## Empaqueter et signer
```powershell
$T = "C:\FiF Project\Tools\TempestStudio\1.0.0-alpha.10"
$M = "C:\FiF Project\Mods\Paladins-8.1\Mods\Paladins-StreamNickname-8.1"
$K = "$env:USERPROFILE\.tempest-keys\machi-konno-v2"
$P = "$M\dist\Paladins-StreamNickname-8.1-0.6.0.tempest"
# Outil fourni avec le Launcher : Tempest refuse un paquet fait avec un outil ancien (table [build], format 3).
$C = "$env:LOCALAPPDATA\Programs\tempest-launcher-electron\resources\binaries\tempest.exe"
& $C mod pack   "$M\src" $P --key "$K.key"
& $C mod check $P   # doit dire « Up to date »
& $C mod verify $P --game-path "C:\Program Files (x86)\Steam\steamapps\common\Paladins"
```

## Règles de la revue Tempest (retour d'un modérateur, 2026-12-07)
À relire **avant chaque version** : la 0.4.0 a été refusée pour ces points, déjà reprochés à un mod précédent.
- **Coût des hooks de texte** : `GFxObject.SetText` / `SetString` (et les hooks natifs `UGFxObject::SetText` / `SetString`) passent sur **chaque** texte de l'interface : 13 appels par image dans le menu, 9 % de l'image avec le tableau des scores ouvert en 0.4.0. Chaque appel doit coûter le minimum : sortie immédiate quand rien n'est à masquer, filtre de longueur **avant** de lire le texte natif, cache des résultats (`main.lua`, `CACHE_MAX`), aucune recherche répétée sur un texte déjà vu.
- **`on_draw` jamais sans limite** : 0,12 ms par image en 0.4.0, dans tous les écrans. Le travail sur les objets du jeu se fait au plus toutes les `COPIES_EVERY` (0,25 s) ; rien quand le masquage est coupé.
- **Rien qui grandit avec la partie** : le chat n'est lu que par la fin (`CHAT_TAIL` lignes par canal), une lecture complète seulement quand le masquage démarre ou que le nom / le pseudo change.
- **Textes du jeu** : jamais recopiés dans le mod, toujours lus par l'API (`lang.find("NAME", "PALADINS_MATCH_ID")`). Un commentaire qui dit d'où un texte a été copié est un motif de refus.
- **Mesurer avant de soumettre** : `tempest_perf` (Ctrl+Shift+P) — `ms/frame`, `% frame`, `calls/s` du mod dans le menu, la sélection, en partie avec et sans `Tab`, chat long.
`check_lua.py` vérifie ces points (section « Tempest review »).

### Deuxième retour (cinnamonBE, profil de la 0.4.1 en jeu, 2026-12-07)
Relevés de l'utilisateur (Ctrl+Shift+P, sans Reset entre les états) : menu ~0,29 ms/frame (1,7 %, ~847 appels/s) masquage actif, ~0,21 ms (~236 appels/s) coupé ; sélection des champions ~0,94 ms/frame (5,5 %, pire image ~30,9 ms) ; en partie ~3255 appels/s, hooks d'adresse (`memory.hook`) à 1000–1500 appels/s chacun. Conseil du modérateur : *ne réécrire que quand le jeu change quelque chose : accrocher les événements qui reconstruisent les listes et réécrire juste après ; sinon interroger quelques fois par seconde, pas à chaque image ; toujours vérifier avec le profileur*. Réponse en 0.4.2 :
- **Seulement les hooks utiles à l'écran** : `INVOKE` (carte de chargement) retiré dès que la partie a commencé (le contrôleur a un pion), remis au monde suivant ; avec seulement « Masquer l'ID de partie », seuls les 5 hooks de texte GFx et `SetText` / `SetString` natifs.
- **Chat par événement** : `AddChatMsg` / `AddLocalChatMsg` déclenchent la relecture des copies du chat à la passe suivante ; passe de secours toutes les 2 s (au lieu de 0,25 s).
- **Copies du nom (données UI, PRI)** : remplies par le code natif, sans événement script (UIData_Match, UIHudScoreboard n'ont pas de fonction script, vérifié dans `TgClient_ls.txt`) : elles restent interrogées, 4 fois par seconde au plus.
- **Hooks natifs** : sortie avant `pcall` quand rien n'est à masquer, plus de table créée par appel, longueur lue avant le pointeur.
- **Bug de l'ID de partie** (cases décochées puis recochées en pleine partie : numéro visible, même après Tab ou Échap) : le tableau des scores est construit par le C++ qui pose le texte à ses propres moments, pas à chaque ouverture de Tab ; au retour de l'option, rien ne réécrivait le texte déjà affiché (et l'option dépendait à tort de « Masquer mon nom »). Correction : les hooks retiennent l'objet GFx qui a montré l'ID (mémoire seulement, 4 au plus, oubliés au monde suivant) ; chaque changement d'option le remasque (ou rend le numéro) à l'image suivante, puis 4 vérifications par seconde tant que l'option est active.

### Mesure de la 0.4.2 et correctifs 0.4.3 (2026-12-07)
Relevés (tout coché / tout décoché) : menu 0,196 / 0,095 ms ; sélection 0,179 / 0,092 ms ; partie Tab fermé 0,197 / 0,099 ms ; **partie Tab ouvert 0,575 ms (3,5 %, ~1648 appels/s), deux hooks d'adresse à ~8400 et ~7700 appels/s**, et l'ID **toujours visible** (`987654321`).
- **Cause de l'ID visible** (trouvée dans `Paladins.exe`, lecture seule) : le tableau des scores cherche le champ `MatchIDTF`, formate le message 804888 (`PALADINS_MATCH_ID`) dans la langue du jeu, puis passe par un utilitaire (RVA `0xc36680`) qui appelle `UGFxObject::SetText` (`0xc342a0`, accroché) sur le champ texte `tf`. Le hook voyait donc bien le texte, mais le libellé était lu par `lang.find` dans la langue **par défaut de Tempest** (argument `-language=`, sinon INT) : en français, « ID partie : … » ne correspondait à rien. Correctif : `MatchId.setup(lang.find, { L.game_code(), "INT" })`, langue du moteur (`GetLanguage`). Probablement déjà la vraie cause du « bug de bascule » de la 0.4.1.
- **Coût Tab ouvert** : le tableau remet tous ses textes à chaque image (~140 appels par image et par hook). En partie, seul `SetText` natif reste (l'ID) ; `SetString` et `INVOKE` seulement dans les menus avec le masquage des noms.

### Mesure de la 0.4.3 et correctif 0.4.4 (2026-12-07)
0.4.3 en jeu : ID masqué en français (log `match ID label: from the game's localization, FRA`). Tab fermé ~0,12–0,14 ms/frame (~190–270 appels/s) ; **Tab ouvert ~0,259 ms/frame (1,6 %, ~7650 appels/s)**, dont le hook d'adresse `SetText` ~0,152 ms (~7590 appels/s).
- Les appels sont ceux du jeu (le tableau remet chaque case à chaque image) : on ne peut les réduire qu'en retirant le hook, ce qui laisserait l'ID apparaître entre deux passes. On réduit le coût **par appel** :
  - filtre de longueur : nom = sa longueur ; ID = plus court libellé de la localisation + `MIN_DIGITS` (15 en anglais, 17 en français) au lieu de 6 ;
  - `skip()` en tête du hook natif, avant `pcall` : un appel ignoré = `memory.readable` + `memory.read_i32`.
- Conséquence : un ID mémorisé affiché **seul** (sans libellé) dans un texte natif de moins de 15 caractères n'est plus masqué par le hook natif (les hooks d'événement le masquent toujours).

### Mesure de la 0.4.4 (2026-12-07, Ctrl+Shift+P après Reset)
| En partie | Mod | Hook d'adresse `SetText` |
|---|---|---|
| `Tab` ouvert | 0,097 ms/frame (0,6 %, pire 0,75), 7527 appels/s | 0,085 ms (0,5 %, pire 0,39), 7467 appels/s |
| `Tab` fermé | 0,028 ms/frame (0,2 %, pire 0,38), 369 appels/s | 0,018 ms (0,1 %, pire 0,18), 249 appels/s |

`Tab` ouvert : 0,259 → 0,097 ms/frame par rapport à la 0.4.3 (−63 %). L'ID reste masqué (`ID partie : **********`). Les appels/s sont ceux du jeu (le tableau remet ses cases à chaque image) et restent tant que le hook est posé.

## Règle permanente pour TOUS les mods Tempest / Paladins (2026-12-07)
1. **Documentation officielle d'abord** : relire https://docs.lowrezstudio.com/ et https://docs.lowrezstudio.com/mods/introduction (et les pages API utiles : `lua/api/tempest`, `lua/concepts`, `lua/api/memory`, `lua/limitations`) avant de coder. La doc ne décrit pas le profileur ni de critères de performance : la revue les applique quand même.
2. **FPS et profileur d'abord** : jamais d'interrogation ou de parcours à chaque image (`SetText`, `SetString`, `on_draw`, hooks mémoire) ; préférer les hooks d'événement et réécrire juste après ; toute interrogation limitée à quelques Hz, avec sortie immédiate et cache ; ne poser que les hooks dont l'écran a besoin. **Vérifier avec Ctrl+Shift+P** (bouton Reset entre chaque état) : menu principal, sélection des champions, en partie `Tab` fermé puis ouvert.
3. **Textes du jeu** : toujours `lang.find(...)` avec une valeur de repli, **en passant la langue du moteur** (`GetLanguage`) : la langue par défaut de Tempest est l'argument `-language=`, sinon INT ; jamais de texte du jeu recopié.
4. **Avant toute modification** : relire les règles de revue enregistrées (cette section, la note du Vault « Règles de la revue Tempest », la mémoire `tempest-revue-regles`) et les retours de modérateurs précédents.

## À valider en jeu
1. `%TEMP%\tempest-scripting.log` : `[streamnick] loaded v0.1.0 …`, puis à l'activation `hooks: 13 of 13 active` (sinon une ligne `hook not available: …` par hook refusé) et `account name found (1 this session)` ; **aucune ligne ne doit contenir le nom du compte**.
2. Premier lancement : la prise en main s'affiche, la souris est libérée à la fermeture.
3. Menu principal / en-tête de profil, groupe : le pseudo à la place du nom.
4. Sélection des champions et écran de chargement : le pseudo sur ta carte ; les autres joueurs inchangés (option « Remplacer le pseudo des autres joueurs » coupée).
5. En partie : `Tab`, barres d'équipe, fil des éliminations, chat (le tien et un message qui cite ton nom).
6. Fin de partie : tableau des scores.
7. Désactivation (`Ctrl+Shift+N`) : le vrai nom revient dans les écrans ouverts ; aucune trace après redémarrage du jeu.
8. Coût : `tempest_perf` (Ctrl+Shift+P), **Reset entre chaque état**, environ 10 s par état — relever `ms/frame`, `% frame` et `calls/s` du mod dans le menu (masquage actif, puis coupé), en sélection, en partie `Tab` fermé puis ouvert, et avec un long chat (voir « Règles de la revue Tempest »). En partie, le log doit dire `match started: loading screen hook removed` et le hook `INVOKE` ne doit plus apparaître.
10. ID de partie : en partie, décocher les trois cases puis les recocher (dans les deux ordres) : le numéro réapparaît quand « Masquer l'ID de partie » est décochée et redevient des astérisques à l'image suivante quand elle est recochée, sans rouvrir `Tab`.
11. Accueil (0.4.5), sans ouvrir l'onglet Groupe : activer le masquage, changer de pseudo, couper le masquage ; la carte en bas à droite doit suivre à chaque fois, tout de suite.
12. Autres joueurs (0.5.0), option activée au menu : sélection des champions (aucun vrai nom, même un instant), carte 5v5, `Tab`, barres d'équipe, noms au-dessus des personnages, fil des éliminations, chat, fin de partie ; un joueur garde le même pseudo partout ; la sourdine depuis `Tab` agit sur le bon joueur ; coût au profileur `Tab` ouvert et fermé.
13. 0.5.1 : historique du profil (IDs en astérisques), détail d'un match passé, liste d'amis, groupe, invitation reçue (pseudos inventés). Le log doit dire `home screen card: 3` champs ou plus, jamais 0 au menu.
14. 0.6.0, en groupe : donner un pseudo au membre 1 ; vérifier l'onglet Groupe, la sélection, la carte 5v5, `Tab`, le chat et le fil des éliminations ; à 3 joueurs ou plus, vérifier que les numéros suivent l'ordre affiché ; vider la case.
9. Relever chaque écran qui montre encore le vrai nom (capture sans nom visible, ou description) : il passera par une donnée native non couverte.

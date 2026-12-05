# Fiche récap — Stream Nickname (mod Tempest pour Paladins) : conformité aux règles de Tempest

## Ce que je te demande (consigne pour l'IA qui lit cette fiche)
Vérifie si le mod décrit ci-dessous est **autorisé ou non** par la documentation et le règlement de **Tempest** (projet LowRezStudio). Pour chaque point :
1. Cite la règle ou la page exacte (lien + passage). Si tu ne trouves pas de règle, écris « aucune règle trouvée » : n'invente pas.
2. Sépare bien trois choses : (a) les règles de Tempest / LowRezStudio, (b) les règles des serveurs utilisés (officiels Hi-Rez ou communautaires Tempest), (c) les conditions d'utilisation de Paladins / Hi-Rez.
3. Termine par un verdict pour chaque cas : **usage privé** (mod installé seulement chez moi) et **publication** (mod partagé dans le dépôt / launcher Tempest). Verdicts possibles : autorisé · autorisé sous conditions (lesquelles) · interdit · inconnu.

Sources à consulter en priorité :
- Dépôt GitHub : https://github.com/LowRezStudio/Tempest (README, licence, CONTRIBUTING, règles du dépôt de mods)
- Documentation / FAQ : https://docs-3qv.pages.dev/tempest/faq (et le reste de cette documentation, en particulier les pages sur Tempest Scripting, l'API Lua, l'API `memory`, la publication de mods)
- Le wiki et le Discord liés depuis le README, s'ils sont publics.

## Le mod en bref
| Élément | Valeur |
|---|---|
| Nom / identifiant | Stream Nickname — `paladins-streamnickname-81` |
| Version | 0.3.3 (2026-12-05) |
| Jeu | Paladins, client 8.1.5839.0, Windows 64 bits |
| Type | Mod Lua pour **Tempest Scripting** (dépendance `tempest-scripting>=1.1.0`), paquet `.tempest` signé |
| But | Afficher **sur mon propre écran** un pseudo à la place de mon nom de compte et de mon nom Steam, pour streamer ou partager mon écran sans révéler mon compte |
| Diffusion | Pas encore publié (usage privé pour l'instant) |

## Ce que fait le mod (techniquement)
Tout se passe **dans mon client, sur mon PC**. Seul **mon propre nom** est remplacé ; les noms des autres joueurs ne sont jamais modifiés.

1. **Copies locales du nom (réflexion UnrealScript de Tempest).** Le mod réécrit, dans la mémoire du client, les copies d'affichage de mon nom : données d'interface (`UIDataPlayer.m_sName`, `UIData_MatchMember.m_sName`), et les champs côté client de mon `PlayerReplicationInfo` (`PlayerName`, `c_PlayerNameWithTag`). Ces champs sont répliqués serveur → client ; le client ne les renvoie pas. Les originaux sont gardés en mémoire et remis quand on désactive le masquage.
2. **Hooks d'événements Tempest (`tempest.before` / `tempest.on`)** sur des fonctions UnrealScript qui affichent du texte : `GFxObject.SetString`, `SetText`, `SetElementString`, `SetElementMemberString`, `GFxMoviePlayer.SetVariableString`, `TgGameDC_Chat.AddChatMsg`, `AddKillAlert`, `AddAssistAlert`, et des fonctions qui renvoient un nom à afficher (`GetPlayerNameForMsgDisplay`, `GetPlayerNameForRender`, `TgRepInfo_TaskForce.GetPlayerName`, `UIGameMoviePlayer.GetPlayerDisplayName`). Le mod modifie seulement le **texte** passé ou renvoyé ; il n'annule jamais un appel.
3. **Aucun champ Scaleform lu ou écrit par chemin** (retiré en 0.3.1) : le texte que le C++ pousse dans les menus passe par les hooks natifs du point 4.
4. **Trois hooks mémoire natifs (depuis 0.3.2, reliés au réglage « copies du jeu »)**, pour le texte que le jeu pousse dans Scaleform depuis son code C++ sans passer par un script (menu principal, groupe, sélection des champions, chat, carte de l'écran de chargement 5v5) :
   - `memory.scan` : recherche de quatre signatures d'octets dans l'exécutable (chacune doit correspondre exactement une fois, sinon aucun hook n'est installé).
   - `memory.hook` sur `UGFxObject::SetText`, `UGFxObject::SetString` (le côté C++ des natives GFx) et la méthode qui transmet `asc_SetFriend` / `asc_SetEnemy` / `asc_PlayerReady` au film de l'écran de chargement. Avant que l'appel continue, un texte qui contient mon nom est remplacé par le même texte avec mon pseudo. Tout ou rien : un hook refusé retire les autres.
   - `memory.call` de la copie de chaîne du moteur (`FString::operator=`) pour écrire le nouveau texte avec l'allocateur du jeu ; `memory.alloc` / `memory.free` pour deux petits tampons temporaires.
   - Lectures avec `memory.read_*` / `memory.readable` sur ces seuls arguments, bornées (1024 caractères par texte, 32 arguments par appel). Aucune autre écriture en mémoire.
5. **Une fenêtre de réglages** (API `ui` de Tempest, 8 langues, polices Windows chargées par `ui.add_font` depuis `tempest.queue`, aucune police embarquée) et un fichier de réglages via `tempest.config` / `tempest.save_config` (pseudo, langue, raccourci et 3 interrupteurs ; jamais le nom du compte).

## Ce que le mod ne fait pas
- **Aucun avantage en jeu** : ne touche ni au gameplay, ni aux dégâts, ni à la visée, ni à la vision, ni aux informations sur les adversaires.
- **Rien n'est envoyé** : pas de réseau (`http`), aucune fonction qui envoie quelque chose au serveur. Seule fonction du jeu appelée en plus de la copie de chaîne : `LocalPlayer.GetNickname` (lecture seule, pour connaître le nom Steam).
- **Aucun fichier du jeu modifié**, pas d'accès fichier hors de son propre fichier de réglages (seule exception : les polices de Windows lues par `ui.add_font` pour les fenêtres), pas de FFI, pas de `dump_sdk`.
- **Pas d'usurpation** : les autres joueurs, le serveur, les replays et les streams des autres voient toujours mon vrai pseudo.
- Pas de contournement d'anti-triche, pas de déblocage de contenu payant, pas de monétisation.

## Points qui peuvent poser question
- Utilisation de l'API **`memory`** (scan de signatures, hook d'une fonction native, appel d'une fonction du moteur). Cette API fait partie de l'API officielle de Tempest Scripting (documentée dans `types/tempest.d.lua`), et d'autres mods distribués par le launcher Tempest l'utilisent déjà (par exemple « While You Wait », qui hooke et appelle des fonctions natives du même écran de chargement 5v5, et « Unblock Me »).
- Réécriture **locale** d'une propriété répliquée (`PlayerReplicationInfo.PlayerName`) : effet d'affichage seulement, mais c'est une modification de l'état du client.
- Le mod peut être utilisé sur les serveurs où l'on joue avec Tempest : préciser si les règles diffèrent selon le type de serveur.

## Questions précises
1. Les règles de Tempest / LowRezStudio autorisent-elles l'API `memory` (`scan`, `hook`, `call`, `alloc`) dans un mod **privé** ? Et dans un mod **publié** ?
2. Existe-t-il une liste de catégories de mods interdites (triche, avantage compétitif, usurpation, contenu payant…) ? Ce mod entre-t-il dans l'une d'elles ?
3. La modification locale de l'affichage du nom du joueur (sans effet côté serveur) est-elle autorisée ?
4. Y a-t-il des exigences pour publier un mod (signature, revue, licence, description obligatoire, déclaration des hooks mémoire) ?
5. Les règles diffèrent-elles entre serveurs officiels Hi-Rez et serveurs communautaires Tempest ?
6. Que disent les conditions d'utilisation de Paladins / Hi-Rez sur les modifications du client ? (à séparer des règles de Tempest)

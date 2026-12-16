"""Offline static checks of Stream Nickname (no Lua interpreter needed).

    python -I -B -X utf8 tests/check_lua.py
Checks:
  - structure of every src/scripts/**/*.lua (blocks and brackets balanced, strings closed)
  - sn_lang.lua: the 8 languages with the same keys and format arguments, each in the characters
    of its script (Latin-1; + Cyrillic for ru; + CJK for zh / ja / ko, drawn by sn_fonts.lua), no
    English sentence left in a translated table, no lone '%', and every key the code uses exists
  - the documented Tempest API used directly: no `ui` proxy, no pcall around ui / draw calls or
    tempest.queue, no "does this ui function exist?" test, no `bit` fallback, no "has it a has?"
    test on a reflection object; five pcalls only (event and native hook installation, the native
    hooks' rewrite, the engine string copy, the windows' theme)
  - no game data written in the code: no Scaleform path (GetVariableString / SetVariableString /
    FindScene) and no object looked up by a guessed name (tempest.find_object)
  - packaged files: icon.png, LICENSE, README.md next to the manifest
  - local only: no network (http), no raw memory outside lib/sn_native.lua, no FFI, no file access, no SDK dump, no game
    function call that could reach the server (SetName / ServerChangeName / SetPlayerName)
  - privacy: no log, toast or window text built from the learnt account name (S.names)
  - manifest: id, name, dependency on tempest-scripting>=1.1.0, and the same version as main.lua
  - the dev probe (../Paladins - Stream Nickname Probe): same Tempest rules, file access only in its
    Export diagnostic module, every exported line redacted, window, button and version present
Exit code 0 = OK.
"""
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, ".."))
SRC = os.path.join(ROOT, "src", "scripts")
errors = []


def err(msg):
    errors.append(msg)


def read(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


# ------------------------------------------------------------------ structure
def strip(src, name):
    """Code without comments and with every string emptied (keeps line breaks)."""
    out, i, n = [], 0, len(src)
    while i < n:
        if src.startswith("--", i):
            m = re.match(r"--\[(=*)\[", src[i:])
            if m:
                j = src.find("]" + m.group(1) + "]", i)
                end = n if j < 0 else j + len(m.group(1)) + 2
                out.append("\n" * src.count("\n", i, end))
                i = end
            else:
                j = src.find("\n", i)
                i = n if j < 0 else j
            continue
        m = re.match(r"\[(=*)\[", src[i:])
        if m:
            j = src.find("]" + m.group(1) + "]", i)
            end = n if j < 0 else j + len(m.group(1)) + 2
            out.append(' "" ' + "\n" * src.count("\n", i, end))
            i = end
            continue
        c = src[i]
        if c in "\"'":
            j = i + 1
            while j < n and src[j] != c:
                if src[j] == "\\":
                    j += 1
                elif src[j] == "\n":
                    err(f"{name}: chaîne non fermée ligne {src.count(chr(10), 0, i) + 1}")
                    break
                j += 1
            out.append(' "" ')
            i = j + 1
            continue
        out.append(c)
        i += 1
    return "".join(out)


def structure(name, code):
    stack = []
    for ln, line in enumerate(code.split("\n"), 1):
        for tok in re.findall(r"[A-Za-z_]\w*|[(){}\[\]]", line):
            if tok in ("function", "if", "do", "repeat", "(", "{", "["):
                stack.append((tok, ln))
            elif tok in ("end", "until", ")", "}", "]"):
                want = {"end": ("function", "if", "do"), "until": ("repeat",), ")": ("(",), "}": ("{",),
                        "]": ("[",)}[tok]
                if not stack or stack[-1][0] not in want:
                    err(f"{name}:{ln}: '{tok}' inattendu (ouvert : {stack[-1] if stack else None})")
                    return
                stack.pop()
    for o, ln in stack:
        err(f"{name}:{ln}: '{o}' jamais fermé")


FILES = {}
for root, _, files in os.walk(SRC):
    for f in sorted(files):
        if f.endswith(".lua"):
            path = os.path.join(root, f)
            name = os.path.relpath(path, SRC).replace("\\", "/")
            FILES[name] = read(path)
            structure(name, strip(FILES[name], name))

EXPECTED = {"main.lua", "lib/sn_text.lua", "lib/sn_config.lua", "lib/sn_game.lua", "lib/sn_hooks.lua",
            "lib/sn_lang.lua", "lib/sn_ui.lua", "lib/sn_native.lua", "lib/sn_fonts.lua", "lib/sn_keys.lua",
            "lib/sn_matchid.lua", "lib/sn_alias.lua"}
for missing in sorted(EXPECTED - set(FILES)):
    err(f"fichier manquant : src/scripts/{missing}")
for extra in sorted(set(FILES) - EXPECTED):
    err(f"fichier Lua inattendu : src/scripts/{extra} (le mod reste limité à ses 12 fichiers Lua)")

# ------------------------------------------------------------------ texts
lang = FILES.get("lib/sn_lang.lua", "")
tables = {}
for m in re.finditer(r"^L\.(\w+) = \{(.*?)^\}", lang, re.S | re.M):
    tables[m.group(1)] = {k: v for k, v in re.findall(r'^\s*(\w+) = "((?:[^"\\]|\\.)*)",', m.group(2), re.M)}
LANGS = ["en", "fr", "de", "it", "ru", "zh", "ja", "ko"]
if sorted(tables) != sorted(LANGS):
    err(f"sn_lang.lua : langues trouvées {sorted(tables)}, attendu {LANGS}")
en = tables.get("en", {})
config = FILES.get("lib/sn_config.lua", "")
if f'C.LANGUAGES = {{ "auto", {", ".join(chr(34) + l + chr(34) for l in LANGS)} }}' not in config:
    err("sn_config.lua : C.LANGUAGES doit lister auto puis les 8 langues")


def script_ok(code, c):
    o = ord(c)
    if o <= 0xFF or 0x2000 <= o <= 0x206F:   # Latin-1 and general punctuation: every font set
        return True
    if code == "ru":
        return 0x400 <= o <= 0x4FF
    if code in ("zh", "ja", "ko"):
        return o >= 0x2E80                   # CJK, kana, Hangul, full-width forms (sn_fonts.lua)
    return False


# the same text as English is allowed only for these keys (the mod's name, "Auto (%s)", "Status")
SAME_AS_EN = {"title_settings", "lang_auto", "status_h"}


def spec(s):
    return re.findall(r"%[-0-9.]*[sd]", s.replace("%%", ""))


for code, keys in tables.items():
    for k in sorted(set(en) ^ set(keys)):
        err(f"sn_lang.lua : clé {k} absente de [{code}] ou de [en]")
    for k, v in keys.items():
        bad = [c for c in v if not script_ok(code, c)]
        if bad:
            err(f"[{code}] {k} : caractères hors de l'écriture de la langue {bad}")
        if code != "en" and v == en.get(k) and k not in SAME_AS_EN:
            err(f"[{code}] {k} : texte resté en anglais")

# Wording: the account's name the others still see is the "real username" ("vrai pseudo"), never the
# "real name" ("vrai nom"), in the windows, the READMEs and the submission texts.
WORDING = {"en": r"\breal (?:account )?name\b", "fr": r"\bvrai nom\b"}
for code, pat in WORDING.items():
    for k, v in tables.get(code, {}).items():
        if re.search(pat, v, re.I):
            err(f"[{code}] {k} : « real name » / « vrai nom » au lieu de « real username » / « vrai pseudo »")
for doc in ("src/README.md", "README.md", "SOUMISSION - Tempest.md"):
    text = read(os.path.join(ROOT, doc))
    for m in re.finditer(r"\breal (?:account )?name\b|\bvrai nom\b", text, re.I):
        err(f"{doc}:{text.count(chr(10), 0, m.start()) + 1} : « {m.group(0)} » au lieu de « real username » / « vrai pseudo »")
for k in ("set_h", "key_label", "key_change", "key_default", "key_press", "key_saved", "key_reserved"):
    if k not in en:
        err(f"sn_lang.lua : clé {k} de la section Paramètres absente")
        if re.search(r"%(?![-0-9.]*[sd])", v.replace("%%", "")):
            err(f"[{code}] {k} : '%' isolé (écrire %%, chaque texte passe par string.format)")
        if k in en and spec(v) != spec(en[k]):
            err(f"[{code}] {k} : arguments {spec(v)} au lieu de {spec(en[k])}")

code_all = "\n".join(v for k, v in FILES.items() if k != "lib/sn_lang.lua")
used = {k for k in re.findall(r'\bL\.t\("(\w+)"', code_all) if not k.endswith("_")}   # "err_" .. why: below
used |= {"err_" + why for why in ("empty", "chars", "long")}   # L.t("err_" .. why), why from Text.validate
for k in sorted(used - set(en)):
    err(f"clé de texte utilisée mais absente de sn_lang.lua : {k}")
for k in sorted(set(en) - used):
    err(f"clé de texte jamais utilisée : {k}")

# ------------------------------------------------------------------ API rules, local only, privacy
FORBIDDEN = {
    r"\bG\.ui\b|\bRAW\[|local\s+ui\s*=": "proxy de la table ui",
    r"pcall\(\s*(ui|dl)\.": "pcall autour d'un appel ui",
    r"pcall\(\s*tempest\.queue": "pcall autour de tempest.queue",
    r"\b(?:if|and|or|not)\s+ui\.[a-z_]+\s*(?:then|and|or|\))": "test d'existence d'une fonction ui",
    r"\bbit\s*=|\bbit\s+or\b|\bbit\s*\)\s*or\b": "repli pour bit",
    r"load\s*\(|\bloadstring\b|\bdofile\b": "load( / loadstring / dofile (signalé par l'analyse de Tempest, même dans un commentaire)",
    r"\bhttp\.": "réseau (http)", r"\bmemory\.": "mémoire brute", r"\bui\.C\b|\bffi\b": "FFI",
    r"\bio\.|\bos\.(?:execute|remove|rename|getenv)": "accès fichier / système",
    r"\bdump_sdk\b|\bgame_dir\b": "dump du SDK / fichiers du jeu",
    r":\s*(?:SetName|ServerChangeName|SetPlayerName|ServerSetName)\s*\(": "appel du jeu qui touche au nom côté serveur",
    r"(?:tempest\.)?\b(?:log|toast)\([^\n]*S\.(?:names\[|others\[|aliases)": "un nom de joueur écrit dans le journal ou un toast",
    # (the only child allowed: the text field of a name clip that a script property gives, G.home_slots)
    r":\s*(?:(?:GetVariableString|SetVariableString|FindScene)\s*\(|GetObject\s*\((?!\"TF\"\)))": "chemin Scaleform codé en dur",
    r"\btempest\.find_object\b": "objet cherché par un nom deviné",
    r"\b\w+\.has\s+and\b|\b\w+\.(?:GetObject|is_a)\s+and\b": "vérification défensive (la méthode existe déjà)",
    r"ui\.[a-z_]+\([^\n]*S\.names\[": "le nom du compte affiché dans une fenêtre",
}
# Raw memory: only lib/sn_native.lua, the native text hooks (signatures checked at load, bounded
# reads, the engine's own string copy). Nowhere else.
RAW_MEMORY_OK = {"lib/sn_native.lua"}
for name, text in FILES.items():
    for pat, what in FORBIDDEN.items():
        if what == "mémoire brute" and name in RAW_MEMORY_OK:
            continue
        for m in re.finditer(pat, text):
            err(f"{name}:{text.count(chr(10), 0, m.start()) + 1}: {what} ({m.group(0).strip()})")
    for m in re.finditer(r"\bpcall\s*\(", text):
        line = text[text.rfind("\n", 0, m.start()) + 1:text.find("\n", m.start())]
        # five protected calls only: each event hook's installation (Tempest raises for a native it
        # refuses), each native hook's installation (all or nothing), the native hooks' work (an error
        # there must never reach the game's own call), the engine string copy (the temporary
        # buffers are released even when it raises) and the windows' theme (colours popped even when
        # a window raises)
        if not ((name == "lib/sn_hooks.lua" and "pcall(set, e.h.spec" in line)
                or (name == "lib/sn_native.lua" and "pcall(memory.hook, st.fn[target], function(_, this, a, b)" in line)
                or (name == "lib/sn_native.lua" and "pcall(N.rewrite, st, target, mask, this, a, b, text)" in line)
                or (name == "lib/sn_native.lua" and "pcall(memory.call, fn, dst, tmp)" in line)
                or (name == "lib/sn_ui.lua" and "local ok, err = pcall(fn)" in line)):
            err(f"{name}:{text.count(chr(10), 0, m.start()) + 1}: pcall hors de l'installation des hooks")

hooks = FILES.get("lib/sn_hooks.lua", "")
for m in re.finditer(r'spec = "([^"]+)"', hooks):
    if not re.fullmatch(r"(GFxUI|TgClient|TgGame|Engine)\.\w+\.\w+", m.group(1)):
        err(f"sn_hooks.lua : spec « {m.group(1)} » pas de la forme Paquet.Classe.Fonction")
if re.search(r"return\s+false", hooks):
    err("sn_hooks.lua : un handler qui renvoie false annulerait l'appel du jeu")

# ------------------------------------------------------------------ manifest and version
manifest = read(os.path.join(ROOT, "src", "manifest.toml"))
mv = re.search(r'^version = "(\d+\.\d+\.\d+)"$', manifest, re.M)
lv = re.search(r'^local VERSION = "(\d+\.\d+\.\d+)"$', FILES.get("main.lua", ""), re.M)
if not mv:
    err("manifest.toml : version MAJOR.MINOR.PATCH introuvable")
if not lv:
    err("main.lua : local VERSION introuvable")
if mv and lv and mv.group(1) != lv.group(1):
    err(f"version : manifest {mv.group(1)}, main.lua {lv.group(1)}")
for want in ('id = "paladins-streamnickname-81"', 'name = "Stream Nickname"', '"tempest-scripting>=1.1.0"',
             'icon = "icon.png"'):
    if want not in manifest:
        err(f"manifest.toml : {want} manquant")
for need in ("icon.png", "LICENSE", "README.md"):
    if not os.path.isfile(os.path.join(ROOT, "src", need)):
        err(f"src/{need} manquant (empaqueté avec le mod)")

# ------------------------------------------------------------------ dev probe (StreamNickname-Probe-8.1)
# Dev only, never published, but the same Tempest rules: ui called directly (its window), no pcall around
# ui / draw calls or tempest.queue, no bit fallback, no network or raw memory. File access only in
# lib/probe_capture.lua (Export diagnostic), and everything it writes goes through redact_line first.
PROBE = os.path.normpath(os.path.join(ROOT, "..", "Paladins - Stream Nickname Probe", "src"))
PROBE_FILES = {}
if not os.path.isdir(PROBE):
    err(f"sonde introuvable : {PROBE}")
else:
    for root, _, files in os.walk(os.path.join(PROBE, "scripts")):
        for f in sorted(files):
            if f.endswith(".lua"):
                path = os.path.join(root, f)
                name = "probe/" + os.path.relpath(path, os.path.join(PROBE, "scripts")).replace("\\", "/")
                PROBE_FILES[name] = read(path)
                structure(name, strip(PROBE_FILES[name], name))
    for need in ("probe/main.lua", "probe/lib/probe_capture.lua", "probe/lib/probe_props.lua"):
        if need not in PROBE_FILES:
            err(f"fichier de la sonde manquant : {need}")
    PROBE_RULES = {
        r"\bG\.ui\b|\bRAW\[|local\s+ui\s*=": "proxy de la table ui",
        r"pcall\(\s*(ui|dl)\.": "pcall autour d'un appel ui",
        r"pcall\(\s*tempest\.queue": "pcall autour de tempest.queue",
        r"\b(?:if|and|or|not)\s+ui\.[a-z_]+\s*(?:then|and|or|\))": "test d'existence d'une fonction ui",
        r"\bbit\s*=|\bbit\s+or\b|\bbit\s*\)\s*or\b": "repli pour bit",
        r"\bhttp\.": "réseau (http)", r"\bmemory\.": "mémoire brute", r"\bui\.C\b|\bffi\b": "FFI",
        r":\s*(?:SetName|ServerChangeName|SetPlayerName|ServerSetName)\s*\(": "appel du jeu qui touche au nom côté serveur",
    }
    for name, text in PROBE_FILES.items():
        for pat, what in PROBE_RULES.items():
            for m in re.finditer(pat, text):
                err(f"{name}:{text.count(chr(10), 0, m.start()) + 1}: {what} ({m.group(0).strip()})")
        if name != "probe/lib/probe_capture.lua":
            for m in re.finditer(r"\bio\.|\bos\.(?:execute|remove|rename|getenv)", text):
                err(f"{name}:{text.count(chr(10), 0, m.start()) + 1}: accès fichier hors de probe_capture.lua ({m.group(0)})")
    pmain = PROBE_FILES.get("probe/main.lua", "")
    for want, what in (
        (r"Capture\.read_log\([^,]+,\s*redact_line\)", "les lignes du journal passent par redact_line"),
        (r"Capture\.build\(info,\s*redact_line\)", "le rapport passe par redact_line"),
        (r'ui\.window\("Stream Nickname Probe###snprobe"', "fenêtre de la sonde"),
        (r'ui\.button\("Export diagnostic"', "bouton Export diagnostic"),
        (r'ui\.InputTextFlags\.ReadOnly', "chemin du fichier affiché en lecture seule (copiable)"),
        (r'"Ctrl\+Shift\+F12"', "raccourci de la fenêtre"),
        (r"ui\.capture\(P\.ui_open\)", "souris rendue au jeu à la fermeture"),
    ):
        if not re.search(want, pmain):
            err(f"probe/main.lua : {what} manquant ({want})")
    if re.search(r"tempest\.(?:log|toast)\([^\n]*(?:S\.names|sn\.names)\[", pmain):
        err("probe/main.lua : un nom de compte appris écrit tel quel dans le journal")
    pman = read(os.path.join(PROBE, "manifest.toml"))
    pmv = re.search(r'^version = "(\d+\.\d+\.\d+)"$', pman, re.M)
    plv = re.search(r'^local VERSION = "(\d+\.\d+\.\d+)"$', pmain, re.M)
    if not (pmv and plv and pmv.group(1) == plv.group(1)):
        err(f"sonde : version du manifeste {pmv and pmv.group(1)} ≠ main.lua {plv and plv.group(1)}")
    if 'id = "streamnickname-probe-81"' not in pman:
        err('sonde : id = "streamnickname-probe-81" manquant')

# ------------------------------------------------------------------ Tempest review (2026-12-07)
# The match ID label comes from the game's localization through the API, never from the mod's text.
mid = FILES.get("lib/sn_matchid.lua", "")
main = FILES.get("main.lua", "")
if 'M.KEY = "PALADINS_MATCH_ID"' not in mid or 'find("NAME", M.KEY, code)' not in mid:
    err('lib/sn_matchid.lua : le libellé doit venir de lang.find("NAME", "PALADINS_MATCH_ID")')
if "MatchId.setup(lang.find, { id_language, \"INT\" })" not in main or "local id_language = L.game_code()" not in main:
    err("main.lua : MatchId.setup(lang.find) dans la langue du moteur manquant")
# (the only byte escape allowed: the no-break space, C2 A0, that may follow a label)
if re.search(r"\\(?:1[2-9]\d|2[0-5]\d)", mid.replace("\\194\\160", "")) or re.search(r"[^\x00-\x7f]", mid):
    err("lib/sn_matchid.lua : texte non ASCII (traduction du jeu recopiée ?)")
if re.search(r"Lang_\w+\.json|partie|partida|Match-ID", mid):
    err("lib/sn_matchid.lua : traduction ou fichier de langue du jeu cité")
# Cost: the hooks and the frame never do unbounded work.
for want, what in (
    (r"local hit = A\.cache\[s\]", "main.lua : cache des textes masqués"),
    (r"if not A\.active or type\(s\) ~= \"string\" then return s, false, false end", "main.lua : sortie immédiate du masque quand rien n'est à masquer"),
    (r"if t >= A\.next_pass then\s+A\.next_pass = t \+ COPIES_EVERY", "main.lua : passe sur les copies limitée à COPIES_EVERY"),
    (r"Game\.chat_slots\(pc, \(not A\.all_due\) and CHAT_TAIL or nil\)", "main.lua : chat lu par la fin (CHAT_TAIL)"),
):
    if not re.search(want, main):
        err(what + " manquant")
nat = FILES.get("lib/sn_native.lua", "")
if "if st.min_units == math.huge then return end" not in nat or "if not text then return end" not in nat or "num - 1 < (min or 1)" not in nat:
    err("lib/sn_native.lua : filtre de longueur avant lecture du texte manquant")
# Tempest review (2026-12-07, profiler in a match): polling a few times a second at most, event hooks
# rather than polling, only the hooks the screen needs, the match ID hidden again after a switch.
every = re.search(r"local COPIES_EVERY = ([\d.]+)", main)
if not every or float(every.group(1)) < 0.25:
    err("main.lua : COPIES_EVERY absent ou plus de 4 passes par seconde")
chat_every = re.search(r"local CHAT_EVERY = ([\d.]+)", main)
if not chat_every or float(chat_every.group(1)) < 1:
    err("main.lua : le chat doit suivre AddChatMsg (on_chat), avec une passe de secours d'1 s au moins")
for want, what in (
    (r"A\.chat_due = true", "main.lua : relecture du chat déclenchée par l'événement AddChatMsg"),
    (r"if h\.chat then o\.on_chat\(\) end", "lib/sn_hooks.lua : AddChatMsg signale la nouvelle ligne"),
    (r"local menus = \(copies and not S\.in_match\) or nil", "main.lua : hooks natifs des menus retirés en match"),
    (r"A\.ids_due = true", "main.lua : ID de partie remasqué après un changement d'option"),
):
    if not re.search(want, main + FILES.get("lib/sn_hooks.lua", "")):
        err(what + " manquant")
# refresh_ids (GetText on the scoreboard) only from the throttled pass, never from frame() itself
frame_body = main[main.find("local function frame()"):]
if "refresh_ids()" in frame_body:
    err("main.lua : refresh_ids appelé à chaque frame")
if re.search(r"for _, cd in lines:items\(\)", FILES.get("lib/sn_game.lua", "")):
    err("lib/sn_game.lua : tout le chat parcouru à chaque passe")

print(f"{len(FILES)} fichiers Lua, {len(en)} textes × {len(tables)} langues, {len(used)} clés utilisées vérifiées ; "
      f"sonde : {len(PROBE_FILES)} fichiers")
if errors:
    print(f"{len(errors)} problème(s) :")
    for e in errors:
        print("  - " + e)
    sys.exit(1)
print("OK")

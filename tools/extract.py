#!/usr/bin/env python3
"""Build DungeonQuestGuide/Data.lua from a QuestieDB checkout (Forever data).

Usage: python3 -I tools/extract.py /path/to/QuestieDB /path/to/Questie DungeonQuestGuide/Data.lua

QuestieDB data and Questie's quest blacklist are used under GPLv3.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from luaparse import parse_return_block, as_list, Parser  # noqa: E402
import corrections  # noqa: E402
import blacklist  # noqa: E402

QDB = sys.argv[1]
QUESTIE = sys.argv[2]
OUT = sys.argv[3]


def read(rel):
    with open(os.path.join(QDB, rel), encoding='utf-8') as f:
        return f.read()


def load(rel, marker='[[return'):
    return parse_return_block(read(rel), marker)


print('loading QuestieDB …', file=sys.stderr)
quests = load('data/Forever/foreverQuestDB.lua', 'questData = [[return')
npcs = load('data/Forever/foreverNpcDB.lua', 'npcData = [[return')
objects = load('data/Forever/foreverObjectDB.lua', 'objectData = [[return')
items = load('data/Forever/foreverItemDB.lua', 'itemData = [[return')

print('applying Forever corrections …', file=sys.stderr)
for kind, rows, fname, block in (
        ('quest', quests, 'foreverQuestDB.lua', 'QuestieDB.questKeys'),
        ('npc', npcs, 'foreverNpcDB.lua', 'QuestieDB.npcKeys'),
        ('object', objects, 'foreverObjectDB.lua', 'QuestieDB.objectKeys'),
        ('item', items, 'foreverItemDB.lua', 'QuestieDB.itemKeys')):
    kidx = corrections.key_index(read('data/Forever/' + fname), block)
    st = corrections.apply(QDB, kind, rows, kidx)
    print('  %s: %s' % (kind, ', '.join('%s=%d' % (os.path.basename(k), v) for k, v in st.items())), file=sys.stderr)
area2map = load('support/Forever/Zones/areaIdToUiMapId.lua', 'areaIdToUiMapId = [[return')
sub2parent = load('support/Forever/Zones/subZoneToParentZone.lua', 'subZoneToParentZone = [[return')

dtext = read('support/Forever/Zones/dungeons.lua')
s = dtext.index('local dungeons = {') + len('local dungeons = ')
dungeons = Parser(dtext[s:dtext.index('\n}\n', s) + 2]).value()

de_q = load('l10n/Forever/lookupQuests/deDE.lua')
de_n = load('l10n/Forever/lookupNpcs/deDE.lua')
de_o = load('l10n/Forever/lookupObjects/deDE.lua')
de_i = load('l10n/Forever/lookupItems/deDE.lua')

# quest keys (1-based, see QuestieDB.questKeys)
NAME, STARTED, FINISHED, REQLVL, QLVL, RACES, CLASSES = 1, 2, 3, 4, 5, 6, 7
PREGROUP, PRESINGLE, EXCLUSIVE, ZONE, NEXTCHAIN, SPECIAL = 12, 13, 16, 17, 22, 24
BREADCRUMB_FOR, REQSPELL, REQSKILL = 27, 30, 18
# npc keys
N_NAME, N_SPAWNS, N_ZONE = 1, 7, 9
# object keys
O_NAME, O_SPAWNS, O_ZONE = 1, 4, 5

RAID_AREAS = {1977, 2159, 2677, 2717, 3428, 3429, 3456}  # ZG, Ony, BWL, MC, AQ40, AQ20, Naxx
BG_AREAS = {2597, 3277, 3358}
SKIP = {2257, 2917, 2918}  # Deeprun Tram, Hall of Legends, Champions' Hall

dungeon_of_area = {}
for aid, d in dungeons.items():
    if aid in BG_AREAS or aid in SKIP:
        continue
    dungeon_of_area[aid] = aid
    for alt in as_list(d.get(2)) or []:
        dungeon_of_area[alt] = aid


# QuestieDB sometimes sorts a dungeon's quests under a newer area ID than the one
# in dungeons.lua (e.g. The Shaper's Terrace 16667 -> 16985). Treat every area
# whose name equals a dungeon's name as part of that dungeon.
import re as _re
_by_name = {}
alias_areas = set()
for aid in list(dungeon_of_area):
    if dungeon_of_area[aid] == aid and dungeons[aid].get(1):
        _by_name[dungeons[aid][1].lower()] = aid
for m in _re.finditer(r'\[(\d+)\]\s*=\s*\d+,\s*--\s*(.+?)\s*->', read('support/Forever/Zones/areaIdToUiMapId.lua')):
    area, name = int(m.group(1)), m.group(2).lower()
    if name in _by_name and area not in dungeon_of_area and _by_name[name] >= 15000:  # only Forever dungeons
        dungeon_of_area[area] = _by_name[name]
        alias_areas.add(area)
        print('  area %d (%s) -> dungeon %d' % (area, m.group(2), _by_name[name]), file=sys.stderr)


def q(qid):
    return as_list(quests.get(qid)) if qid in quests else None


def field(row, i):
    return row[i - 1] if row and len(row) >= i else None


def ids(t):
    return [x for x in (as_list(t) or []) if x is not None]


# --- drop quests that are not on Forever (SoD-only, removed, duplicates, ...) --
not_on_forever = blacklist.load(os.path.join(QUESTIE, 'Database/Corrections/QuestieQuestBlacklist.lua'))
dropped = [x for x in quests if x in not_on_forever]
for x in dropped:
    del quests[x]
print('removed %d quests not available on Forever (Questie blacklist)' % len(dropped), file=sys.stderr)

# --- select dungeon quests -------------------------------------------------
selected = {}
for qid, raw in quests.items():
    row = as_list(raw)
    z = field(row, ZONE)
    if z in dungeon_of_area:
        # name-matched areas (see above) can also hold old non-dungeon quests,
        # e.g. Timbermaw quests in area 1216 = Blackmaw Hold: only take Forever's own quests there
        if z in alias_areas and qid < 90000:
            continue
        selected[qid] = dungeon_of_area[z]

# add prerequisite quests (recursively), not dungeon-bound themselves
want = set(selected)
frontier = list(selected)
while frontier:
    qid = frontier.pop()
    row = q(qid)
    if not row:
        continue
    for p in ids(field(row, PREGROUP)) + ids(field(row, PRESINGLE)):
        p = abs(p)
        if p not in want and p in quests:
            want.add(p)
            frontier.append(p)


RACE_OF_BIT = {1: 1, 2: 2, 4: 3, 8: 4, 16: 5, 32: 6, 64: 7, 128: 8, 256: 9, 512: 10, 1024: 11,
               2 ** 32: 95, 2 ** 33: 96}
ALLY_RACES = {1, 3, 4, 7, 11, 95}
HORDE_RACES = {2, 5, 6, 8, 9, 10, 96}
FOREVER_ALLY = {1, 3, 4, 7, 95}
FOREVER_HORDE = {2, 5, 6, 8, 96}


def races_of(mask):
    mask = int(mask or 0)
    return {r for b, r in RACE_OF_BIT.items() if mask & b}


def faction_of(mask):
    rs = races_of(mask)
    if not rs:
        return None
    if rs <= ALLY_RACES:
        return 'A'
    if rs <= HORDE_RACES:
        return 'H'
    return None


def race_list(mask):
    """Race IDs if the quest is limited to some races of a faction, else None."""
    rs = races_of(mask)
    if not rs or rs >= FOREVER_ALLY or rs >= FOREVER_HORDE or rs >= FOREVER_ALLY | FOREVER_HORDE:
        return None
    return sorted(rs)


def place(spawns):
    """Return (uiMapId, x, y, areaId, inDungeonAreaId) for the first usable spawn."""
    sp = spawns or {}
    best = None
    for aid, coords in sp.items():
        cl = [c for c in (as_list(coords) or []) if c]
        if not cl:
            continue
        c = as_list(cl[0])
        x, y = c[0], c[1]
        if aid in dungeon_of_area:
            cand = (None, None, None, aid, dungeon_of_area[aid])
            best = best or cand
            continue
        parent = sub2parent.get(aid, aid)
        m = area2map.get(aid) or area2map.get(parent)
        if m and x is not None and x >= 0:
            return (m, round(x, 1), round(y, 1), aid, None)
    return best


npc_out, obj_out, item_out = {}, {}, {}


def add_npc(nid):
    if nid in npc_out or nid not in npcs:
        return nid in npcs
    row = as_list(npcs[nid])
    p = place(field(row, N_SPAWNS))
    de = de_n.get(nid)
    de = as_list(de)[0] if isinstance(de, dict) else de
    npc_out[nid] = (field(row, N_NAME), de, p)
    return True


def add_obj(oid):
    if oid in obj_out or oid not in objects:
        return oid in objects
    row = as_list(objects[oid])
    p = place(field(row, O_SPAWNS))
    de = de_o.get(oid)
    de = as_list(de)[0] if isinstance(de, dict) else de
    obj_out[oid] = (field(row, O_NAME), de, p)
    return True


def add_item(iid):
    if iid in item_out or iid not in items:
        return iid in items
    row = as_list(items[iid])
    de = de_i.get(iid)
    de = as_list(de)[0] if isinstance(de, dict) else de
    item_out[iid] = (field(row, 1), de)
    return True


# --- objective spots ---------------------------------------------------------
OBJECTIVES, TRIGGER = 10, 9
I_NPCDROPS, I_OBJDROPS = 2, 3
spots_out = {}  # key -> [(m, x, y), ...]


def raw_points(spawns):
    pts = []
    for aid, coords in (spawns or {}).items():
        if aid in dungeon_of_area:
            continue
        m = area2map.get(aid) or area2map.get(sub2parent.get(aid, aid))
        if not m:
            continue
        for c in (as_list(coords) or []):
            c = as_list(c)
            if c and c[0] is not None and c[0] >= 0 and c[1] is not None:
                pts.append((m, c[0], c[1]))
    return pts


def clusters(pts, maxn=3, radius=6.0):
    """Centres of the densest spawn groups (at most one per map, up to maxn maps)."""
    by_map = {}
    for m, x, y in pts:
        by_map.setdefault(m, []).append((x, y))
    out = []
    for m, ps in by_map.items():
        best, bestn = None, -1
        for (x, y) in ps:
            near = [(a, b) for (a, b) in ps if (a - x) ** 2 + (b - y) ** 2 <= radius * radius]
            if len(near) > bestn:
                bestn = len(near)
                best = (sum(a for a, _ in near) / len(near), sum(b for _, b in near) / len(near))
        out.append((bestn, m, round(best[0], 1), round(best[1], 1)))
    out.sort(reverse=True)
    return [(m, x, y) for _, m, x, y in out[:maxn]]


def npc_points(nid):
    return raw_points(field(as_list(npcs[nid]), N_SPAWNS)) if nid in npcs else []


def obj_points(oid):
    return raw_points(field(as_list(objects[oid]), O_SPAWNS)) if oid in objects else []


def add_spots(key, pts):
    c = clusters(pts)
    if c:
        spots_out[key] = c
        return True
    return False


def objectives_of(qid, row):
    out = []
    obj = as_list(field(row, OBJECTIVES)) or []
    for o in as_list(obj[0] if len(obj) > 0 else None) or []:
        o = as_list(o)
        nid = o[0] if o else None
        if nid in npcs and add_spots('n%d' % nid, npc_points(nid)):
            add_npc(nid)
            out.append(('n', nid))
    for o in as_list(obj[1] if len(obj) > 1 else None) or []:
        o = as_list(o)
        oid = o[0] if o else None
        if oid in objects and add_spots('o%d' % oid, obj_points(oid)):
            add_obj(oid)
            out.append(('o', oid))
    for o in as_list(obj[2] if len(obj) > 2 else None) or []:
        o = as_list(o)
        iid = o[0] if o else None
        if iid not in items:
            continue
        irow = as_list(items[iid])
        pts = []
        for nid in ids(field(irow, I_NPCDROPS))[:20]:
            pts += npc_points(nid)
        for oid in ids(field(irow, I_OBJDROPS))[:20]:
            pts += obj_points(oid)
        if add_spots('i%d' % iid, pts):
            add_item(iid)
            out.append(('i', iid))
    for o in as_list(obj[4] if len(obj) > 4 else None) or []:  # kill credit
        o = as_list(o)
        group = ids(o[0]) if o else []
        base = o[1] if o and len(o) > 1 else None
        pts = []
        for nid in group:
            pts += npc_points(nid)
        if base in npcs and add_spots('n%d' % base, pts or npc_points(base)):
            add_npc(base)
            out.append(('n', base))
    trig = as_list(field(row, TRIGGER))
    if trig and len(trig) > 1 and trig[1]:
        pts = raw_points(trig[1])
        if add_spots('t%d' % qid, pts):
            out.append(('t', qid, trig[0]))
    return out


quest_out = {}
for qid in sorted(want):
    row = q(qid)
    if not row or not field(row, NAME):
        continue
    st = as_list(field(row, STARTED)) or []
    fin = as_list(field(row, FINISHED)) or []
    sn = [i for i in ids(st[0] if len(st) > 0 else None) if add_npc(i)]
    so = [i for i in ids(st[1] if len(st) > 1 else None) if add_obj(i)]
    si = [i for i in ids(st[2] if len(st) > 2 else None) if add_item(i)]
    fn = [i for i in ids(fin[0] if len(fin) > 0 else None) if add_npc(i)]
    fo = [i for i in ids(fin[1] if len(fin) > 1 else None) if add_obj(i)]
    races = field(row, RACES) or 0
    de = de_q.get(qid)
    de = as_list(de)[0] if isinstance(de, dict) else de
    quest_out[qid] = dict(
        en=field(row, NAME), de=de,
        req=field(row, REQLVL) or 0, lvl=field(row, QLVL) or 0,
        dg=selected.get(qid),
        fa=faction_of(races),
        rm=race_list(races),
        cm=field(row, CLASSES) or None,
        pre=[abs(x) for x in ids(field(row, PREGROUP)) if abs(x) in want],
        pre1=[abs(x) for x in ids(field(row, PRESINGLE)) if abs(x) in want],
        ex=ids(field(row, EXCLUSIVE)),
        sn=sn, so=so, si=si, fn=fn, fo=fo,
        rep=1 if (field(row, SPECIAL) or 0) & 1 else None,
        skill=1 if field(row, REQSKILL) else None,
        obj=objectives_of(qid, row),
    )

# pre1 lists may reference quests we dropped (no name) -> filter
for d in quest_out.values():
    d['pre'] = [x for x in d['pre'] if x in quest_out]
    d['pre1'] = [x for x in d['pre1'] if x in quest_out]

# --- dungeon table -----------------------------------------------------------
dg_out = {}
for aid in sorted(set(selected.values())):
    d = dungeons[aid]
    ent = [as_list(e) for e in (as_list(d.get(4)) or []) if e]
    entr = []
    for e in ent:
        if not e or e[0] is None:
            continue
        m = area2map.get(e[0])
        if m:
            entr.append((m, e[1], e[2]))
    lv = sorted(quest_out[x]['lvl'] for x in quest_out if quest_out[x]['dg'] == aid and quest_out[x]['lvl'] > 0)
    lv = lv[len(lv) // 10:] if len(lv) >= 10 else lv  # ignore a few outliers
    dg_out[aid] = dict(en=d.get(1), alt=ids(d.get(2)), ent=entr,
                      raid=aid in RAID_AREAS,
                      lo=min(lv) if lv else 0, hi=max(lv) if lv else 0)


# --- emit Lua -----------------------------------------------------------------
def lstr(s):
    if s is None:
        return 'nil'
    return '"' + str(s).replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n') + '"'


def larr(a):
    return '{' + ','.join(str(x) for x in a) + '}'


def lnum(v):
    if v is None:
        return 'nil'
    return ('%g' % v) if isinstance(v, float) else str(v)


def lplace(p):
    if not p:
        return 'nil'
    m, x, y, aid, dga = p
    if dga:
        return '{dg=%d}' % dga
    return '{%d,%s,%s}' % (m, lnum(x), lnum(y))


L = []
L.append('-- AUTO-GENERATED by tools/extract.py from QuestieDB (Forever data). Do not edit by hand.')
L.append('-- Quest, NPC and object data: QuestieDB, https://github.com/Questie/QuestieDB (GPLv3).')
L.append('local _, ns = ...')
L.append('ns.Dungeons = {')
for aid, d in sorted(dg_out.items(), key=lambda kv: (kv[1]['lo'], kv[0])):
    ent = '{' + ','.join('{%d,%s,%s}' % (m, lnum(x), lnum(y)) for m, x, y in d['ent']) + '}'
    L.append('[%d]={en=%s,alt=%s,ent=%s,lo=%d,hi=%d%s},' % (
        aid, lstr(d['en']), larr(d['alt']), ent, d['lo'], d['hi'], ',raid=true' if d['raid'] else ''))
L.append('}')
L.append('ns.Quests = {')
for qid, d in sorted(quest_out.items()):
    parts = ['%s' % lstr(d['en']), 'de=%s' % lstr(d['de']) if d['de'] and d['de'] != d['en'] else None,
             'req=%d' % d['req'], 'lvl=%d' % d['lvl'],
             'dg=%d' % d['dg'] if d['dg'] else None,
             'fa="%s"' % d['fa'] if d['fa'] else None,
             'rm=%s' % larr(d['rm']) if d['rm'] else None,
             'cm=%d' % d['cm'] if d['cm'] else None]
    for k in ('pre', 'pre1', 'ex', 'sn', 'so', 'si', 'fn', 'fo'):
        if d[k]:
            parts.append('%s=%s' % (k, larr(d[k])))
    if d['obj']:
        parts.append('obj={%s}' % ','.join(
            '{"t",%s}' % lstr(o[2]) if o[0] == 't' else '{"%s",%d}' % (o[0], o[1]) for o in d['obj']))
    if d['rep']:
        parts.append('rep=true')
    if d['skill']:
        parts.append('skill=true')
    L.append('[%d]={%s},' % (qid, ','.join(p for p in parts if p)))
L.append('}')
L.append('ns.NPCs = {')
for nid, (en, de, p) in sorted(npc_out.items()):
    L.append('[%d]={%s,%s,%s},' % (nid, lstr(en), lstr(de if de != en else None), lplace(p)))
L.append('}')
L.append('ns.Objects = {')
for oid, (en, de, p) in sorted(obj_out.items()):
    L.append('[%d]={%s,%s,%s},' % (oid, lstr(en), lstr(de if de != en else None), lplace(p)))
L.append('}')
L.append('ns.Spots = {')
for key, pts in sorted(spots_out.items()):
    L.append('%s={%s},' % (key, ','.join('{%d,%s,%s}' % (m, lnum(x), lnum(y)) for m, x, y in pts)))
L.append('}')
L.append('ns.Items = {')
for iid, (en, de) in sorted(item_out.items()):
    L.append('[%d]={%s,%s},' % (iid, lstr(en), lstr(de if de != en else None)))
L.append('}')

with open(OUT, 'w', encoding='utf-8') as f:
    f.write('\n'.join(L) + '\n')

nd = sum(1 for d in quest_out.values() if d['dg'])
nop = sum(1 for v in npc_out.values() if not v[2])
print('spots=%d ' % len(spots_out), end='', file=sys.stderr)
print('dungeons=%d dungeonQuests=%d prereqQuests=%d npcs=%d (no position: %d) objects=%d items=%d' % (
    len(dg_out), nd, len(quest_out) - nd, len(npc_out), nop, len(obj_out), len(item_out)), file=sys.stderr)

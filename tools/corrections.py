"""Apply QuestieDB's static Forever corrections to the raw Forever tables.

The correction files are Lua source. They are read as data here (never executed):
only the table literal returned by each provider's Load() is parsed, and the
symbolic names it uses (questKeys.x, raceIDs.X, zoneIDs.X, ...) are resolved
from QuestieDB's enum files.

Order, as in QuestieDB (docs/forever-delta-base.md):
raw base -> legacy corrections -> generated delta-base -> traces -> authored fixes.
Faction-dependent dynamic traces are not applied.
"""
import os
import re

from luaparse import Parser, as_list

FOREVER = 'src/corrections/Forever'

ORDER = {
    'quest': ['legacy/classicQuestFixes.lua', 'legacy/classicQuestReputationFixes.lua',
              'generated/foreverBaseQuest.lua', 'traces/foreverQuestTraces.lua',
              'traces/foreverQuestRelationTraces.lua', 'foreverQuestFixes.lua'],
    'npc': ['legacy/classicNPCFixes.lua', 'generated/foreverBaseNpc.lua',
            'traces/foreverNpcTraces.lua', 'foreverNPCFixes.lua'],
    'object': ['legacy/classicObjectFixes.lua', 'generated/foreverBaseObject.lua',
               'traces/foreverObjectTraces.lua', 'foreverObjectFixes.lua'],
    'item': ['legacy/classicItemFixes.lua', 'legacy/itemStartFixes.lua', 'generated/foreverBaseItem.lua',
             'traces/foreverItemTraces.lua', 'foreverItemFixes.lua'],
}

RACE_BITS = {
    'HUMAN': 1, 'ORC': 2, 'DWARF': 4, 'NIGHT_ELF': 8, 'UNDEAD': 16, 'TAUREN': 32, 'GNOME': 64,
    'TROLL': 128, 'GOBLIN': 256, 'BLOOD_ELF': 512, 'DRAENEI': 1024,
    'SKYBORNE_ALLIANCE': 2 ** 32, 'SKYBORNE_HORDE': 2 ** 33,
}
RACE_BITS['ALL_ALLIANCE'] = 1 + 4 + 8 + 64 + 2 ** 32
RACE_BITS['ALL_HORDE'] = 2 + 16 + 32 + 128 + 2 ** 33
RACE_BITS['NONE'] = 0
CLASS_IDS = {'WARRIOR': 1, 'PALADIN': 2, 'HUNTER': 3, 'ROGUE': 4, 'PRIEST': 5, 'DEATH_KNIGHT': 6,
             'SHAMAN': 7, 'MAGE': 8, 'WARLOCK': 9, 'MONK': 10, 'DRUID': 11}
CLASS_BITS = {k: 2 ** (v - 1) for k, v in CLASS_IDS.items()}
CLASS_BITS['NONE'] = 0


def _enum_block(text, name):
    m = re.search(r'constants\.%s\s*=\s*{' % name, text)
    if not m:
        return {}
    out = {}
    depth, i = 1, m.end()
    start = i
    while depth and i < len(text):
        depth += {'{': 1, '}': -1}.get(text[i], 0)
        i += 1
    for k, v in re.findall(r'^\s*([A-Z0-9_]+)\s*=\s*(-?\d+)', text[start:i], re.M):
        out[k] = int(v)
    return out


class Key(str):
    """Symbolic key such as questKeys.startedBy_add."""


class ExprParser(Parser):
    def __init__(self, text, env):
        super().__init__(text)
        self.env = env

    def resolve(self, path):
        head = path[0]
        if head.endswith('Keys') and head in ('questKeys', 'npcKeys', 'objectKeys', 'itemKeys') and len(path) == 2:
            return Key(path[1])
        table = self.env.get(head)
        if isinstance(table, dict) and len(path) == 2:
            return table.get(path[1])
        return None

    def primary(self):
        k, v = self.peek()
        if v == '-':
            self.next()
            x = self.primary()
            return -x if isinstance(x, (int, float)) else None
        if k == 'name' and v not in ('nil', 'true', 'false'):
            self.next()
            path = [v]
            while True:
                k2, v2 = self.peek()
                if v2 in ('.', ':'):
                    self.next()
                    path.append(self.next()[1])
                elif v2 == '(':
                    self.next()
                    args = []
                    while self.peek()[1] != ')':
                        args.append(self.expr())
                        if self.peek()[1] == ',':
                            self.next()
                    self.next()
                    # l10n("text") -> text, anything else unknown
                    return args[0] if path == ['l10n'] and args else None
                elif v2 == '[':
                    self.next()
                    self.expr()
                    self.expect(']')
                    path.append('?')
                else:
                    break
            return self.resolve(path)
        return Parser.value(self)

    def expr(self):
        left = self.primary()
        while True:
            k, v = self.peek()
            if v in ('+', '-', '*', '..'):
                self.next()
                right = self.primary()
                if v == '..':
                    left = (left or '') + (right or '') if isinstance(left, str) or isinstance(right, str) else None
                elif isinstance(left, (int, float)) and isinstance(right, (int, float)):
                    left = left + right if v == '+' else left - right if v == '-' else left * right
                else:
                    left = left if v != '*' else None
            else:
                return left

    def value(self):
        return self.expr()


def _tokenizer_patch():
    import luaparse
    pat = luaparse._TOKEN.pattern.replace(r'(?P<sym>[{}\[\]=,;()])', r'(?P<sym>\.\.|[{}\[\]=,;():.+*-])')
    luaparse._TOKEN = re.compile(pat, re.X)


_tokenizer_patch()


def _returned_table(text):
    m = re.search(r'function\s+\w+[:.]Load\s*\(\s*\)', text)
    if not m:
        return None
    r = text.index('return {', m.end())
    # find matching brace
    i, depth, in_str, quote = r + len('return '), 0, False, ''
    start = i
    while i < len(text):
        c = text[i]
        if in_str:
            if c == '\\':
                i += 2
                continue
            if c == quote:
                in_str = False
        elif c in '"\'':
            in_str, quote = True, c
        elif c == '-' and text.startswith('--', i):
            m = re.match(r'--\[(=*)\[', text[i:i + 16])
            if m:  # block comment --[[ ... ]] / --[=[ ... ]=]
                close = ']' + m.group(1) + ']'
                j = text.find(close, i + m.end())
                i = j + len(close) if j > 0 else len(text)
                continue
            j = text.find('\n', i)
            i = j if j > 0 else len(text)
            continue
        elif c == '{':
            depth += 1
        elif c == '}':
            depth -= 1
            if depth == 0:
                return text[start:i + 1]
        i += 1
    return None


def _merge_add(old, add):
    old_l = as_list(old) if old is not None else []
    add_l = as_list(add) or []
    if add_l and all(isinstance(x, dict) or x is None for x in add_l) and any(isinstance(x, dict) for x in add_l):
        # positional groups like startedBy = {npcs, objects, items}
        n = max(len(old_l), len(add_l))
        out = []
        for i in range(n):
            a = as_list(old_l[i]) if i < len(old_l) and old_l[i] is not None else []
            b = as_list(add_l[i]) if i < len(add_l) and add_l[i] is not None else []
            merged = list(a) + [x for x in b if x not in a]
            out.append({j + 1: v for j, v in enumerate(merged)} if merged else None)
        return {j + 1: v for j, v in enumerate(out) if v is not None}
    merged = list(old_l) + [x for x in add_l if x not in old_l]
    return {j + 1: v for j, v in enumerate(merged)}


def _merge_remove(old, rem):
    if old is None:
        return None
    old_l = as_list(old)
    rem_l = as_list(rem) or []
    if any(isinstance(x, dict) for x in rem_l):
        out = {}
        for i, a in enumerate(old_l):
            a = as_list(a) if a is not None else None
            b = as_list(rem_l[i]) if i < len(rem_l) and rem_l[i] is not None else []
            if a is not None:
                kept = [x for x in a if x not in b]
                out[i + 1] = {j + 1: v for j, v in enumerate(kept)}
        return out
    kept = [x for x in old_l if x not in rem_l]
    return {j + 1: v for j, v in enumerate(kept)}


def apply(qdb, kind, rows, keyidx):
    """Apply all correction providers of `kind` to `rows` ({id: rawLuaTable}) in place."""
    enum_dir = os.path.join(qdb, 'src/corrections/enum')
    zone_text = open(os.path.join(enum_dir, 'zones.lua'), encoding='utf-8').read()
    quest_text = open(os.path.join(enum_dir, 'quests.lua'), encoding='utf-8').read()
    prof_text = open(os.path.join(enum_dir, 'professions.lua'), encoding='utf-8').read()
    npc_text = open(os.path.join(enum_dir, 'npcs.lua'), encoding='utf-8').read()
    env = {
        'zoneIDs': _enum_block(zone_text, 'zoneIDs'),
        'sortKeys': _enum_block(quest_text, 'sortKeys'),
        'raceIDs': RACE_BITS, 'classIDs': CLASS_BITS,
        'npcRanks': _enum_block(npc_text, 'npcRanks'),
        'professionKeys': _enum_block(prof_text, 'professionKeys'),
    }
    stats = {}
    for rel in ORDER[kind]:
        path = os.path.join(qdb, FOREVER, rel)
        if not os.path.exists(path):
            continue
        src = _returned_table(open(path, encoding='utf-8').read())
        if not src:
            continue
        table = ExprParser(src, env).value()
        n = 0
        for eid, fix in table.items():
            if not isinstance(eid, int) or not isinstance(fix, dict):
                continue
            row = rows.get(eid)
            row = dict(row) if isinstance(row, dict) else {}
            for k, v in fix.items():
                if not isinstance(k, Key):
                    continue
                name, op = str(k), 'set'
                if name.endswith('_add'):
                    name, op = name[:-4], 'add'
                elif name.endswith('_remove'):
                    name, op = name[:-7], 'remove'
                idx = keyidx.get(name)
                if not idx:
                    continue
                if op == 'set':
                    if v is None:
                        row.pop(idx, None)
                    else:
                        row[idx] = v
                elif op == 'add':
                    row[idx] = _merge_add(row.get(idx), v)
                else:
                    r = _merge_remove(row.get(idx), v)
                    if r is None:
                        row.pop(idx, None)
                    else:
                        row[idx] = r
            rows[eid] = row
            n += 1
        stats[rel] = n
    return stats


def key_index(text, block):
    """Read e.g. QuestieDB.questKeys = { ['name'] = 1, ... } from a data file."""
    m = re.search(r'%s\s*=\s*{' % re.escape(block), text)
    i = m.end()
    end = text.index('\n}', i)
    return {k: int(v) for k, v in re.findall(r"\['(\w+)'\]\s*=\s*(\d+)", text[i:end])}

"""Read Questie's quest blacklist and evaluate it for WoW Forever.

Questie (https://github.com/Questie/Questie, GPLv3) keeps a list of quests that
are not in a given game version, e.g. Season-of-Discovery-only quests for every
realm type except SoD. The file is Lua source; it is parsed as data here, never
executed. Each entry's condition is evaluated with the flags Questie uses on
Forever (Questie.IsForever = true, Expansions.Current = Era, every other
Questie.Is* flag false).
"""
import re

import corrections  # noqa: F401  (patches the tokenizer)
import luaparse
from corrections import ExprParser

# comparison operators for the tokenizer
_pat = luaparse._TOKEN.pattern.replace(r'(?P<sym>\.\.|', r'(?P<sym>==|~=|>=|<=|\.\.|<|>|')
luaparse._TOKEN = re.compile(_pat, re.X)

EXPANSIONS = {'Era': 1, 'Tbc': 2, 'Wotlk': 3, 'Cata': 4, 'MoP': 5, 'Current': 1}
HIDE = 'HIDE_ON_MAP'


def truthy(v):
    return v is not None and v is not False


class CondParser(ExprParser):
    def resolve(self, path):
        if path[0] == 'Questie' and len(path) == 2:
            return path[1] == 'IsForever'
        if path[0] == 'Expansions' and len(path) == 2:
            return EXPANSIONS.get(path[1])
        if path == [HIDE]:
            return HIDE
        return None

    def primary(self):
        k, v = self.peek()
        if v == '(':
            self.next()
            x = self.cond()
            self.expect(')')
            return x
        return super().primary()

    def cmp(self):
        left = ExprParser.expr(self)
        k, v = self.peek()
        if v in ('==', '~=', '>=', '<=', '<', '>'):
            self.next()
            right = ExprParser.expr(self)
            if v == '==':
                return left == right
            if v == '~=':
                return left != right
            if left is None or right is None:
                return False
            return {'>=': left >= right, '<=': left <= right, '<': left < right, '>': left > right}[v]
        return left

    def notx(self):
        if self.peek() == ('name', 'not'):
            self.next()
            return not truthy(self.notx())
        return self.cmp()

    def andx(self):
        left = self.notx()
        while self.peek() == ('name', 'and'):
            self.next()
            right = self.notx()
            left = right if truthy(left) else left
        return left

    def cond(self):
        left = self.andx()
        while self.peek() == ('name', 'or'):
            self.next()
            right = self.andx()
            left = left if truthy(left) else right
        return left

    def value(self):
        return self.cond()


def load(path):
    """Quest IDs that are not available on Forever."""
    text = open(path, encoding='utf-8').read()
    m = re.search(r'local questsToBlacklist\s*=\s*{', text)
    start = m.end() - 1
    end = text.index('\n    }\n', start) + len('\n    }')
    table = CondParser(text[start:end], {}).value()
    return {qid for qid, v in table.items() if isinstance(qid, int) and truthy(v) and v != HIDE}

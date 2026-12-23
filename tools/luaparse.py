"""Minimal parser for Lua table literals as used in QuestieDB data files."""
import re

_TOKEN = re.compile(r'''
    (?P<ws>\s+|--\[(?P<eq>=*)\[[\s\S]*?\](?P=eq)\]|--[^\n]*)
  | (?P<str>"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')
  | (?P<num>-?(?:0x[0-9a-fA-F]+|\d+\.?\d*(?:[eE][-+]?\d+)?|\.\d+))
  | (?P<name>[A-Za-z_][A-Za-z0-9_]*)
  | (?P<sym>[{}\[\]=,;()])
''', re.X)

_ESC = {'n': '\n', 't': '\t', '\\': '\\', '"': '"', "'": "'", 'r': '\r', '\n': '\n'}


def _unescape(s):
    out, i = [], 0
    while i < len(s):
        c = s[i]
        if c == '\\' and i + 1 < len(s):
            n = s[i + 1]
            if n.isdigit():
                j = i + 1
                while j < len(s) and j < i + 4 and s[j].isdigit():
                    j += 1
                out.append(chr(int(s[i + 1:j])))
                i = j
                continue
            out.append(_ESC.get(n, n))
            i += 2
            continue
        out.append(c)
        i += 1
    return ''.join(out)


def tokenize(text):
    pos = 0
    toks = []
    while pos < len(text):
        m = _TOKEN.match(text, pos)
        if not m:
            raise ValueError('bad token at %d: %r' % (pos, text[pos:pos + 40]))
        pos = m.end()
        kind = m.lastgroup
        if kind == 'ws':
            continue
        v = m.group(kind)
        if kind == 'str':
            toks.append(('str', _unescape(v[1:-1])))
        elif kind == 'num':
            toks.append(('num', int(v, 16) if v.lower().startswith(('0x', '-0x')) else (float(v) if any(c in v for c in '.eE') else int(v))))
        elif kind == 'name':
            toks.append(('name', v))
        else:
            toks.append(('sym', v))
    return toks


class Parser:
    def __init__(self, text):
        self.t = tokenize(text)
        self.i = 0

    def peek(self):
        return self.t[self.i] if self.i < len(self.t) else (None, None)

    def next(self):
        tok = self.t[self.i]
        self.i += 1
        return tok

    def expect(self, v):
        k, x = self.next()
        if x != v:
            raise ValueError('expected %s got %r at %d' % (v, x, self.i))

    def value(self):
        k, v = self.next()
        if k in ('str', 'num'):
            return v
        if k == 'name':
            return {'nil': None, 'true': True, 'false': False}.get(v, v)
        if v == '{':
            return self.table()
        if v == '(':  # (expr) -- unsupported expressions return None
            depth = 1
            while depth:
                _, x = self.next()
                depth += {'(': 1, ')': -1}.get(x, 0)
            return None
        raise ValueError('unexpected %r' % (v,))

    def table(self):
        arr, d, n = {}, {}, 1
        while True:
            k, v = self.peek()
            if v == '}':
                self.next()
                break
            if v == '[':
                self.next()
                key = self.value()
                self.expect(']')
                self.expect('=')
                d[key] = self.value()
            elif k == 'name' and self.i + 1 < len(self.t) and self.t[self.i + 1][1] == '=':
                self.next()
                self.next()
                d[v] = self.value()
            else:
                val = self.value()
                arr[n] = val
                n += 1
            k, v = self.peek()
            if v in (',', ';'):
                self.next()
        d.update(arr)
        return d


def parse_return_block(text, marker):
    """Parse the table literal that follows `marker` (e.g. 'questData = [[return')."""
    start = text.index(marker) + len(marker)
    brace = text.index('{', start)
    end = text.index(']]', brace)
    return Parser(text[brace:end]).value()


def as_list(t):
    """Convert a parsed Lua array table into a python list (nil holes -> None)."""
    if not isinstance(t, dict):
        return t
    if not t:
        return []
    n = max(k for k in t if isinstance(k, int)) if any(isinstance(k, int) for k in t) else 0
    return [t.get(i) for i in range(1, n + 1)]

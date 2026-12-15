#!/usr/bin/env python3
"""Small two-pass 6502 assembler (official opcodes only, like cpu_top).

    python3 tools/asm6502.py main.s -o out.bin [--base 0x8000 --size 0x8000] [-l out.lst]

Syntax (a subset of the usual ca65 / asm6 conventions):
    label:          global label           @loop:   local label (scoped to the last global)
    NAME = expr     constant
    lda #<expr      immediate, < low byte, > high byte
    lda (zp),y      lda (zp,x)     jmp (abs)      asl a / asl
    .org expr       set the program counter
    .byte 1, "TEXT", <lab     .word lab, 2      .res n[, fill]     .align n[, fill]
    .lo a, b, ...   low bytes of each        .hi a, b, ...  high bytes of each
    .enum expr ... .ende      allocate variables (labels + .res, nothing emitted)
    .include "f"    .incbin "f"
    .assert expr, "message"
Expressions: $hex %bin decimal 'c', labels, * (current pc), + - * / % & | ^ << >>,
unary - ~ < >, comparisons == != <= >= (1 or 0), parentheses. Numbers that fit in a byte and are known on the first
pass pick zero-page addressing; forward references are always absolute.
"""
import argparse
import re
import sys
from pathlib import Path

OPS = {
    # mnemonic: {mode: opcode}
    "ADC": dict(imm=0x69, zp=0x65, zpx=0x75, abs=0x6D, abx=0x7D, aby=0x79, izx=0x61, izy=0x71),
    "AND": dict(imm=0x29, zp=0x25, zpx=0x35, abs=0x2D, abx=0x3D, aby=0x39, izx=0x21, izy=0x31),
    "ASL": dict(acc=0x0A, zp=0x06, zpx=0x16, abs=0x0E, abx=0x1E),
    "BCC": dict(rel=0x90), "BCS": dict(rel=0xB0), "BEQ": dict(rel=0xF0), "BMI": dict(rel=0x30),
    "BNE": dict(rel=0xD0), "BPL": dict(rel=0x10), "BVC": dict(rel=0x50), "BVS": dict(rel=0x70),
    "BIT": dict(zp=0x24, abs=0x2C),
    "BRK": dict(imp=0x00),
    "CLC": dict(imp=0x18), "CLD": dict(imp=0xD8), "CLI": dict(imp=0x58), "CLV": dict(imp=0xB8),
    "CMP": dict(imm=0xC9, zp=0xC5, zpx=0xD5, abs=0xCD, abx=0xDD, aby=0xD9, izx=0xC1, izy=0xD1),
    "CPX": dict(imm=0xE0, zp=0xE4, abs=0xEC),
    "CPY": dict(imm=0xC0, zp=0xC4, abs=0xCC),
    "DEC": dict(zp=0xC6, zpx=0xD6, abs=0xCE, abx=0xDE),
    "DEX": dict(imp=0xCA), "DEY": dict(imp=0x88),
    "EOR": dict(imm=0x49, zp=0x45, zpx=0x55, abs=0x4D, abx=0x5D, aby=0x59, izx=0x41, izy=0x51),
    "INC": dict(zp=0xE6, zpx=0xF6, abs=0xEE, abx=0xFE),
    "INX": dict(imp=0xE8), "INY": dict(imp=0xC8),
    "JMP": dict(abs=0x4C, ind=0x6C),
    "JSR": dict(abs=0x20),
    "LDA": dict(imm=0xA9, zp=0xA5, zpx=0xB5, abs=0xAD, abx=0xBD, aby=0xB9, izx=0xA1, izy=0xB1),
    "LDX": dict(imm=0xA2, zp=0xA6, zpy=0xB6, abs=0xAE, aby=0xBE),
    "LDY": dict(imm=0xA0, zp=0xA4, zpx=0xB4, abs=0xAC, abx=0xBC),
    "LSR": dict(acc=0x4A, zp=0x46, zpx=0x56, abs=0x4E, abx=0x5E),
    "NOP": dict(imp=0xEA),
    "ORA": dict(imm=0x09, zp=0x05, zpx=0x15, abs=0x0D, abx=0x1D, aby=0x19, izx=0x01, izy=0x11),
    "PHA": dict(imp=0x48), "PHP": dict(imp=0x08), "PLA": dict(imp=0x68), "PLP": dict(imp=0x28),
    "ROL": dict(acc=0x2A, zp=0x26, zpx=0x36, abs=0x2E, abx=0x3E),
    "ROR": dict(acc=0x6A, zp=0x66, zpx=0x76, abs=0x6E, abx=0x7E),
    "RTI": dict(imp=0x40), "RTS": dict(imp=0x60),
    "SBC": dict(imm=0xE9, zp=0xE5, zpx=0xF5, abs=0xED, abx=0xFD, aby=0xF9, izx=0xE1, izy=0xF1),
    "SEC": dict(imp=0x38), "SED": dict(imp=0xF8), "SEI": dict(imp=0x78),
    "STA": dict(zp=0x85, zpx=0x95, abs=0x8D, abx=0x9D, aby=0x99, izx=0x81, izy=0x91),
    "STX": dict(zp=0x86, zpy=0x96, abs=0x8E),
    "STY": dict(zp=0x84, zpx=0x94, abs=0x8C),
    "TAX": dict(imp=0xAA), "TAY": dict(imp=0xA8), "TSX": dict(imp=0xBA), "TXA": dict(imp=0x8A),
    "TXS": dict(imp=0x9A), "TYA": dict(imp=0x98),
}
SIZE = dict(imp=1, acc=1, imm=2, zp=2, zpx=2, zpy=2, abs=3, abx=3, aby=3, ind=3, izx=2, izy=2, rel=2)
ZP_OF = dict(abs="zp", abx="zpx", aby="zpy")


class AsmError(Exception):
    pass


class Unknown(Exception):
    """An expression used a label not defined yet (first pass)."""


TOKEN = re.compile(r"""\s*(?:
    (?P<num>\$[0-9A-Fa-f]+|%[01]+|\d+) |
    (?P<chr>'(?:\\.|[^'])') |
    (?P<name>@?[A-Za-z_][A-Za-z0-9_]*) |
    (?P<op><<|>>|<=|>=|==|!=|[-+*/%&|^~<>()])
)""", re.X)


class Expr:
    """Recursive-descent expression evaluator."""

    def __init__(self, asm, text):
        self.asm, self.text = asm, text
        self.toks = []
        pos = 0
        text = text.strip()
        while pos < len(text):
            m = TOKEN.match(text, pos)
            if not m or m.end() == pos:
                raise AsmError(f"bad expression: {text!r}")
            pos = m.end()
            kind = m.lastgroup
            self.toks.append((kind, m.group(kind)))
            if text[pos:].strip() == "":
                break
        self.i = 0

    def peek(self):
        return self.toks[self.i] if self.i < len(self.toks) else (None, None)

    def take(self):
        t = self.peek()
        self.i += 1
        return t

    def value(self):
        v = self.binop(0)
        if self.i != len(self.toks):
            raise AsmError(f"bad expression: {self.text!r}")
        return v

    LEVELS = [["==", "!=", "<=", ">="], ["|"], ["^"], ["&"], ["<<", ">>"], ["+", "-"], ["*", "/", "%"]]

    def binop(self, level):
        if level == len(self.LEVELS):
            return self.unary()
        v = self.binop(level + 1)
        while True:
            kind, tok = self.peek()
            if kind == "op" and tok in self.LEVELS[level]:
                self.take()
                r = self.binop(level + 1)
                v = {"|": lambda: v | r, "^": lambda: v ^ r, "&": lambda: v & r,
                     "<<": lambda: v << r, ">>": lambda: v >> r, "+": lambda: v + r,
                     "-": lambda: v - r, "*": lambda: v * r,
                     "/": lambda: v // r, "%": lambda: v % r,
                     "==": lambda: int(v == r), "!=": lambda: int(v != r),
                     "<=": lambda: int(v <= r), ">=": lambda: int(v >= r)}[tok]()
            else:
                return v

    def unary(self):
        kind, tok = self.take()
        if kind == "op":
            if tok == "-":
                return -self.unary()
            if tok == "~":
                return ~self.unary() & 0xFFFF
            if tok == "<":
                return self.unary() & 0xFF
            if tok == ">":
                return (self.unary() >> 8) & 0xFF
            if tok == "(":
                v = self.binop(0)
                if self.take() != ("op", ")"):
                    raise AsmError(f"missing ')' in {self.text!r}")
                return v
            if tok == "*":
                return self.asm.pc
        if kind == "num":
            if tok[0] == "$":
                return int(tok[1:], 16)
            if tok[0] == "%":
                return int(tok[1:], 2)
            return int(tok)
        if kind == "chr":
            return ord(tok[1:-1].encode().decode("unicode_escape"))
        if kind == "name":
            return self.asm.lookup(tok)
        raise AsmError(f"bad expression: {self.text!r}")


def split_args(s):
    """Split on commas that are outside quotes and parentheses."""
    out, cur, depth, q = [], "", 0, None
    for ch in s:
        if q:
            cur += ch
            if ch == q:
                q = None
        elif ch in "\"'":
            q = ch
            cur += ch
        elif ch == "(":
            depth += 1
            cur += ch
        elif ch == ")":
            depth -= 1
            cur += ch
        elif ch == "," and depth == 0:
            out.append(cur.strip())
            cur = ""
        else:
            cur += ch
    if cur.strip():
        out.append(cur.strip())
    return out


def strip_comment(line):
    q = None
    for i, ch in enumerate(line):
        if q:
            if ch == q:
                q = None
        elif ch in "\"'":
            # a lone ' as in "'a'" char literal
            q = ch
        elif ch == ";":
            return line[:i]
    return line


class Assembler:
    def __init__(self):
        self.labels = {}
        self.zp_lock = {}       # statement index -> False when forced absolute
        self.final = False

    def lookup(self, name):
        if name.startswith("@"):
            name = self.scope + name
        if name not in self.labels:
            if self.final:
                raise AsmError(f"undefined label {name}")
            raise Unknown(name)
        return self.labels[name]

    def eval(self, text):
        return Expr(self, text).value()

    def define(self, name, value):
        if name.startswith("@"):
            name = self.scope + name
        if self.final and self.labels.get(name) != value and name in self.defined_now:
            raise AsmError(f"label {name} defined twice")
        if name in self.defined_now and self.labels.get(name) != value:
            raise AsmError(f"label {name} defined twice")
        self.defined_now.add(name)
        if self.labels.get(name) != value:
            self.changed = True
        self.labels[name] = value

    def emit(self, *bs):
        if self.enum is not None:
            raise AsmError("data inside .enum")
        for b in bs:
            if self.final:
                if self.pc in self.out:
                    raise AsmError(f"address ${self.pc:04X} written twice")
                self.out[self.pc] = b & 0xFF
            self.pc += 1

    def run(self, path):
        self.final = False
        for _ in range(20):
            self.changed = False
            self.one_pass(path)
            if not self.changed:
                break
        self.final = True
        self.listing = []
        self.one_pass(path)
        return self.out

    def one_pass(self, path):
        self.pc = 0
        self.scope = ""
        self.out = {}
        self.stmt = 0
        self.enum = None
        self.defined_now = set()
        self.do_file(Path(path))

    def do_file(self, path):
        try:
            lines = path.read_text().splitlines()
        except OSError as e:
            raise AsmError(str(e))
        for n, raw in enumerate(lines, 1):
            try:
                self.do_line(path, raw)
            except Unknown:
                if self.final:
                    raise
            except AsmError as e:
                raise AsmError(f"{path.name}:{n}: {e}\n    {raw.strip()}") from None

    def do_line(self, path, raw):
        line = strip_comment(raw).strip()
        self.stmt += 1
        if not line:
            return
        m = re.match(r"^(@?[A-Za-z_][A-Za-z0-9_]*):\s*(.*)$", line)
        if m:
            name, line = m.group(1), m.group(2)
            if not name.startswith("@"):
                self.scope = name
            self.define(name, self.pc if self.enum is None else self.enum)
            if not line:
                return
        m = re.match(r"^([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.+)$", line)
        if m:
            try:
                self.define(m.group(1), self.eval(m.group(2)))
            except Unknown:
                if self.final:
                    raise
            return
        word, _, rest = line.partition(" ")
        rest = rest.strip()
        if word.startswith("."):
            return self.directive(path, word.lower(), rest)
        self.instruction(word.upper(), rest)

    def addr(self):
        return self.pc if self.enum is None else self.enum

    def directive(self, path, d, rest):
        args = split_args(rest) if rest else []
        if d == ".org":
            self.pc = self.eval(rest)
        elif d == ".enum":
            self.enum = self.eval(rest)
        elif d == ".ende":
            self.enum = None
        elif d == ".res":
            n = self.eval(args[0])
            if self.enum is not None:
                self.enum += n
            else:
                fill = self.eval(args[1]) if len(args) > 1 else 0
                self.emit(*([fill] * n))
        elif d == ".align":
            n = self.eval(args[0])
            fill = self.eval(args[1]) if len(args) > 1 else 0
            while self.pc % n:
                self.emit(fill)
        elif d in (".byte", ".db"):
            for a in args:
                if a.startswith('"'):
                    self.emit(*a[1:-1].encode("ascii"))
                else:
                    self.emit(self.val8(a))
        elif d in (".word", ".dw"):
            for a in args:
                v = self.safe(a)
                self.emit(v & 0xFF, v >> 8)
        elif d == ".lo":
            for a in args:
                self.emit(self.safe(a) & 0xFF)
        elif d == ".hi":
            for a in args:
                self.emit((self.safe(a) >> 8) & 0xFF)
        elif d == ".include":
            self.do_file(path.parent / rest.strip('"'))
        elif d == ".incbin":
            self.emit(*(path.parent / rest.strip('"')).read_bytes())
        elif d == ".assert":
            if self.final and not self.eval(args[0]):
                raise AsmError(f"assert failed: {args[1] if len(args) > 1 else args[0]}")
        else:
            raise AsmError(f"unknown directive {d}")

    def safe(self, text):
        try:
            return self.eval(text)
        except Unknown:
            if self.final:
                raise
            return 0

    def val8(self, text):
        v = self.safe(text)
        if self.final and not -128 <= v <= 255:
            raise AsmError(f"value {v} does not fit in a byte")
        return v & 0xFF

    def instruction(self, mn, rest):
        if mn not in OPS:
            raise AsmError(f"unknown instruction {mn}")
        table = OPS[mn]
        r = re.sub(r"\s+(?=(?:[^']*'[^']*')*[^']*$)", "", rest)   # spaces outside '...' 
        low = r.lower()
        expr = None
        if not r or low == "a":
            mode = "acc" if "acc" in table else "imp"
        elif "rel" in table:
            mode, expr = "rel", r
        elif r.startswith("#"):
            mode, expr = "imm", r[1:]
        elif low.endswith(",x)") and r.startswith("("):
            mode, expr = "izx", r[1:-3]
        elif low.endswith("),y") and r.startswith("("):
            mode, expr = "izy", r[1:-3]
        elif mn == "JMP" and r.startswith("(") and r.endswith(")"):
            mode, expr = "ind", r[1:-1]
        elif low.endswith(",x"):
            mode, expr = "abx", r[:-2]
        elif low.endswith(",y"):
            mode, expr = "aby", r[:-2]
        else:
            mode, expr = "abs", r
        if mode not in table and mode not in ZP_OF:
            raise AsmError(f"{mn} has no {mode} mode")

        # zero page choice, fixed by the first pass that sees the statement
        if mode in ZP_OF:
            key = self.stmt
            try:
                v = self.eval(expr)
                known = True
            except Unknown:
                if self.final:
                    raise
                v, known = 0, False
            zp = ZP_OF[mode]
            if key not in self.zp_lock:
                self.zp_lock[key] = known and 0 <= v < 256 and zp in table
            if self.zp_lock[key]:
                mode = zp
            elif mode not in table:
                raise AsmError(f"{mn} has no {mode} mode (value ${v:04X})")
        op = table[mode]
        size = SIZE[mode]
        if size == 1:
            self.emit(op)
            return
        v = self.safe(expr)
        if mode == "rel":
            off = v - (self.pc + 2)
            if self.final and not -128 <= off <= 127:
                raise AsmError(f"branch out of range ({off})")
            self.emit(op, off & 0xFF)
        elif size == 2:
            if self.final and not -128 <= v <= 255:
                raise AsmError(f"operand ${v:X} does not fit in a byte")
            self.emit(op, v & 0xFF)
        else:
            if self.final and not 0 <= v <= 0xFFFF:
                raise AsmError(f"operand ${v:X} out of range")
            self.emit(op, v & 0xFF, (v >> 8) & 0xFF)


def assemble(path, base=0x8000, size=0x8000, fill=0xFF):
    """Assemble `path`; return (image bytes for base..base+size, labels)."""
    asm = Assembler()
    out = asm.run(path)
    img = bytearray([fill] * size)
    for a, b in out.items():
        if not base <= a < base + size:
            raise AsmError(f"byte at ${a:04X} is outside ${base:04X}-${base + size - 1:04X}")
        img[a - base] = b
    return bytes(img), asm.labels


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("src", type=Path)
    ap.add_argument("-o", "--out", type=Path, required=True)
    ap.add_argument("--base", type=lambda s: int(s, 0), default=0x8000)
    ap.add_argument("--size", type=lambda s: int(s, 0), default=0x8000)
    ap.add_argument("-l", "--labels", type=Path)
    a = ap.parse_args()
    try:
        img, labels = assemble(a.src, a.base, a.size)
    except AsmError as e:
        sys.exit(f"error: {e}")
    a.out.write_bytes(img)
    if a.labels:
        a.labels.write_text("".join(f"{v:04X} {k}\n" for k, v in sorted(labels.items(), key=lambda kv: kv[1])))


if __name__ == "__main__":
    main()

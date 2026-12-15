#!/usr/bin/env python3
"""Minimal NROM NES model for testing homebrew before it goes on the FPGA.

Not cycle exact: the CPU counts official-opcode cycles, the PPU is a frame
counter (vblank + NMI at the right cycle) and the picture is rendered from
VRAM/OAM once per frame (no mid-frame effects). It is strict where the
NExyS hardware is: undocumented opcodes stop the run (cpu_top halts on them),
and VRAM writes ($2006/$2007) while rendering is on outside vblank are
reported, since they would corrupt the picture on a real PPU.

    python3 tools/nesemu.py game.nes --frames 300 --shot out.png
        [--press "60:start 120:a 130:down"]   (frame:button[+button] ...)

Uses the colours of NExyS.srcs/sources_1/new/nes_palette_pkg.vhd.
"""
import argparse
import re
import sys
from pathlib import Path

CPU_PER_FRAME = 29781
VBL_START = 27394           # scanline 241 dot 1, in CPU cycles
VBL_END = 29667             # scanline 261 dot 1
BUTTONS = ["a", "b", "select", "start", "up", "down", "left", "right"]


def load_palette():
    pkg = Path(__file__).resolve().parent.parent / "NExyS.srcs/sources_1/new/nes_palette_pkg.vhd"
    vals = re.findall(r'x"([0-9A-Fa-f]{3})"', pkg.read_text())
    return [tuple(int(c, 16) * 17 for c in v) for v in vals[:64]]


class Halt(Exception):
    pass


class NES:
    def __init__(self, rom):
        if rom[:4] != b"NES\x1a":
            raise ValueError("not an iNES file")
        prg_len, chr_len = rom[4] * 0x4000, rom[5] * 0x2000
        self.prg = rom[16:16 + prg_len] * (0x8000 // prg_len)
        self.chr = bytearray(rom[16 + prg_len:16 + prg_len + chr_len] or bytes(0x2000))
        self.vertical = bool(rom[6] & 1)
        self.ram = bytearray(0x800)
        self.vram = bytearray(0x800)
        self.pal = bytearray(32)
        self.oam = bytearray(256)
        self.ctrl = self.mask = self.status = 0
        self.oamaddr = 0
        self.v = 0
        self.latch = 0
        self.scroll = [0, 0]
        self.rbuf = 0
        self.buttons = 0
        self.shift = 0
        self.strobe = 0
        self.cycles = 0          # cycles into the current frame
        self.total = 0
        self.frame = 0
        self.nmi_pending = False
        self.warnings = []
        self.a = self.x = self.y = 0
        self.sp = 0xFD
        self.p = 0x24
        self.pc = self.rd16(0xFFFC)
        self.extra = 0

    # ------------------------------------------------------------- bus
    def warn(self, msg):
        if len(self.warnings) < 50:
            self.warnings.append(f"frame {self.frame} pc ${self.pc:04X}: {msg}")

    def rd(self, a):
        if a < 0x2000:
            return self.ram[a & 0x7FF]
        if a < 0x4000:
            return self.ppu_read(a & 7)
        if a == 0x4016:
            b = self.shift & 1
            if not self.strobe:
                self.shift = (self.shift >> 1) | 0x80
            return b | 0x40
        if a >= 0x8000:
            return self.prg[a - 0x8000]
        return 0

    def wr(self, a, d):
        if a < 0x2000:
            self.ram[a & 0x7FF] = d
        elif a < 0x4000:
            self.ppu_write(a & 7, d)
        elif a == 0x4014:
            base = d << 8
            for i in range(256):
                self.oam[(self.oamaddr + i) & 0xFF] = self.rd(base + i)
            self.extra += 513 + (self.total & 1)
        elif a == 0x4016:
            self.strobe = d & 1
            if self.strobe:
                self.shift = self.buttons
        elif a >= 0x8000:
            self.warn(f"write ${d:02X} to ROM ${a:04X}")

    def rd16(self, a):
        return self.rd(a) | self.rd((a + 1) & 0xFFFF) << 8

    # ------------------------------------------------------------- PPU
    def rendering(self):
        return self.mask & 0x18 and not (VBL_START <= self.cycles < VBL_END)

    def vaddr(self, a):
        a &= 0x3FFF
        if a < 0x2000:
            return ("chr", a)
        if a < 0x3F00:
            a &= 0xFFF
            if self.vertical:
                return ("vram", a & 0x7FF)
            return ("vram", (a & 0x3FF) | ((a >> 1) & 0x400))
        a &= 0x1F
        if a & 0x13 == 0x10:
            a &= 0x0F
        return ("pal", a)

    def vget(self, a):
        kind, i = self.vaddr(a)
        return {"chr": self.chr, "vram": self.vram, "pal": self.pal}[kind][i]

    def vset(self, a, d):
        kind, i = self.vaddr(a)
        {"chr": self.chr, "vram": self.vram, "pal": self.pal}[kind][i] = d

    def ppu_read(self, r):
        if r == 2:
            s = self.status
            self.status &= 0x7F
            self.latch = 0
            return s
        if r == 4:
            return self.oam[self.oamaddr]
        if r == 7:
            a = self.v & 0x3FFF
            if a >= 0x3F00:
                d = self.vget(a)
                self.rbuf = self.vget(a - 0x1000)
            else:
                d, self.rbuf = self.rbuf, self.vget(a)
            self.v = (self.v + (32 if self.ctrl & 4 else 1)) & 0x7FFF
            return d
        return 0

    def ppu_write(self, r, d):
        if r == 0:
            if d & 0x80 and not self.ctrl & 0x80 and self.status & 0x80:
                self.nmi_pending = True
            self.ctrl = d
        elif r == 1:
            self.mask = d
        elif r == 3:
            self.oamaddr = d
        elif r == 4:
            self.oam[self.oamaddr] = d
            self.oamaddr = (self.oamaddr + 1) & 0xFF
        elif r == 5:
            self.scroll[self.latch] = d
            self.latch ^= 1
        elif r == 6:
            if self.rendering():
                self.warn("$2006 write while rendering")
            if self.latch == 0:
                self.v = (self.v & 0xFF) | (d & 0x3F) << 8
            else:
                self.v = (self.v & 0xFF00) | d
            self.latch ^= 1
        elif r == 7:
            if self.rendering():
                self.warn(f"$2007 write to ${self.v:04X} while rendering (cycle {self.cycles})")
            self.vset(self.v, d)
            self.v = (self.v + (32 if self.ctrl & 4 else 1)) & 0x7FFF

    def render(self, palette):
        """256x240 RGB bytes from the current PPU state."""
        bg_on, spr_on = self.mask & 0x08, self.mask & 0x10
        idx = bytearray(256 * 240)
        opaque = bytearray(256 * 240)
        bgtab = 0x1000 if self.ctrl & 0x10 else 0
        nt = self.ctrl & 3
        sx, sy = self.scroll[0] + (nt & 1) * 256, self.scroll[1] + (nt >> 1) * 240
        if bg_on:
            for y in range(240):
                wy = (y + sy) % 480
                for x in range(256):
                    wx = (x + sx) % 512
                    base = 0x2000 + (wx // 256) * 0x400 + (wy // 240) * 0x800
                    tx, ty = (wx % 256) // 8, (wy % 240) // 8
                    tile = self.vget(base + ty * 32 + tx)
                    at = self.vget(base + 0x3C0 + (ty // 4) * 8 + tx // 4)
                    pal = (at >> (((ty & 2) << 1) | (tx & 2))) & 3
                    row = bgtab + tile * 16 + (wy & 7)
                    bit = 7 - (wx & 7)
                    c = ((self.chr[row] >> bit) & 1) | (((self.chr[row + 8] >> bit) & 1) << 1)
                    if c:
                        idx[y * 256 + x] = pal * 4 + c
                        opaque[y * 256 + x] = 1
        if spr_on:
            tall = self.ctrl & 0x20
            sptab = 0x1000 if self.ctrl & 8 else 0
            for i in range(63, -1, -1):
                y0, tile, attr, x0 = self.oam[i * 4:i * 4 + 4]
                y0 += 1
                h = 16 if tall else 8
                for r in range(h):
                    y = y0 + r
                    if y >= 240:
                        continue
                    rr = h - 1 - r if attr & 0x80 else r
                    if tall:
                        t = (tile & 0xFE) + (rr >= 8)
                        base = (0x1000 if tile & 1 else 0) + t * 16 + (rr & 7)
                    else:
                        base = sptab + tile * 16 + rr
                    for cx in range(8):
                        x = x0 + cx
                        if x >= 256:
                            continue
                        bit = cx if attr & 0x40 else 7 - cx
                        c = ((self.chr[base] >> bit) & 1) | (((self.chr[base + 8] >> bit) & 1) << 1)
                        if c and not (attr & 0x20 and opaque[y * 256 + x]):
                            idx[y * 256 + x] = 16 + (attr & 3) * 4 + c
        out = bytearray()
        for i in idx:
            col = self.pal[i if i & 3 else 0] & 0x3F
            out += bytes(palette[col])
        return bytes(out)

    # ------------------------------------------------------------- CPU
    def push(self, v):
        self.ram[0x100 + self.sp] = v & 0xFF
        self.sp = (self.sp - 1) & 0xFF

    def pop(self):
        self.sp = (self.sp + 1) & 0xFF
        return self.ram[0x100 + self.sp]

    def nz(self, v):
        self.p = (self.p & 0x7D) | (v & 0x80) | (0 if v else 2)
        return v

    def nmi(self):
        self.push(self.pc >> 8)
        self.push(self.pc)
        self.push((self.p | 0x20) & ~0x10)
        self.p |= 4
        self.pc = self.rd16(0xFFFA)
        self.extra += 7

    def step(self):
        pc = self.pc
        op = self.rd(pc)
        ent = DECODE.get(op)
        if ent is None:
            raise Halt(f"undocumented opcode ${op:02X} at ${pc:04X} (cpu_top halts here)")
        mn, mode, cyc = ent
        self.pc = (pc + 1) & 0xFFFF
        addr = None
        if mode == "imm":
            addr = self.pc
            self.pc += 1
        elif mode == "zp":
            addr = self.rd(self.pc)
            self.pc += 1
        elif mode == "zpx":
            addr = (self.rd(self.pc) + self.x) & 0xFF
            self.pc += 1
        elif mode == "zpy":
            addr = (self.rd(self.pc) + self.y) & 0xFF
            self.pc += 1
        elif mode == "abs":
            addr = self.rd16(self.pc)
            self.pc += 2
        elif mode in ("abx", "aby"):
            b = self.rd16(self.pc)
            addr = (b + (self.x if mode == "abx" else self.y)) & 0xFFFF
            if (b ^ addr) & 0x100 and mn in PAGE_PENALTY:
                cyc += 1
            self.pc += 2
        elif mode == "ind":
            p = self.rd16(self.pc)
            addr = self.rd(p) | self.rd((p & 0xFF00) | ((p + 1) & 0xFF)) << 8
            self.pc += 2
        elif mode == "izx":
            z = (self.rd(self.pc) + self.x) & 0xFF
            addr = self.rd(z) | self.rd((z + 1) & 0xFF) << 8
            self.pc += 1
        elif mode == "izy":
            z = self.rd(self.pc)
            b = self.rd(z) | self.rd((z + 1) & 0xFF) << 8
            addr = (b + self.y) & 0xFFFF
            if (b ^ addr) & 0x100 and mn in PAGE_PENALTY:
                cyc += 1
            self.pc += 1
        elif mode == "rel":
            off = self.rd(self.pc)
            self.pc += 1
            addr = (self.pc + (off - 256 if off & 0x80 else off)) & 0xFFFF
        self.pc &= 0xFFFF
        self.extra = 0
        cyc += getattr(self, "op_" + mn)(addr, mode) or 0
        return cyc + self.extra

    def branch(self, cond, addr):
        if cond:
            extra = 2 if (addr ^ self.pc) & 0xFF00 else 1
            self.pc = addr
            return extra
        return 0

    def adc(self, m):
        r = self.a + m + (self.p & 1)
        self.p = (self.p & 0xBE) | (r > 0xFF) | (0x40 if ~(self.a ^ m) & (self.a ^ r) & 0x80 else 0)
        self.a = self.nz(r & 0xFF)

    def cmp(self, reg, m):
        r = reg - m
        self.p = (self.p & 0xFE) | (r >= 0)
        self.nz(r & 0xFF)

    def rmw(self, addr, mode, f):
        if mode == "acc":
            self.a = self.nz(f(self.a))
        else:
            self.wr(addr, self.nz(f(self.rd(addr))))

    def op_ADC(self, a, m): self.adc(self.rd(a))
    def op_SBC(self, a, m): self.adc(self.rd(a) ^ 0xFF)
    def op_AND(self, a, m): self.a = self.nz(self.a & self.rd(a))
    def op_ORA(self, a, m): self.a = self.nz(self.a | self.rd(a))
    def op_EOR(self, a, m): self.a = self.nz(self.a ^ self.rd(a))
    def op_LDA(self, a, m): self.a = self.nz(self.rd(a))
    def op_LDX(self, a, m): self.x = self.nz(self.rd(a))
    def op_LDY(self, a, m): self.y = self.nz(self.rd(a))
    def op_STA(self, a, m): self.wr(a, self.a)
    def op_STX(self, a, m): self.wr(a, self.x)
    def op_STY(self, a, m): self.wr(a, self.y)
    def op_CMP(self, a, m): self.cmp(self.a, self.rd(a))
    def op_CPX(self, a, m): self.cmp(self.x, self.rd(a))
    def op_CPY(self, a, m): self.cmp(self.y, self.rd(a))

    def op_BIT(self, a, m):
        v = self.rd(a)
        self.p = (self.p & 0x3D) | (v & 0xC0) | (0 if v & self.a else 2)

    def op_ASL(self, a, m):
        def f(v):
            self.p = (self.p & 0xFE) | (v >> 7)
            return (v << 1) & 0xFF
        self.rmw(a, m, f)

    def op_LSR(self, a, m):
        def f(v):
            self.p = (self.p & 0xFE) | (v & 1)
            return v >> 1
        self.rmw(a, m, f)

    def op_ROL(self, a, m):
        def f(v):
            c = self.p & 1
            self.p = (self.p & 0xFE) | (v >> 7)
            return ((v << 1) | c) & 0xFF
        self.rmw(a, m, f)

    def op_ROR(self, a, m):
        def f(v):
            c = self.p & 1
            self.p = (self.p & 0xFE) | (v & 1)
            return (v >> 1) | (c << 7)
        self.rmw(a, m, f)

    def op_INC(self, a, m): self.wr(a, self.nz((self.rd(a) + 1) & 0xFF))
    def op_DEC(self, a, m): self.wr(a, self.nz((self.rd(a) - 1) & 0xFF))
    def op_INX(self, a, m): self.x = self.nz((self.x + 1) & 0xFF)
    def op_INY(self, a, m): self.y = self.nz((self.y + 1) & 0xFF)
    def op_DEX(self, a, m): self.x = self.nz((self.x - 1) & 0xFF)
    def op_DEY(self, a, m): self.y = self.nz((self.y - 1) & 0xFF)
    def op_TAX(self, a, m): self.x = self.nz(self.a)
    def op_TAY(self, a, m): self.y = self.nz(self.a)
    def op_TXA(self, a, m): self.a = self.nz(self.x)
    def op_TYA(self, a, m): self.a = self.nz(self.y)
    def op_TSX(self, a, m): self.x = self.nz(self.sp)
    def op_TXS(self, a, m): self.sp = self.x
    def op_PHA(self, a, m): self.push(self.a)
    def op_PHP(self, a, m): self.push(self.p | 0x30)
    def op_PLA(self, a, m): self.a = self.nz(self.pop())
    def op_PLP(self, a, m): self.p = (self.pop() & 0xEF) | 0x20
    def op_CLC(self, a, m): self.p &= ~1
    def op_SEC(self, a, m): self.p |= 1
    def op_CLI(self, a, m): self.p &= ~4
    def op_SEI(self, a, m): self.p |= 4
    def op_CLV(self, a, m): self.p &= ~0x40
    def op_CLD(self, a, m): self.p &= ~8

    def op_SED(self, a, m):
        self.p |= 8
        self.warn("SED: decimal mode does not exist on the NES")

    def op_NOP(self, a, m): pass
    def op_BCC(self, a, m): return self.branch(not self.p & 1, a)
    def op_BCS(self, a, m): return self.branch(self.p & 1, a)
    def op_BNE(self, a, m): return self.branch(not self.p & 2, a)
    def op_BEQ(self, a, m): return self.branch(self.p & 2, a)
    def op_BPL(self, a, m): return self.branch(not self.p & 0x80, a)
    def op_BMI(self, a, m): return self.branch(self.p & 0x80, a)
    def op_BVC(self, a, m): return self.branch(not self.p & 0x40, a)
    def op_BVS(self, a, m): return self.branch(self.p & 0x40, a)
    def op_JMP(self, a, m): self.pc = a

    def op_JSR(self, a, m):
        r = (self.pc - 1) & 0xFFFF
        self.push(r >> 8)
        self.push(r)
        self.pc = a

    def op_RTS(self, a, m):
        lo = self.pop()
        self.pc = ((self.pop() << 8) | lo) + 1 & 0xFFFF

    def op_RTI(self, a, m):
        self.p = (self.pop() & 0xEF) | 0x20
        lo = self.pop()
        self.pc = (self.pop() << 8) | lo

    def op_BRK(self, a, m):
        raise Halt(f"BRK at ${self.pc - 1:04X}")

    # ------------------------------------------------------------- frames
    def run_frame(self):
        """Run until the start of the next vblank. Returns nothing."""
        vbl_done = self.cycles >= VBL_START
        while True:
            if self.nmi_pending:
                self.nmi_pending = False
                self.nmi()
                self.cycles += 7
            c = self.step()
            self.cycles += c
            self.total += c
            if not vbl_done and self.cycles >= VBL_START:
                vbl_done = True
                self.status |= 0x80
                if self.ctrl & 0x80:
                    self.nmi_pending = True
                return
            if self.cycles >= CPU_PER_FRAME:
                self.cycles -= CPU_PER_FRAME
                self.frame += 1
                vbl_done = False
            if VBL_END <= self.cycles and self.status & 0x80:
                self.status &= 0x7F
                self.status &= ~0x40


MODES_TXT = """
00 BRK imp 7|01 ORA izx 6|05 ORA zp 3|06 ASL zp 5|08 PHP imp 3|09 ORA imm 2|0A ASL acc 2|0D ORA abs 4|0E ASL abs 6
10 BPL rel 2|11 ORA izy 5|15 ORA zpx 4|16 ASL zpx 6|18 CLC imp 2|19 ORA aby 4|1D ORA abx 4|1E ASL abx 7
20 JSR abs 6|21 AND izx 6|24 BIT zp 3|25 AND zp 3|26 ROL zp 5|28 PLP imp 4|29 AND imm 2|2A ROL acc 2|2C BIT abs 4|2D AND abs 4|2E ROL abs 6
30 BMI rel 2|31 AND izy 5|35 AND zpx 4|36 ROL zpx 6|38 SEC imp 2|39 AND aby 4|3D AND abx 4|3E ROL abx 7
40 RTI imp 6|41 EOR izx 6|45 EOR zp 3|46 LSR zp 5|48 PHA imp 3|49 EOR imm 2|4A LSR acc 2|4C JMP abs 3|4D EOR abs 4|4E LSR abs 6
50 BVC rel 2|51 EOR izy 5|55 EOR zpx 4|56 LSR zpx 6|58 CLI imp 2|59 EOR aby 4|5D EOR abx 4|5E LSR abx 7
60 RTS imp 6|61 ADC izx 6|65 ADC zp 3|66 ROR zp 5|68 PLA imp 4|69 ADC imm 2|6A ROR acc 2|6C JMP ind 5|6D ADC abs 4|6E ROR abs 6
70 BVS rel 2|71 ADC izy 5|75 ADC zpx 4|76 ROR zpx 6|78 SEI imp 2|79 ADC aby 4|7D ADC abx 4|7E ROR abx 7
81 STA izx 6|84 STY zp 3|85 STA zp 3|86 STX zp 3|88 DEY imp 2|8A TXA imp 2|8C STY abs 4|8D STA abs 4|8E STX abs 4
90 BCC rel 2|91 STA izy 6|94 STY zpx 4|95 STA zpx 4|96 STX zpy 4|98 TYA imp 2|99 STA aby 5|9A TXS imp 2|9D STA abx 5
A0 LDY imm 2|A1 LDA izx 6|A2 LDX imm 2|A4 LDY zp 3|A5 LDA zp 3|A6 LDX zp 3|A8 TAY imp 2|A9 LDA imm 2|AA TAX imp 2|AC LDY abs 4|AD LDA abs 4|AE LDX abs 4
B0 BCS rel 2|B1 LDA izy 5|B4 LDY zpx 4|B5 LDA zpx 4|B6 LDX zpy 4|B8 CLV imp 2|B9 LDA aby 4|BA TSX imp 2|BC LDY abx 4|BD LDA abx 4|BE LDX aby 4
C0 CPY imm 2|C1 CMP izx 6|C4 CPY zp 3|C5 CMP zp 3|C6 DEC zp 5|C8 INY imp 2|C9 CMP imm 2|CA DEX imp 2|CC CPY abs 4|CD CMP abs 4|CE DEC abs 6
D0 BNE rel 2|D1 CMP izy 5|D5 CMP zpx 4|D6 DEC zpx 6|D8 CLD imp 2|D9 CMP aby 4|DD CMP abx 4|DE DEC abx 7
E0 CPX imm 2|E1 SBC izx 6|E4 CPX zp 3|E5 SBC zp 3|E6 INC zp 5|E8 INX imp 2|E9 SBC imm 2|EA NOP imp 2|EC CPX abs 4|ED SBC abs 4|EE INC abs 6
F0 BEQ rel 2|F1 SBC izy 5|F5 SBC zpx 4|F6 INC zpx 6|F8 SED imp 2|F9 SBC aby 4|FD SBC abx 4|FE INC abx 7
"""
DECODE = {}
for _e in MODES_TXT.replace("\n", "|").split("|"):
    if _e.strip():
        _o, _m, _md, _c = _e.split()
        DECODE[int(_o, 16)] = (_m, _md, int(_c))
PAGE_PENALTY = {"ADC", "AND", "CMP", "EOR", "LDA", "LDX", "LDY", "ORA", "SBC"}


def parse_presses(spec):
    """'60:start 120:a+down' -> {frame: mask}; each press is held 2 frames."""
    out = {}
    for item in spec.split():
        f, _, btns = item.partition(":")
        mask = 0
        for b in btns.split("+"):
            mask |= 1 << BUTTONS.index(b)
        for k in range(int(f), int(f) + 2):
            out[k] = out.get(k, 0) | mask
    return out


def save_png(nes, path, palette):
    from PIL import Image
    img = Image.frombytes("RGB", (256, 240), nes.render(palette))
    img.resize((512, 480), Image.NEAREST).save(path)


def main():
    ap = argparse.ArgumentParser(description="Run a .nes file headless.")
    ap.add_argument("rom", type=Path)
    ap.add_argument("--frames", type=int, default=120)
    ap.add_argument("--press", default="")
    ap.add_argument("--shot", type=Path, help="PNG of the last frame")
    a = ap.parse_args()
    nes = NES(a.rom.read_bytes())
    presses = parse_presses(a.press)
    try:
        for f in range(a.frames):
            nes.buttons = presses.get(f, 0)
            nes.run_frame()
    except Halt as e:
        print("HALT:", e)
    for w in nes.warnings:
        print("warning:", w)
    if a.shot:
        save_png(nes, a.shot, load_palette())
        print("wrote", a.shot)


if __name__ == "__main__":
    main()

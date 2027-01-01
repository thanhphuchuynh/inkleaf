"""Run a static ARM Linux binary under Unicorn with just enough system calls for
`home --sim`. Usage: arm_run.py <binary> args...   Needs pyelftools and unicorn."""
import os, struct, sys, time
from elftools.elf.elffile import ELFFile
from unicorn import *
from unicorn.arm_const import *

mu = Uc(UC_ARCH_ARM, UC_MODE_ARM)
mu.ctl_set_cpu_model(UC_CPU_ARM_CORTEX_A7)
up = lambda v: (v + 4095) & ~4095
elf = ELFFile(open(sys.argv[1], "rb"))
segs = [s for s in elf.iter_segments() if s["p_type"] == "PT_LOAD"]
lo = min(s["p_vaddr"] for s in segs) & ~4095
hi = up(max(s["p_vaddr"] + s["p_memsz"] for s in segs))
mu.mem_map(lo, hi - lo)
for s in segs: mu.mem_write(s["p_vaddr"], s.data())
brk = BRK = 0x40000000; mu.mem_map(BRK, 0x4000000)
nextmap = 0x50000000
STACK = 0x70000000; mu.mem_map(STACK, 0x800000); sp = STACK + 0x700000
strings = STACK + 0x7C0000; ptrs = []
for a in sys.argv[1:]:
    raw = a.encode() + b"\0"; mu.mem_write(strings, raw); ptrs.append(strings); strings += len(raw)
mu.mem_write(strings, b"\x11" * 16)
ph = lo + elf["e_phoff"]
aux = [3, ph, 4, elf["e_phentsize"], 5, elf["e_phnum"], 6, 4096, 9, elf["e_entry"], 16, 0x8000 | 0x1000 | 0x40, 25, strings, 0, 0]
words = [len(ptrs), *ptrs, 0, 0, *aux]
mu.mem_write(sp, struct.pack(f"<{len(words)}I", *words))
mu.reg_write(UC_ARM_REG_SP, sp)
mu.reg_write(UC_ARM_REG_C1_C0_2, mu.reg_read(UC_ARM_REG_C1_C0_2) | 0xF << 20); mu.reg_write(UC_ARM_REG_FPEXC, 0x40000000)
R = [UC_ARM_REG_R0, UC_ARM_REG_R1, UC_ARM_REG_R2, UC_ARM_REG_R3, UC_ARM_REG_R4, UC_ARM_REG_R5]
code = None
def text(p):
    out = b""
    while (c := bytes(mu.mem_read(p, 1))) != b"\0": out += c; p += 1
    return out.decode()
listing = {}
def stat64(st):
    b = bytearray(104); struct.pack_into("<I", b, 16, st.st_mode); struct.pack_into("<q", b, 48, st.st_size); return bytes(b)
def osflags(f):
    return (f & 3) | (os.O_CREAT if f & 0o100 else 0) | (os.O_TRUNC if f & 0o1000 else 0) | (os.O_APPEND if f & 0o2000 else 0)
def call(n, a):
    global brk, nextmap, code
    if n in (1, 248): code = a[0]; mu.emu_stop(); return 0
    if n in (5, 322):
        if n == 322: a = a[1:]
        return os.open(text(a[0]), osflags(a[1]), 0o644)
    if n == 6: os.close(a[0]); return 0
    if n == 3: d = os.read(a[0], a[2]); mu.mem_write(a[1], d); return len(d)
    if n == 4: return os.write(a[0], bytes(mu.mem_read(a[1], a[2])))
    if n in (145, 146):
        total = 0
        for i in range(a[2]):
            base, size = struct.unpack("<II", mu.mem_read(a[1] + 8 * i, 8))
            if not size: continue
            if n == 146: total += os.write(a[0], bytes(mu.mem_read(base, size)))
            else:
                d = os.read(a[0], size); mu.mem_write(base, d); total += len(d)
                if len(d) < size: break
        return total
    if n == 140: 
        off = struct.unpack("<q", struct.pack("<II", a[2], a[1]))[0]
        mu.mem_write(a[3], struct.pack("<q", os.lseek(a[0], off, a[4]))); return 0
    if n == 45:
        if a[0] >= BRK: brk = a[0]
        return brk
    if n == 192:
        size = up(a[1]); p = nextmap; nextmap += size + 4096; mu.mem_map(p, size)
        if not a[3] & 0x20: mu.mem_write(p, os.pread(a[4], a[1], a[5] * 4096))
        return p
    if n == 38:
        os.rename(text(a[0]), text(a[1])); return 0
    if n == 196:
        st = os.lstat(text(a[0])); mu.mem_write(a[1], stat64(st)); return 0
    if n == 195:
        st = os.stat(text(a[0])); mu.mem_write(a[1], stat64(st)); return 0
    if n == 217:
        names = listing.setdefault(a[0], sorted(os.listdir(a[0]))); out = b""
        while names:
            raw = names[0].encode() + b"\0"; size = (19 + len(raw) + 7) & ~7
            if len(out) + size > a[2]: break
            out += (struct.pack("<QqHB", 1, 1, size, 0) + raw).ljust(size, b"\0"); names.pop(0)
        if not out: listing.pop(a[0])
        mu.mem_write(a[1], out); return len(out)
    if n == 91: mu.mem_unmap(a[0], up(a[1])); return 0
    if n == 197 or n == 397:
        name = text(a[1]) if n == 397 else ""
        st = (os.lstat if a[2] & 0x100 else os.stat)(name) if name else os.fstat(a[0])
        if n == 197: mu.mem_write(a[1], stat64(st))
        else:
            b = bytearray(256); struct.pack_into("<Q", b, 40, st.st_size); struct.pack_into("<H", b, 28, st.st_mode & 0xFFFF); mu.mem_write(a[4], bytes(b))
        return 0
    if n == 263: t = time.time(); mu.mem_write(a[1], struct.pack("<II", int(t), 0)); return 0
    if n == 403: t = time.time(); mu.mem_write(a[1], struct.pack("<qq", int(t), 0)); return 0
    if n == 983045: mu.reg_write(UC_ARM_REG_C13_C0_3, a[0]); return 0
    if n == 256: return 1
    if n in (54, 125, 174, 175, 220, 221, 338): return -25 if n == 54 else 0
    raise SystemExit(f"unsupported syscall {n}")
def svc(uc, intno, _):
    a = [mu.reg_read(r) for r in R]
    try: r = call(mu.reg_read(UC_ARM_REG_R7), a)
    except OSError as e: r = -e.errno
    mu.reg_write(UC_ARM_REG_R0, r & 0xFFFFFFFF)
mu.hook_add(UC_HOOK_INTR, svc)
try: mu.emu_start(elf["e_entry"], 0)
except UcError as e:
    raise SystemExit(f"{e} at {mu.reg_read(UC_ARM_REG_PC):#x}")
sys.exit(code)

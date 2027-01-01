# Run the ARM shelf.so under Unicorn and compare it with the native Mac build.
# Needs: pip install pyelftools unicorn
import struct,ctypes
from elftools.elf.elffile import ELFFile
from unicorn import *
from unicorn.arm_const import *
BASE=0x10000000
mu=Uc(UC_ARCH_ARM,UC_MODE_ARM)
mu.ctl_set_cpu_model(UC_CPU_ARM_CORTEX_A15) if hasattr(mu,'ctl_set_cpu_model') else None
mu.mem_map(BASE,0x100000); mu.mem_map(0x20000000,0x100000); mu.mem_map(0x30000000,0x100000)
e=ELFFile(open('package/inkleaf/shelf.so','rb'))
for s in e.iter_segments():
    if s['p_type']=='PT_LOAD': mu.mem_write(BASE+s['p_vaddr'],s.data())
dyn=e.get_section_by_name('.dynsym')
for k in ('.rel.dyn','.rel.plt'):
    for r in e.get_section_by_name(k).iter_relocations():
        a=BASE+r['r_offset']
        if r['r_info_type']==23: v=BASE+struct.unpack('<I',mu.mem_read(a,4))[0]
        else: v=BASE+dyn.get_symbol(r['r_info_sym'])['st_value']
        mu.mem_write(a,struct.pack('<I',v))
sym={s.name:BASE+s['st_value'] for s in dyn.iter_symbols()}
# VFP/NEON is off at reset: allow cp10/cp11, then set FPEXC.EN
mu.reg_write(UC_ARM_REG_C1_C0_2,mu.reg_read(UC_ARM_REG_C1_C0_2)|(0xf<<20)); mu.reg_write(UC_ARM_REG_FPEXC,0x40000000)
def call(f,*a):
    for reg,v in zip((UC_ARM_REG_R0,UC_ARM_REG_R1,UC_ARM_REG_R2,UC_ARM_REG_R3),a): mu.reg_write(reg,v&0xffffffff)
    mu.reg_write(UC_ARM_REG_SP,0x300f0000); mu.reg_write(UC_ARM_REG_LR,0x300ff000)
    try: mu.emu_start(sym[f],0x300ff000,count=1000000)
    except UcError:
        pc=mu.reg_read(UC_ARM_REG_PC); print('fault at',hex(pc-BASE),bytes(mu.mem_read(pc,4)).hex()); raise
    return ctypes.c_int32(mu.reg_read(UC_ARM_REG_R0)).value
class Node(ctypes.Structure): _fields_=[(c,ctypes.c_int) for c in 'x y w h size style action slot'.split()]+[('text',ctypes.c_char_p)]
lib=ctypes.CDLL('build/shelf.so')
def cstr(p):
    return None if not p else bytes(mu.mem_read(p,64)).split(b'\0')[0]
n=0
for tab in range(4):
  for flt in range(4):
    for count,rows in ((0,7),(1,7),(4,7),(7,7),(9,9),(4,4)):
      st=struct.pack('<19i',tab,flt,1,2,count,rows,1,1,rows==9,*([68]*10))
      mu.mem_write(0x20000000,st)
      a=call('ink_layout',0x20000000,0x20001000,128)
      nodes=(Node*128)(); b=lib.ink_layout(st,nodes,128)
      assert a==b>0,(tab,flt,count,a,b)
      for i in range(a):
        v=struct.unpack('<8iI',mu.mem_read(0x20001000+36*i,36)); m=nodes[i]
        assert v[:8]==tuple(getattr(m,c) for c,_ in Node._fields_[:8]) and cstr(v[8])==m.text
      for x in range(5,1000,90):
        for y in range(5,1000,45):
          assert call('ink_hit',0x20001000,a,x,y)==lib.ink_hit(nodes,b,x,y); n+=1
print('ARM matches Mac: 96 layouts,',n,'hit tests')

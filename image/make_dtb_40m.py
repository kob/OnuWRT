#!/usr/bin/env python3
# 从 base 镜像抽 v31 六分区 FDT, 改为 40MB RootfsA, 等长输出到 dtb-40m.dtb
import struct, sys
import os
IMG=os.path.dirname(os.path.abspath(__file__))
B=open(IMG+'/base-mainimg.bin','rb').read()
fdt=bytearray(B[0x21a8:0x21a8+0x3d09])
magic,tot,offs,ost,omem,over,ver,last,szstr,szst=struct.unpack('>10I',fdt[:40])
assert magic==0xd00dfeed and tot==0x3d09
rsvmap=bytes(fdt[40:offs]); st=bytes(fdt[offs:ost]); strs=bytes(fdt[ost:tot])
root={'name':'','children':[],'props':[]}; stack=[root]; p=0; first=True
while p<len(st):
    tag,=struct.unpack('>I',st[p:p+4]); p+=4
    if tag==1:
        e=st.index(b'\0',p); name=st[p:e].decode('ascii','replace'); p=(e+4)&~3
        node={'name':name,'children':[],'props':[]}
        if first: root=node; stack=[node]; first=False
        else: stack[-1]['children'].append(node); stack.append(node)
    elif tag==2:
        if len(stack)>1: stack.pop()
    elif tag==3:
        ln,of=struct.unpack('>II',st[p:p+8]); p+=8
        val=st[p:p+ln]; p=(p+ln+3)&~3
        e=strs.index(b'\0',of); pn=strs[of:e].decode()
        stack[-1]['props'].append({'name':pn,'data':val})
    elif tag==4: pass
    elif tag==9: break
    else: raise Exception('bad tag %d'%tag)
def collect_parts(node, out):
    if node['name']=='partitions':
        out.append(node)
    for c in node['children']:
        collect_parts(c, out)
parts=[]
collect_parts(root, parts)
assert parts, 'no partitions node'
print('partitions nodes found: %d'%len(parts))
LAYOUT=[
 ('b@0','bootloader',0x0,0x80000),
 ('r@80000','romfile',0x80000,0x40000),
 ('k@c0000','KernelA',0xc0000,0x600000),
 ('f@6c0000','RootfsA',0x6c0000,0x2800000),
 ('d@2ec0000','rootfs_data',0x2ec0000,0xab80000),
 ('v@da40000','reserve',0xda40000,0x600000),
 ('c@e040000','factory',0xe040000,0x500000),
]
for i in range(1,len(LAYOUT)):
    assert LAYOUT[i-1][2]+LAYOUT[i-1][3]==LAYOUT[i][2], 'gap at '+LAYOUT[i][0]
assert LAYOUT[-1][2]+LAYOUT[-1][3]==0xe540000
new_children=[{'name':nm,'children':[],'props':[{'name':'label','data':lbl.encode()+b'\0'},{'name':'reg','data':struct.pack('>II',s,sz)}]} for nm,lbl,s,sz in LAYOUT]
for prt in parts:
    prt['children']=[dict(c,children=[],props=[dict(p) for p in c['props']]) for c in new_children]
strings=bytearray(); nameoff={}
def noff(n):
    if n not in nameoff: nameoff[n]=len(strings); strings.extend(n.encode()+b'\0')
    return nameoff[n]
sb=bytearray()
def emit(node):
    sb.extend(struct.pack('>I',1))
    n=node['name'].encode()+b'\0'; sb.extend(n+b'\0'*((-len(n))%4))
    for pr in node['props']:
        d=pr['data']; sb.extend(struct.pack('>III',3,len(d),noff(pr['name']))); sb.extend(d+b'\0'*((-len(d))%4))
    for ch in node['children']: emit(ch)
    sb.extend(struct.pack('>I',2))
emit(root)
fixed=40+len(rsvmap); cur=len(sb)+4
while (fixed+cur)%4:
    sb.extend(b'\0\0\0\4'); cur+=4
sb.extend(struct.pack('>I',9))
nos=fixed; nos_str=fixed+len(sb)
tail=tot-nos_str-len(strings)
assert tail>=0, 'content over by %#x'%(-tail)
strings.extend(b'\0'*tail)
newtot=nos_str+len(strings)
assert newtot==tot
out=bytearray()
out.extend(struct.pack('>10I',0xd00dfeed,newtot,nos,nos_str,40,over,ver,last,len(strings),len(sb)))
out.extend(rsvmap); out.extend(sb); out.extend(strings)
assert len(out)==tot
open(IMG+'/dtb-40m.dtb','wb').write(out)
print('dtb-40m.dtb len=%#x RootfsA=0x2800000 rootfs_data@0x2ec0000 reserve@0xda40000(6MB) factory@0xe040000'%len(out))
import hashlib; print('md5='+hashlib.md5(out).hexdigest())

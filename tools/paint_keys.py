# For every car: find the body's main paint (area-weighted over the visible body, sides counting
# most) as a hue family for coloured cars or a lightness band for white/grey/black ones, so the
# game can respray it. Writes data/paint_keys.json:
#   id -> {"mat": material, "key": [r,g,b] mean sRGB, "hue": 0..1, "sat": bool, "v": HSV value}
import json, os, colorsys
import numpy as np
from PIL import Image
import sys
ROOT=sys.argv[1] if len(sys.argv) > 1 else '.'
cars=json.load(open(f'{ROOT}/data/cars.json'))
CT={5120:np.int8,5121:np.uint8,5122:np.int16,5123:np.uint16,5125:np.uint32,5126:np.float32}
NC={'SCALAR':1,'VEC2':2,'VEC3':3,'VEC4':4}
def acc(g,bins,i):
    a=g['accessors'][i]; bv=g['bufferViews'][a['bufferView']]
    buf=bins[bv['buffer']]; off=bv.get('byteOffset',0)+a.get('byteOffset',0)
    k=NC[a['type']]; dt=np.dtype(CT[a['componentType']]); item=dt.itemsize*k
    stride=bv.get('byteStride') or item
    raw=np.frombuffer(buf,dtype=np.uint8,count=stride*(a['count']-1)+item,offset=off)
    if stride==item:
        arr=raw.view(dt)
    else:
        arr=np.lib.stride_tricks.as_strided(raw,shape=(a['count'],item),strides=(stride,1)).copy().view(dt)
    return arr.reshape(a['count'],k) if k>1 else arr.reshape(-1)
def hsv(rgb):
    mx=rgb.max(1); mn=rgb.min(1); v=mx; s=np.where(mx>1e-6,(mx-mn)/np.maximum(mx,1e-6),0)
    d=np.maximum(mx-mn,1e-6); r,g,b=rgb[:,0],rgb[:,1],rgb[:,2]
    h=np.where(mx==r,((g-b)/d)%6,np.where(mx==g,(b-r)/d+2,(r-g)/d+4))/6.0
    return h%1.0,s,v
CAB_ONLY={'Off_Hauler':-0.9,'Off_Ranchhand':-1.3,'Off_Timberline':-1.1,'Off_Sixer':-1.1}
out={}; imgcache={}
# binary .glb cars (the event prize cars) were keyed by hand: keep what the file has for them
_old=json.load(open(f'{ROOT}/data/paint_keys.json')) if os.path.exists(f'{ROOT}/data/paint_keys.json') else {}
for c in cars:
    path=f"{ROOT}/assets/cars/{c['file']}"; d=os.path.dirname(path)
    if path.endswith('.glb'):
        if c['id'] in _old: out[c['id']]=_old[c['id']]
        continue
    g=json.load(open(path))
    bins=[open(os.path.join(d,b['uri']),'rb').read() for b in g['buffers']]
    body=[n for n in g['nodes'] if n.get('name')=='Body']
    if not body or 'mesh' not in body[0]: continue
    groups={}   # (mat, kind, bin) -> [area, rgb sum, hue vec sum, v sum]
    for prim in g['meshes'][body[0]['mesh']]['primitives']:
        mi=prim.get('material')
        if mi is None: continue
        m=g['materials'][mi]; name=m.get('name',''); ln=name.lower()
        if any(w in ln for w in ('light','vinyl','window','emission','outline')): continue
        pbr=m.get('pbrMetallicRoughness',{})
        if 'baseColorTexture' not in pbr or 'TEXCOORD_0' not in prim['attributes']: continue
        pos=acc(g,bins,prim['attributes']['POSITION']).astype(float)
        idx=acc(g,bins,prim['indices']).astype(int).reshape(-1,3) if 'indices' in prim else np.arange(len(pos)).reshape(-1,3)
        a=pos[idx[:,1]]-pos[idx[:,0]]; b=pos[idx[:,2]]-pos[idx[:,0]]
        cr=np.cross(a,b); nl=np.linalg.norm(cr,axis=1)+1e-12; ny=cr[:,1]/nl
        w=nl*0.5*np.clip((ny+0.25)/0.5,0,1)*(1.0-0.35*np.clip(ny,0,1))
        if c['id'] in CAB_ONLY:
            # work trucks (build 159): the paint is the cab, not the long grey bed or the load behind it
            w=w*((pos[idx].mean(1)[:,2])<CAB_ONLY[c['id']])
        ti=g['textures'][pbr['baseColorTexture']['index']]['source']
        uri=os.path.normpath(os.path.join(d,g['images'][ti]['uri']))
        if uri not in imgcache: imgcache[uri]=np.asarray(Image.open(uri).convert('RGB')).astype(float)/255.0
        img=imgcache[uri]; H,W,_=img.shape
        uv=acc(g,bins,prim['attributes']['TEXCOORD_0']).astype(float)
        tuv=uv[idx]; samples=[tuv[:,0],tuv[:,1],tuv[:,2],tuv.mean(1)]
        for su in samples:
            x=np.clip((su[:,0]%1.0)*W,0,W-1).astype(int); y=np.clip((su[:,1]%1.0)*H,0,H-1).astype(int)
            col=img[y,x]; h,s,v=hsv(col)
            sat=(s>=0.25)&(v>=0.08)
            binv=np.where(sat,np.round(h*24).astype(int)%24,np.round(v*8).astype(int))
            for k in range(len(w)):
                if w[k]<=0: continue
                key=(name,'h' if sat[k] else 'g',int(binv[k]))
                gr=groups.setdefault(key,[0.0,np.zeros(3),np.zeros(2),0.0])
                wk=w[k]/4.0
                gr[0]+=wk; gr[1]+=col[k]*wk; gr[2]+=np.array([np.cos(h[k]*2*np.pi),np.sin(h[k]*2*np.pi)])*wk; gr[3]+=v[k]*wk
    if not groups: continue
    # hue families: a bin plus its neighbours
    def fam(key):
        name,kind,b=key
        if kind=='g': return [key]
        return [(name,'h',(b+o)%24) for o in (-1,0,1) if (name,'h',(b+o)%24) in groups]
    def total(keys): 
        t=[0.0,np.zeros(3),np.zeros(2),0.0]
        for kk in keys:
            gg=groups[kk]; t[0]+=gg[0]; t[1]=t[1]+gg[1]; t[2]=t[2]+gg[2]; t[3]+=gg[3]
        return t
    cands=[]
    for key in groups:
        ks=fam(key); t=total(ks); cands.append((t[0],key,ks,t))
    cands.sort(key=lambda x:-x[0])
    allarea=sum(gg[0] for gg in groups.values())
    best=cands[0]
    def meanv(t): return t[3]/t[0]
    if best[1][1]=='g':
        if meanv(best[3])<0.15:
            for cnd in cands[1:6]:
                if cnd[0]>0.45*best[0] and (cnd[1][1]=='h' or meanv(cnd[3])>=0.15):
                    best=cnd; break
        if best[1][1]=='g':
            need=0.25 if meanv(best[3])<0.15 else 0.75
            for cnd in cands[1:8]:
                if cnd[1][1]=='h' and cnd[0]>need*best[0]:

                    best=cnd; break
    area,key,ks,t=best
    rgb=t[1]/area; hv=t[2]/area; hue=(np.arctan2(hv[1],hv[0])/(2*np.pi))%1.0
    out[c['id']]={'mat':key[0],'key':[round(float(x),4) for x in rgb],'hue':round(float(hue),4),'sat':key[1]=='h',
                  'v':round(float(t[3]/area),4),'share':round(float(area/allarea),3)}
    # a white, grey or tinted body is usually painted in several shades (the pack bakes the
    # panel shading into the atlas): take in the neighbouring lightness bands of the same tint
    # that carry a fair part of the body too (Jesse, Dec 12: only the hood and roof took the
    # colour on a white hatchback). Dark keys stay single-band: below them is trim and tyres.
    if key[1]=='g' and t[3]/area>=0.2:
        nm,_,b0=key
        def tint(gg):
            m=gg[1]/gg[0]; mx=m.max(); mn=m.min(); s_=(mx-mn)/max(mx,1e-6)
            hh=colorsys.rgb_to_hsv(*m)[0]
            return np.array([s_*np.cos(hh*2*np.pi), s_*np.sin(hh*2*np.pi)])
        tc=tint(groups[key]); lo=hi=b0
        for step in (1,-1):
            b=b0; gap=0
            while 1<=b+step<=8:
                b+=step
                gg=groups.get((nm,'g',b))
                if gg is None or gg[0]<0.15*area or np.linalg.norm(tint(gg)-tc)>0.09 or gg[3]/gg[0]<0.2:
                    if gg is None and gap==0 and groups.get((nm,'g',b+step)) is not None and groups[(nm,'g',b+step)][0]>=0.5*area:
                        gap=1; continue
                    break
                if step>0: hi=b
                else: lo=b
        tot=sum(groups[(nm,'g',b)][0] for b in range(lo,hi+1) if (nm,'g',b) in groups)
        out[c['id']].update({'v0':round(max(0.0,(lo-0.5)/8),4),'v1':round(min(1.0,(hi+0.5)/8),4),
            'cx':round(float(tc[0]),4),'cy':round(float(tc[1]),4),'share':round(float(tot/allarea),3)})
json.dump(out,open(f'{ROOT}/data/paint_keys.json','w'),separators=(',',':'))
sh=[v['share'] for v in out.values()]
print(len(out),'cars; share min/median',min(sh),sorted(sh)[len(sh)//2],'; coloured',sum(v['sat'] for v in out.values()))
print(out.get('Car_256'),out.get('Car_011'),out.get('Car_232'))

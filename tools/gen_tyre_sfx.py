# (build 169) the off-road tyre loops (mud, snow, sand): original sounds made from noise; run in assets/sfx/tyres
# and encode with: ffmpeg -i X.wav -c:a libvorbis -q:a 4 -ac 1 X.ogg
import numpy as np, scipy.signal as ss, scipy.io.wavfile as wf, sys
SR=44100; L=4.0; n=int(SR*L); rng=np.random.default_rng(169)
def lp(x,f,o=2): b,a=ss.butter(o,f/(SR/2)); return ss.lfilter(b,a,x)
def bp(x,lo,hi,o=2): b,a=ss.butter(o,[lo/(SR/2),hi/(SR/2)],'band'); return ss.lfilter(b,a,x)
def loopify(x,xf=0.25):
    k=int(SR*xf); out=x[:n].copy(); tail=x[n:n+k]
    w=np.linspace(0,1,k); out[:k]=out[:k]*w+tail*(1-w); return out
N=n+int(SR*0.3)
def events(rate, dur, fn):
    y=np.zeros(N+SR); t=0.0
    while t<N/SR:
        t+=rng.exponential(1/rate); i=int(t*SR)
        e=fn(); y[i:i+len(e)]+=e[:max(0,len(y)-i)]
    return y[:N]
# mud: a low wet churn plus sucks and slaps
def suck():
    d=rng.uniform(0.05,0.16); m=int(SR*d); t=np.arange(m)/SR
    f=rng.uniform(90,220)*(1+1.8*t/d)            # rising pitch: a boot pulled out of mud
    s=np.sin(2*np.pi*np.cumsum(f)/SR)*np.exp(-((t-d*0.6)/(d*0.35))**2)
    return s*rng.uniform(0.3,1.0)
def slap():
    m=int(SR*rng.uniform(0.03,0.08)); s=lp(rng.normal(size=m),rng.uniform(500,1400))*np.exp(-np.arange(m)/(m*0.25))
    return s*rng.uniform(0.4,1.0)
base=lp(rng.normal(size=N),260,3)*0.9 + bp(rng.normal(size=N),300,900)*0.25*(0.6+0.4*np.sin(2*np.pi*np.arange(N)/SR*2.5))
mud=base+events(9,0,suck)*0.9+events(14,0,slap)*0.7
# snow: a dense squeaky crunch
def crunch():
    m=int(SR*rng.uniform(0.008,0.03)); s=bp(rng.normal(size=m),rng.uniform(1500,2600),rng.uniform(3500,6500))
    return s*np.exp(-np.arange(m)/(m*0.3))*rng.uniform(0.3,1.0)
snow=events(90,0,crunch)*1.0+bp(rng.normal(size=N),700,2500)*0.12+lp(rng.normal(size=N),200)*0.3
# sand: a soft hiss that swells and falls, with a few grains
def grain():
    m=int(SR*0.004); return bp(rng.normal(size=m),3000,8000)*rng.uniform(0.1,0.5)
mod=0.65+0.35*lp(rng.normal(size=N),3,1)/0.05
mod=np.clip(mod,0.3,1.2)
sand=bp(rng.normal(size=N),400,3500)*0.5*mod+lp(rng.normal(size=N),180)*0.35+events(60,0,grain)*0.6
for nm,x in [("mud_roll_loop",mud),("snow_roll_loop",snow),("sand_roll_loop",sand)]:
    y=loopify(x); y=y-np.mean(y); y=y/np.max(np.abs(y))*0.8
    wf.write(nm+".wav",SR,(y*32767).astype(np.int16))
    print(nm, round(float(np.sqrt(np.mean(y**2))),3))

"""Find XZ offset of world B relative to A minimising height mismatch in overlap.
python register.py A B dx dz radius step [res]"""
import sys, os, numpy as np
sys.path.insert(0, os.path.dirname(__file__))
import glbmesh, topdown
A,B=sys.argv[1],sys.argv[2]; dx0,dz0,rad,step=map(float,sys.argv[3:7]); res=float(sys.argv[7]) if len(sys.argv)>7 else 4
def hm(name):
    parts=glbmesh.load(os.path.join(topdown.ROOT,"geometry","World%s.glb"%name))
    tl=[(0,(p[2],p[3])) for p in parts if not any(s in p[0] for s in topdown.SKIP)]
    allp=np.concatenate([t[1][0] for t in tl]); x0,z0=allp[:,0].min(),allp[:,2].min()
    w,h=int((allp[:,0].max()-x0)/res)+1,int((allp[:,2].max()-z0)/res)+1
    H,_=topdown.raster(tl,x0,z0,w,h,res); return H,x0,z0
HA,ax,az=hm(A); HB,bx,bz=hm(B)
best=[]
for dx in np.arange(dx0-rad,dx0+rad+1e-6,step):
  for dz in np.arange(dz0-rad,dz0+rad+1e-6,step):
    # B pixel (i,j) -> world A coords = bx+dx+i*res
    oi=int(round((bx+dx-ax)/res)); oj=int(round((bz+dz-az)/res))
    # overlap region in A pixel space
    i0,j0=max(0,oi),max(0,oj); i1=min(HA.shape[1],oi+HB.shape[1]); j1=min(HA.shape[0],oj+HB.shape[0])
    if i1<=i0 or j1<=j0: continue
    a=HA[j0:j1,i0:i1]; b=HB[j0-oj:j1-oj,i0-oi:i1-oi]
    m=~np.isnan(a)&~np.isnan(b)&(a>5)&(b>5)
    n=m.sum()
    if n<200: continue
    d=a[m]-b[m]
    best.append((np.median(np.abs(d-np.median(d))),n,dx,dz,np.median(d)))
best.sort()
for r in best[:10]: print("mad %.2f n %d dx %.1f dz %.1f dy(median A-B) %.2f"%r)

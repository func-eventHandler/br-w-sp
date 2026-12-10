"""Street-only height table: python streets.py WORLD xmin xmax zmin zmax step"""
import sys, os, numpy as np
sys.path.insert(0, os.path.dirname(__file__))
import glbmesh, topdown
name=sys.argv[1]; xa,xb,za,zb,res=map(float,sys.argv[2:7])
parts=glbmesh.load(os.path.join(topdown.ROOT,"geometry","World%s.glb"%name))
tl=[(0,(p[2],p[3])) for p in parts if "Street" in p[0]]
w,h=int((xb-xa)/res),int((zb-za)/res)
H,S=topdown.raster(tl,xa,za,w,h,res)
print("x>"," ".join("%5d"%(xa+i*res) for i in range(w)))
for j in range(h):
    print("%6d"%(za+j*res)," ".join("%5s"%("" if np.isnan(H[j,i]) else "%.0f"%H[j,i]) for i in range(w)))

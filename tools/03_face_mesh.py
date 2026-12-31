"""Apply clean skin to the mesh, close the mouth cavity, add eye/mouth plates."""
import bpy,sys,numpy as np
from scipy import ndimage as nd
work,out=sys.argv[-2:]
bpy.ops.wm.open_mainfile(filepath=work+'/01_prepared.blend')
S=np.load(work+'/skin_depth.npy'); D=np.nan_to_num(np.load(work+'/face_depth.npy'),nan=.3)
def samp(A,x,z): return nd.map_coordinates(A,[(.76-z)/.56*700-.5,(x+.28)/.56*700-.5],order=1,mode='nearest')
o=bpy.data.objects['Azila']; me=o.data; n=len(me.vertices); P=np.empty(n*3,'f4'); me.vertices.foreach_get('co',P); P=P.reshape(-1,3)
px=(P[:,0]+.28)/.56*2100-150; py=(.76-P[:,2])/.56*2100-650
s=samp(S,P[:,0],P[:,2]); e=((px-900)/212)**2+((py-780)/117)**2
m=(e<1)&(P[:,1]<s+.12)&(P[:,1]>s-.03); print('mouth verts',m.sum(),'max push',(P[m,1]-s[m]).max()); P[m,1]=s[m]
me.vertices.foreach_set('co',P.ravel()); me.update()
near=np.abs(P[:,1]-s)<.011
reg=e<1.02
for cx in (425,1375): reg|=((px-cx)/372)**2+((py-300)/300)**2<1
f=np.empty(len(me.polygons)*3,'i4'); me.polygons.foreach_get('vertices',f); f=f.reshape(-1,3)
nor=np.empty(len(f)*3,'f4'); me.polygons.foreach_get('normal',nor); nor=nor.reshape(-1,3)
sel=(near&reg)[f].all(1)&((nor[:,1]<-.2)|m[f].all(1)); print('skin faces',sel.sum())
mat=bpy.data.materials.new('FaceSkin'); mat.use_nodes=True; me.materials[0].name='Body'; me.materials.append(mat)
mi=np.zeros(len(f),'i4'); mi[sel]=1; me.polygons.foreach_set('material_index',mi)
uv=np.empty(len(f)*6,'f4'); L=me.uv_layers[0].data; L.foreach_get('uv',uv); uv=uv.reshape(-1,3,2); q=P[f[sel]]; uv[sel]=np.stack([(q[...,0]+.28)/.56,(q[...,2]-.2)/.56],-1); L.foreach_set('uv',uv.ravel()); me.update()
front=nd.gaussian_filter(nd.minimum_filter(np.minimum(S,np.where(np.abs(D-S)<.006,D,S)),5),2)
def plate(name,x0,y0,w,h,off,nx=48,ny=36):
    gx,gy=np.meshgrid(np.linspace(0,1,nx+1),np.linspace(0,1,ny+1)); X=(150+x0+gx*w)/2100*.56-.28; Z=.76-(650+y0+gy*h)/2100*.56
    V=np.stack([X,samp(front,X,Z)-off,Z],-1).reshape(-1,3); i=lambda a,b:b*(nx+1)+a
    F=[(i(a,b),i(a,b+1),i(a+1,b+1),i(a+1,b)) for b in range(ny) for a in range(nx)]
    k=bpy.data.meshes.new(name); k.from_pydata(V.tolist(),[],F); u=k.uv_layers.new().data; T=np.stack([gx,1-gy],-1).reshape(-1,2)
    for l in k.loops: u[l.index].uv=T[l.vertex_index]
    k.shade_smooth(); k.materials.append(bpy.data.materials.new(name)); bpy.context.scene.collection.objects.link(bpy.data.objects.new(name,k))
plate('EyeLeftView',80,40,680,480,.0015); plate('EyeRightView',1040,40,680,480,.0015); plate('Mouth',660,640,480,320,.003)
bpy.ops.wm.save_as_mainfile(filepath=work+'/03_face.blend')

"""Remove the surplus sixth finger, build the skeleton and skin weights, lighten the mesh, export."""
import bpy,sys,numpy as np
from mathutils import Vector
from scipy.sparse import csr_matrix,diags
from scipy.sparse.csgraph import dijkstra
work,out=sys.argv[-2:]
bpy.ops.wm.open_mainfile(filepath=work+'/03_face.blend')
o=bpy.data.objects['Azila']; me=o.data; bpy.context.view_layer.objects.active=o; o.select_set(True)
bpy.context.scene.frame_set(1)
def arrays():
    P=np.empty(len(me.vertices)*3,'f4'); me.vertices.foreach_get('co',P); P=P.reshape(-1,3).astype(float)
    E=np.empty(len(me.edges)*2,'i4'); me.edges.foreach_get('vertices',E); E=E.reshape(-1,2)
    w=np.linalg.norm(P[E[:,0]]-P[E[:,1]],axis=1)+1e-9
    G=csr_matrix((w,(E[:,0],E[:,1])),shape=(len(P),)*2); return P,E,G+G.T
P,E,G=arrays()
A=csr_matrix((np.ones(len(E)),(E[:,0],E[:,1])),shape=(len(P),)*2); A=A+A.T; A=diags(1/np.maximum(np.asarray(A.sum(1)).ravel(),1))@A
near=lambda P,p:int(np.linalg.norm(P-np.array(p),axis=1).argmin())
for s in (1,-1):
    d=dijkstra(G,indices=near(P,(.801*s,.083,.062)),limit=.09); f=d<.066
    ring=lambda r:P[abs(d-r)<.002].mean(0)
    c=ring(.066); n=ring(.05)-c; n/=np.linalg.norm(n); h=(P[f]-c)@n
    P[f]-=np.outer(np.maximum(h-.004,0)*.97,n); z=d<.085
    for _ in range(25): P[z]+=.5*((A@P)[z]-P[z])
    print('sixth finger verts',f.sum())
me.vertices.foreach_set('co',P.astype('f4').ravel()); me.update()
mod=o.modifiers.new('d','DECIMATE'); mod.ratio=.3; bpy.ops.object.modifier_apply(modifier='d')
P,E,G=arrays(); X=P[:,0]; Y=P[:,1]; Z=P[:,2]; n=len(P); print('after decimate verts',n,'tris',len(me.polygons))
ss=lambda a,b,x:(lambda t:t*t*(3-2*t))(np.clip((x-a)/(b-a),0,1))
bones={'Root':((0,0,-.95),(0,0,-.80),None),'Hips':((0,0,-.38),(0,0,-.26),'Root'),'Spine':((0,0,-.26),(0,0,-.11),'Hips'),
       'Chest':((0,0,-.11),(0,.01,.03),'Spine'),'UpperChest':((0,.01,.03),(0,.02,.19),'Chest'),
       'Neck':((0,.02,.19),(0,.02,.27),'UpperChest'),'Head':((0,.02,.27),(0,.02,.9),'Neck')}
Wt={}
# base colour per vertex tells scarf, dress and hair apart
im=max((i for i in bpy.data.images if i.name.startswith('Image_0')),key=lambda i:i.size[0]); wd,ht=im.size
px=np.empty(wd*ht*4,'f4'); im.pixels.foreach_get(px); px=px.reshape(ht,wd,4)[...,:3]
lv=np.empty(len(me.loops),'i4'); me.loops.foreach_get('vertex_index',lv); luv=np.empty(len(lv)*2,'f4'); me.uv_layers[0].data.foreach_get('uv',luv); luv=luv.reshape(-1,2)
cv=np.full((n,3),.9); cl=px[(luv[:,1]*ht).astype(int).clip(0,ht-1),(luv[:,0]*wd).astype(int).clip(0,wd-1)]; cv[lv]=cl
lum=cv.mean(1); print('colour range',lum.min(),lum.max())
scarf=((lum>.40)&(cv[:,0]-cv[:,2]>.035)&(Z<.12)&(Z>-.36)).astype(float)
Adj=csr_matrix((np.ones(len(E)),(E[:,0],E[:,1])),shape=(n,n)); Adj=Adj+Adj.T; Adj=diags(1/np.maximum(np.asarray(Adj.sum(1)).ravel(),1))@Adj
for _ in range(25): scarf=.4*scarf+.6*(Adj@scarf)  # soft edge: the scarf is fused to the dress
hd=ss(.20,.315,Z); nk=ss(.12,.23,Z)*(1-hd); rest=1-hd-nk
uc=ss(-.05,.10,Z)*rest; ch=ss(-.19,-.03,Z)*(rest-uc); sp=ss(-.33,-.18,Z)*(rest-uc-ch)
Wt.update(Head=hd,Neck=nk,UpperChest=uc,Chest=ch,Spine=sp,Hips=rest-uc-ch-sp)
def take(name,share,src):
    """move a share of the listed bones' weight to a new bone"""
    Wt[name]=np.zeros(n)
    for q in src: m=Wt[q]*share; Wt[q]=Wt[q]-m; Wt[name]+=m
for s,side in ((1,'Left'),(-1,'Right')):
    x=X*s
    # arm surface = reached from the wrist without climbing over the draped scarf
    d=dijkstra(G,indices=np.flatnonzero((abs(x-.60)<.006)&(Z>0)&(Z<.2)),min_only=True,limit=1.0); d[~np.isfinite(d)]=1
    armlike=1-ss(.05,.12,d-np.abs(.60-x)); armlike=np.where(x>.42,1,armlike)
    arm=ss(.235,.37,x)*armlike*ss(-.10,.03,np.where(x>.40,1,Z))
    k=(x>.15)&(x<.45)
    A=csr_matrix((np.ones(len(E)),(E[:,0],E[:,1])),shape=(n,n)); A=A+A.T; A=diags(1/np.maximum(np.asarray(A.sum(1)).ravel(),1))@A
    for _ in range(40): arm[k]=.5*arm[k]+.5*(A@arm)[k]
    for b in ('Head','Neck','UpperChest','Chest','Spine','Hips'): Wt[b]=Wt[b]*(1-arm)
    bones[side+'Shoulder']=((.07*s,.01,.14),(.27*s,0,.115),'UpperChest'); take(side+'Shoulder',ss(.08,.25,x)*ss(-.06,.08,Z),('UpperChest','Chest','Neck'))
    fore=ss(.42,.52,x); hand=ss(.637,.672,x)
    U,F,H=(side+q for q in ('UpperArm','LowerArm','Hand'))
    bones[U]=((.27*s,0,.115),(.47*s,0,.107),side+'Shoulder'); bones[F]=((.47*s,0,.107),(.645*s,-.005,.09),U); bones[H]=((.645*s,-.005,.09),(.75*s,-.01,.098),F)
    Wt[U]=arm*(1-fore); Wt[F]=arm*fore*(1-hand); Wt[H]=arm*hand
    thumb=np.flatnonzero((x>.69)&(x<.76)); thumb=thumb[Y[thumb].argmin()]
    tips={'Thumb':thumb,'Index':near(P,(.82*s,-.062,.124)),'Middle':near(P,(.829*s,-.031,.124)),'Ring':near(P,(.838*s,.008,.086)),'Little':near(P,(.817*s,.046,.074))}
    ds={q:np.nan_to_num(dijkstra(G,indices=i,limit=.12),posinf=9) for q,i in tips.items()}
    own=np.argmin(np.stack(list(ds.values())),0)
    for fi,(q,d) in enumerate(ds.items()):
        J=(.066,.042,.022) if q=='Thumb' else (.072,.048,.025)
        c=lambda r:P[(abs(d-r)<.0045)&(own==fi)].mean(0)
        pts=[c(J[0]),c(J[1]),c(J[2]),P[tips[q]]]
        # keep joints on the finger's straight axis: base ring can lean toward the palm
        ax=pts[2]-c(J[1]); 
        w0=(1-ss(J[0]-.008,J[0]+.010,d))*(own==fi); w1=1-ss(J[1]-.006,J[1]+.006,d); w2=1-ss(J[2]-.005,J[2]+.005,d)
        nm=[f'{side}{q}{t}' for t in ('Proximal','Intermediate','Distal')]
        for t in range(3): bones[nm[t]]=(tuple(pts[t]),tuple(pts[t+1]),H if t==0 else nm[t-1])
        full=w0*Wt[H]; Wt[H]=Wt[H]-full; Wt[nm[0]]=full*(1-w1); Wt[nm[1]]=full*w1*(1-w2); Wt[nm[2]]=full*w1*w2
        print(side,q,np.round(pts,3).tolist())
# legs stay planted while the hips move; the seam is hidden under the skirt
for s,side in ((1,'Left'),(-1,'Right')):
    bones[side+'Leg']=((.09*s,0,-.70),(.09*s,0,-.93),'Root'); take(side+'Leg',(1-ss(-.815,-.785,Z))*(X*s>0),('Hips',))
# skirt: 8 directions, 2 joints each
ang=np.arctan2(X,-Y); low=1-ss(-.60,-.46,Z); down=1-ss(-.42,-.27,Z)
total=Wt['Hips']*down; Wt['Hips']=Wt['Hips']-total
for i in range(8):
    t=i*np.pi/4; w=np.clip(1-np.abs((ang-t+np.pi)%(2*np.pi)-np.pi)/(np.pi/4),0,1)
    r=lambda z,q=t:(float(np.sin(q)*np.interp(z,[-.78,-.3],[.36,.20])),float(-np.cos(q)*np.interp(z,[-.78,-.3],[.27,.17])),z)
    bones[f'Skirt{i}A']=(r(-.30),r(-.53),'Hips'); bones[f'Skirt{i}B']=(r(-.53),r(-.78),f'Skirt{i}A')
    Wt[f'Skirt{i}A']=total*w*(1-low); Wt[f'Skirt{i}B']=total*w*low
torso=('UpperChest','Chest','Spine','Hips')
for s,side in ((1,'Left'),(-1,'Right')):
    bones['Scarf'+side]=((.12*s,-.20,.02),(.13*s,-.25,-.25),'UpperChest'); take('Scarf'+side,scarf*ss(-.02,.05,X*s)*(Y<-.03)*(1-ss(-.16,.03,Z)),torso)
bones['ScarfBack']=((0,.19,.12),(0,.27,-.25),'UpperChest'); take('ScarfBack',scarf*ss(.03,.12,Y)*(1-ss(-.14,.12,Z)),torso)
for q in ('ScarfLeft','ScarfRight','ScarfBack','Skirt0B'): print(q,'verts',int((Wt[q]>.3).sum()))
arm=bpy.data.armatures.new('Rig'); rig=bpy.data.objects.new('Rig',arm); bpy.context.scene.collection.objects.link(rig)
bpy.ops.object.select_all(action='DESELECT'); bpy.context.view_layer.objects.active=rig; rig.select_set(True); bpy.ops.object.mode_set(mode='EDIT')
for b,(h,t,p) in bones.items():
    e=arm.edit_bones.new(b); e.head=h; e.tail=t; e.parent=arm.edit_bones[p] if p else None
bpy.ops.object.mode_set(mode='OBJECT')
names=list(Wt); M=np.stack([Wt[b] for b in names],1); M[M<.004]=0
drop=np.argsort(-M,1)[:,4:]; np.put_along_axis(M,drop,0,1); M/=M.sum(1,keepdims=True)
for j,b in enumerate(names):
    g=o.vertex_groups.new(name=b); q=np.round(M[:,j],3)
    for v in np.unique(q[q>0]): g.add(np.flatnonzero(q==v).tolist(),float(v),'REPLACE')
for nme in ('EyeLeftView','EyeRightView','Mouth'):
    k=bpy.data.objects[nme]; k.vertex_groups.new(name='Head').add(list(range(len(k.data.vertices))),1,'REPLACE')
for k in [o]+[bpy.data.objects[q] for q in ('EyeLeftView','EyeRightView','Mouth')]:
    k.parent=rig; k.modifiers.new('a','ARMATURE').object=rig
bpy.ops.wm.save_as_mainfile(filepath=work+'/04_rigged.blend')
bpy.ops.export_scene.gltf(filepath=out+'/azila.glb',export_format='GLB',export_yup=True,export_animations=False)

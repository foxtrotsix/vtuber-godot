"""Working copy of azila.glb: UVs baked, seams welded; plus front-projected face colour and depth maps."""
import bpy,bmesh,sys,os,numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
src,out=sys.argv[-2:]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
o=[x for x in bpy.context.scene.objects if x.type=='MESH'][0]; me=o.data
uv=me.uv_layers[0].data; a=np.empty(len(uv)*2,np.float32); uv.foreach_get('uv',a); a=a.reshape(-1,2)
a[:,0]=a[:,0]*15.9880428+.000244; a[:,1]=1-((1-a[:,1])*15.980217+.001221); uv.foreach_set('uv',a.ravel())
for n in me.materials[0].node_tree.nodes:
    if n.type=='MAPPING':
        for l in list(n.outputs[0].links):
            t=l.to_socket; me.materials[0].node_tree.links.remove(l)
bpy.context.view_layer.objects.active=o; o.select_set(True)
o.parent=None; bpy.ops.object.transform_apply(location=True,rotation=True,scale=True)
bm=bmesh.new(); bm.from_mesh(me); bmesh.ops.remove_doubles(bm,verts=bm.verts,dist=1e-6); bm.to_mesh(me); bm.free()
if me.attributes.get('custom_normal'): me.attributes.remove(me.attributes['custom_normal'])
me.shade_smooth(); o.name='Azila'
print('VERTS',len(me.vertices),'FACES',len(me.polygons))
for im in bpy.data.images: im.pack()
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(out,'01_prepared.blend'))
# face window: x -.28..+.28, z .20...76
N=700; S=.56; cz=.48
bvh=BVHTree.FromObject(o,bpy.context.evaluated_depsgraph_get())
D=np.full((N,N),np.nan,np.float32)
for j in range(N):
    z=cz+S/2-(j+.5)/N*S
    for i in range(N):
        h=bvh.ray_cast(Vector((-S/2+(i+.5)/N*S,-2,z)),Vector((0,1,0)))
        if h[0]: D[j,i]=h[0].y
np.save(os.path.join(out,'face_depth.npy'),D)
s=bpy.context.scene; s.render.engine='BLENDER_WORKBENCH'; s.display.shading.light='FLAT'; s.display.shading.color_type='TEXTURE'; s.view_settings.view_transform='Standard'
s.render.resolution_x=s.render.resolution_y=2100
cd=bpy.data.cameras.new('c'); cd.type='ORTHO'; cd.ortho_scale=S; cam=bpy.data.objects.new('c',cd); s.collection.objects.link(cam); s.camera=cam
cam.location=(0,-5,cz); cam.rotation_euler=(np.pi/2,0,0); s.render.filepath=os.path.join(out,'face_color.png'); bpy.ops.render.render(write_still=True)

"""Split the painted face into layers: clean skin, iris, lashes, and a smooth face height map."""
import sys; sys.path.insert(0,sys.argv[3])
import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage as nd
from scipy.interpolate import PchipInterpolator
W,OUT=sys.argv[1:3]
def fill(a,valid):
    """push-pull fill of invalid pixels"""
    a=np.atleast_3d(a).astype(np.float64); w=valid.astype(np.float64); acc=np.zeros_like(a); done=np.zeros(w.shape)
    res=np.where(valid[...,None],a,0); left=~valid
    for s in (3,6,12,24,48,96,192,384):
        k=1 if s<24 else min(8,s//6)   # wide blurs run on a reduced grid
        H,Wd=w.shape; ph,pw=-H%k,-Wd%k
        red=lambda m:np.pad(m,((0,ph),(0,pw)),mode='edge').reshape((H+ph)//k,k,(Wd+pw)//k,k).mean((1,3))
        def blur(m):
            m=nd.gaussian_filter(red(m),s/k,truncate=3)
            return m if k==1 else nd.zoom(m,k,order=1,grid_mode=True,mode='nearest')[:H,:Wd]
        g=blur(w); ok=left&(g>(.08 if s<192 else .001))
        if ok.any():
            for c in range(a.shape[2]): res[...,c][ok]=(blur(a[...,c]*w)/np.maximum(g,1e-9))[ok]
        left&=~ok
        if not left.any(): break
    sm=np.stack([nd.gaussian_filter(res[...,c],7) for c in range(a.shape[2])],-1)
    b=nd.gaussian_filter((~valid).astype(float),3)[...,None]*(~valid)[...,None]
    return res*(1-b)+sm*b
I=np.asarray(Image.open(W+'/face_color.png').convert('RGB')).astype(np.float64); N=I.shape[0]
D=np.load(W+'/face_depth.npy'); D=np.nan_to_num(D,nan=.3); h=-D
def ell(cx,cy,rx,ry,n,k=1):
    y,x=np.mgrid[:n,:n]; return ((x/k-cx)/rx)**2+((y/k-cy)/ry)**2<1
OX,OY=150,650
# --- geometry (700 px grid) ---
K=700/2100
rise=h-nd.grey_opening(h,size=(41,41)); frame=rise>.009; rgb7=np.asarray(Image.fromarray(I.astype('u1')).resize((700,700),1)).astype(float); skinny=(rgb7[...,0]>235)&(rgb7[...,2]>170); skinny[:400]=False; ridge=(rise>.0035)&~skinny; ridge=nd.binary_dilation(ridge,iterations=3)
mouth=ell(OX+900,OY+780,215,120,700,K)
S=fill(D,~(ridge|mouth))[...,0]; S=nd.gaussian_filter(S,2)
np.save(W+'/skin_depth.npy',S.astype('f4')); print('mouth cavity depth',(D-S)[mouth].max(),'ridge%',ridge.mean())
# --- skin ---
R=np.asarray(Image.fromarray(ridge).resize((N,N),0)); R=nd.binary_dilation(R,iterations=6)
FR=nd.binary_dilation(np.asarray(Image.fromarray(frame).resize((N,N),0)),iterations=5)
lum=I.mean(2)
bad=R|(lum<195)
for cx in (OX+425,OX+1375): bad|=ell(cx,OY+275,345,222,N)
bad|=ell(OX+900,OY+785,220,125,N); bad|=ell(OX+900,OY+535,22,30,N)&False
bad=nd.binary_dilation(bad,iterations=4)
skin=fill(I,~bad); Image.fromarray(skin.clip(0,255).astype('u1')).save(OUT+'/face_skin.png')
# --- eyes ---
U=[(200,300),(215,232),(250,187),(300,160),(360,149),(450,147),(540,152),(590,172),(630,207),(665,247),(688,300)]
L=[(200,310),(225,385),(290,435),(370,462),(460,466),(560,460),(620,435),(665,385),(688,315)]
bw,bh=680,480
curves={}
for name,x0,cx in (('left',80,462),('right',1040,1348)):
    m=name=='right'; f=lambda P:sorted(((1800-x if m else x),y) for x,y in P)
    xs=np.arange(bw)+x0; out=[]
    for P in (f(U),f(L)):
        px,py=np.array(P,float).T; out.append(PchipInterpolator(px,py)(xs.clip(px[0],px[-1])))
    u,l=out; end=(xs<f(U)[0][0])|(xs>f(U)[-1][0]); mid=(u+l)/2; u=np.where(end,mid,u); l=np.where(end,mid,l); u-=40; l-=40
    A=I[OY+40:OY+40+bh,OX+x0:OX+x0+bw]; sk=skin[OY+40:OY+40+bh,OX+x0:OX+x0+bw]; fr=FR[OY+40:OY+40+bh,OX+x0:OX+x0+bw]
    yy=np.arange(bh)[:,None]
    a=((sk.mean(2)-A.mean(2)-14)/120).clip(0,1); a[nd.binary_dilation(fr,iterations=2)]=0
    white=(yy>u+3)&(yy<l-1); a[white]=0
    inner=((xs-(OX and (425 if not m else 1375)))/315)**2+((yy+40-310)/255)**2>1; a[inner&((xs>425) if not m else (xs<1375))]=0
    lab,n=nd.label(a>.25); big=nd.sum(a>.25,lab,range(1,n+1)); keep=np.isin(lab,1+np.flatnonzero(np.array(big)>150)); a*=nd.binary_dilation(keep,iterations=3)
    rgb=fill(A,(a>.85))
    for tag,sel in (('upper',yy<mid-40),('lower',yy>=mid-40)):
        Image.fromarray(np.dstack([rgb.clip(0,255),255*a*np.broadcast_to(sel,a.shape)]).astype('u1')).save(f'{OUT}/lash_{tag}_{name}.png')
    c=np.stack([u,l],0)/bh; curves[name]=c
    # iris
    cy=305; r=200; J=I[OY+cy-r:OY+cy+r,OX+cx-r:OX+cx+r]; yy,xx=np.mgrid[-r:r,-r:r]
    q=np.hypot(xx/160,yy/180); col=(np.arange(2*r)+cx-r-x0).clip(0,bw-1)
    ok=(yy+r+cy-r-40>u[col]+7)&(yy+cy-40<l[col]-14)&(q<.97); J=fill(J,ok)
    ring=((q-.93)/.05).clip(0,1)[...,None]; J=J*(1-ring)+np.array([38,14,12])*ring
    al=((1.0-q)/.012).clip(0,1); Image.fromarray(np.dstack([J.clip(0,255),255*al]).astype('u1')).save(f'{OUT}/iris_{name}.png')
# lid curves: row0/1 left upper/lower, row2/3 right; 32-bit float raw for Godot
np.concatenate([curves['left'],curves['right']]).astype('<f4').tofile(OUT+'/lids.bin')

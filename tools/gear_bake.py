"""Bake game-space geometry. From the project root with NumPy installed:

python3 tools/gear_bake.py .cache/gear/parts.dat
godot --headless --path pc -s ../tools/gear_pack.gd -- "$PWD/.cache/gear/parts.dat"

Models are built in millimetres then stored in metres. The fitted hand is the
CC0 HM08 hand included in gear_grip.bin. The closed, back, bevel and
relaxed shapes have identical topology, including the finger webs.
"""
from functools import lru_cache
from math import cos, sin, pi, acos, asin, exp, atan2
from pathlib import Path
import struct
import sys
import numpy as np

ROOT = Path(__file__).resolve().parents[1]
OUT = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / '.cache/gear/parts.dat'
OUT.parent.mkdir(exist_ok=True, parents=True)
TAU = pi*2
INK = '0a1825'
RUBBER = '122334'
CARBON = '123448'
STORM = '2c5773'
PEARL = 'f6fcf6'
CITRON = 'e2fc45'
CORAL = 'ff5237'
SKIN = 'c88864'

@lru_cache(None)
def rgb(c):
    return np.array(list(bytes.fromhex(c)), dtype=float)


def tint(c, k):
    return rgb(c)*k if isinstance(c, str) else np.array(c)*k


def unit(v):
    return v / np.maximum(1e-10, np.linalg.norm(v, axis=-1, keepdims=True))


def smooth(a,b,x):
    x = np.clip((x-a)/(b-a),0,1)
    return x*x*(3-2*x)


def normals(vertices, faces):
    n = np.zeros_like(vertices, dtype=float)
    a,b,c = vertices[faces].transpose(1,0,2)
    area = np.cross(b-a, c-a)
    for i in range(3):
        np.add.at(n, faces[:,i], area)
    return unit(n)


class Parts:
    def __init__(self):
        self.vertices, self.colors, self.tris = [], [], []

    def grid(self, nx, ny, make, reverse=False, wrap_x=True, wrap_y=False):
        m,n = nx+int(not wrap_x),ny+int(not wrap_y)
        base = len(self.vertices)
        for j in range(n):
            for i in range(m):
                p, color = make(i/nx,j/ny,i,j)
                self.vertices.append(p)
                if isinstance(color, str):
                    color = rgb(color)
                self.colors.append(color)
        for j in range(ny):
            for i in range(nx):
                a,b = base+j*m,base+((j+1)%n)*m
                corners = [a+i,a+(i+1)%m,b+(i+1)%m,b+i]
                if reverse:
                    corners = corners[::-1]
                a,b,c,d = corners
                self.tris.extend(((a,b,c),(a,c,d)))

    def lathe(self, rows, nx=32, transform=None):
        # Rings increase along Y. Coordinates are given as (height, radius).
        def ring(u, t, i, j):
            y,r,col = rows[j]
            a = TAU*u
            if transform:
                return transform(a,y,r,col,i,j)
            return (r*cos(a), y, r*sin(a)), col
        self.grid(nx,len(rows)-1,ring,reverse=True)

    def rod(self, a, b, ra, col, rb=None, sides=6):
        a,b = np.array(a),np.array(b)
        axis = unit(b-a)
        right = np.cross(axis, (1,0,0) if abs(axis[0]) < .9 else (0,0,1))
        right = unit(right)
        up = np.cross(axis,right)
        def circle(u,t,i,j):
            r = ra if j==0 or rb is None else rb
            v = right*cos(u*TAU)+up*sin(u*TAU)
            return (a if j==0 else b)+r*v, col
        self.grid(sides,1,circle)

    def pack(self,name):
        packed(name,self.vertices,self.tris,self.colors)


def packed(name, vertices, faces, colors, alpha=None, targets=()):
    v = np.asarray(vertices, dtype=float)
    f = np.asarray(faces, dtype=np.int32)
    c = np.asarray(colors, dtype=float)
    if alpha is None:
        alpha = np.full(len(v),255)
    rgba = np.clip(np.round(np.column_stack([c,alpha])),0,255).astype(np.uint8)
    n = normals(v,f)
    assert np.isfinite(v).all() and np.isfinite(n).all() and np.isfinite(c).all()
    # Degenerate pole vertices use the nearest well-defined radial vector.
    mask = np.linalg.norm(n,axis=1)<.5
    n[mask] = unit(v[mask]-v.mean(axis=0))
    assert f.min() >= 0 and f.max() < len(v)
    print(name,len(v),'vertices',len(f),'tris',len(targets),'targets')
    stream.write(struct.pack('<16sIIII', name.encode(), len(v), len(f), len(targets), 0))
    stream.write((v*.001).astype('<f4').tobytes())
    stream.write(n.astype('<f4').tobytes())
    stream.write(rgba.tobytes())
    stream.write(f[:,[0,2,1]].astype('<i4').tobytes())
    for t in targets:
        stream.write((t*.001).astype('<f4').tobytes())
        stream.write(normals(t,f).astype('<f4').tobytes())


def subdiv(value, faces):
    # Catmull-Clark, including boundary treatment at the end of the forearm.
    # Split the four shapes, skinning and colour masks in one operation.
    count = len(value)
    nf = len(faces)
    centre = value[faces].mean(axis=1)
    all_edges = np.sort(np.stack([faces, np.roll(faces,-1,axis=1)],axis=2).reshape(-1,2))
    edges,index,n = np.unique(all_edges,axis=0,return_inverse=True,return_counts=True)
    index = index.reshape(nf,4)
    mid = value[edges].mean(axis=1)
    edge_c = 2*mid
    np.add.at(edge_c,index.ravel(),np.repeat(centre,4,axis=0))
    edge_c /= 4
    edge_c[n==1] = mid[n==1]
    vcentre = np.zeros_like(value)
    vmean = np.zeros_like(value)
    np.add.at(vcentre,faces.ravel(),np.repeat(centre,4,axis=0))
    np.add.at(vmean,edges.ravel(),np.repeat(mid,2,axis=0))
    degree = np.bincount(edges.ravel()).reshape(-1,1)
    points = (vcentre+2*vmean)/(degree**2)+(1-3/degree)*value
    bd = edges[n==1]
    if len(bd):
        avg = np.zeros_like(value)
        np.add.at(avg, bd.ravel(),value[bd[:,::-1].ravel()])
        border = np.unique(bd)
        points[border] = .75*value[border] + .125*avg[border]
    fi = np.arange(nf).repeat(4).reshape(nf,4)
    quads = np.stack([faces,index+count,fi+count+len(edges),np.roll(index,1,axis=1)+count],axis=-1)
    return np.vstack([points,edge_c,centre]),quads.reshape(-1,4)


def hand():
    data = Path(__file__).with_name("gear_grip.bin").read_bytes()
    n, nf = struct.unpack_from('<HH',data,0)
    shapes = np.frombuffer(data,'<i2',count=n*12,offset=4).reshape(4,n,3)/100.
    weights = np.frombuffer(data,'u1',count=n*2,offset=4+24*n).reshape(n,2)/255.
    flex = np.frombuffer(data,'u1',count=n,offset=4+26*n)
    q = np.frombuffer(data,'<u2',count=4*nf,offset=4+27*n+n%2).reshape(nf,4).astype(np.int64)
    all_data, q = subdiv(np.column_stack([*shapes,weights,flex]),q)
    forms = all_data[:,:12].reshape(-1,4,3).transpose(1,0,2).copy()
    nail, tips, flex = all_data[:,12:15].T
    # Preserve the pads at a snug distance from the tapered overgrip.
    for v in forms:
        d = np.linalg.norm(v[:,[0,2]],axis=1)
        v[:,[0,2]] *= np.maximum(1,(14.5-.007*v[:,1])/d)[:,None]
    v = forms[0]
    cols = rgb(SKIN)+tips[:,None]*(rgb('e78f70')-rgb(SKIN))*.42
    cols += nail[:,None]*(rgb('f5c1ac')-cols)*.7
    radius = np.linalg.norm(v[:,[0,2]],axis=1)
    ao = .70+.30*smooth(14,25,radius)
    # Ambient occlusion into the folds between close fingers.
    facing = unit(v[:,[0,2]])
    palm = smooth(-10,18,v[:,0])
    ao *= .965+.035*facing[:,1]+.02*palm
    cuff = -((v-[38,-46,52])@np.array([0,.502,-.865]))
    ao *= 1-.27*smooth(22,32,cuff)
    cols *= ao[:,None]
    triangles = q[:,[0,1,2,0,2,3]].reshape(-1,3)
    # Godot stores normals as unit directions. Use absolute blend targets,
    # including the open-finger versions of the two alternate thumb grips.
    relaxed = forms[3]-forms[0]
    packed('grasp',v,triangles,cols,flex,[*forms[1:],forms[1]+relaxed,forms[2]+relaxed])


def free_fingers():
    """The left hand, extracted from the CC0 skin in the athlete mesh.

    gear_open.bin stores local finger pivots, the palm vertices, paired bone
    weights and triangulated quads. The axes are radial X, distal Y, dorsal Z.
    All three forms share one continuous surface, including all finger webs.
    """
    path = Path(__file__).with_name("gear_open.bin")
    with path.open("rb") as f:
        n,m = struct.unpack("<HH",f.read(4))
        bones = np.fromfile(f,'<i2',60).reshape(5,4,3)*.01
        v = np.fromfile(f,'<i2',3*n).reshape(n,3)*.01
        w = np.fromfile(f,'u1',3*n).reshape(n,3)
        faces = np.fromfile(f,'<u2',m*3).reshape(m//2,6)
    assert np.all(faces[:,0]==faces[:,3]) and np.all(faces[:,2]==faces[:,4])
    q = faces[:,[0,1,2,5]].astype(np.int64)
    weights = np.zeros((n,16))
    ids = np.maximum(0, w[:,:2].astype(int)-10)
    weights[np.arange(n),ids[:,0]] += 1-w[:,2]/255.
    weights[np.arange(n),ids[:,1]] += w[:,2]/255.

    def rx(a):
        return np.array([[1,0,0],[0,cos(a),-sin(a)],[0,sin(a),cos(a)]])
    def ry(a):
        return np.array([[cos(a),0,sin(a)],[0,1,0],[-sin(a),0,cos(a)]])
    def rz(a):
        return np.array([[cos(a),-sin(a),0],[sin(a),cos(a),0],[0,0,1]])
    def rotation(u):
        u=unit(np.asarray(u))
        return rx(atan2(u[2],u[1])) @ rz(-asin(u[0]))

    # Fit the ends of the two finger pads to opposite sides of one feather.
    # The release first lifts the index away, then relaxes the other digits.
    hold=np.array([[10,72,125],[40,105,144],[49,121,153],[56,127,157]])
    open_index=np.array([[5,57,94],[35,96,135],[45,109,139],[50,113,144]])
    relaxed=np.array([[11,26,40],[17,45,64],[22,52,76],[30,59,82]])
    splay=np.array([[7,-2,-4],[-4,-2,1],[-11,-4,2],[-18,-8,2]])
    thumb_closed=np.array([[.33,.81,-.48],[.016,.844,-.545],[-.135,.918,-.37]])
    thumb_open=np.array([[.47,.72,-.52],[.31,.87,-.39],[.12,.94,-.31]])
    H=unit(np.array([.69,.49,-.54]))
    R=unit(np.cross(H,[0,1,0]))
    palm=np.array([R,H,np.cross(R,H)]).T
    d=unit(H*[1,0,1])
    centre=palm@[30,120,-54]+d*30 - [0,74,0]

    def shape(phase):
        skin = weights[:,:1]*v
        nail = np.zeros(n)
        tip = np.zeros(n)
        thumb=thumb_closed+(thumb_open-thumb_closed)*[0,.55,.82][phase]
        bends=[hold,open_index,relaxed][phase]
        for i in range(5):
            cursor = bones[i,0].copy()
            for j in range(3):
                a,b = bones[i,j:j+2]
                init = rotation(b-a)
                if i==0:
                    target=rotation(thumb[j]) @ ry((.34 if j==0 else .84)*[1,.81,.44][phase])
                else:
                    target=rx(-bends[i-1,j]*pi/180) @ rz(-splay[i-1,j]*pi/180)
                turn=target @ init.T
                delta=(v-a)@turn.T
                skin += weights[:,[1+i*3+j]] * (delta+cursor)
                if j==2:
                    x,y,z=((v-a)@init).T
                    reach = np.linalg.norm(a-b)
                    mask = (x/(5.6 if i<4 else 4.3))**2+((y-.64*reach)/6.4)**2
                    nail = np.maximum(nail,np.clip(1.9-1.35*mask,0,1)*(z>2)*weights[:,i*3+3])
                    tip += weights[:,i*3+3]
                cursor += turn @ (b-a)
        for i,k in enumerate([-1.07,1.12]):
            idx = i*3+3
            shift = palm.T@(d*k+np.array([0.,[-5.4,-4.7][i],0.]))
            amount = np.clip(weights[:,idx]+weights[:,idx-1]*.49+weights[:,idx-2]*.15,0,1)
            skin += amount[:,None]*shift*(1-phase*.5)
        # Move the cut under the elastic cuff. Blend the oval hand into the
        # circular wrist section to keep both sides connected during pronation.
        radius = np.linalg.norm(skin[:,[0,2]],axis=1)
        h = -v[:,1]
        width = (21.+.112*h)*(1.-.33*smooth(35,51,h))
        scale=1+smooth(-6,21,h)*(width/np.maximum(.001,radius)-1)
        skin[:,[0,2]] *= scale[:,None]
        return skin,nail,tip

    forms=[]
    for k in range(3):
        skin,nail,tip=shape(k)
        forms.append(skin)
    # Relax only the deformed joints. Keep nails and most of the palm fixed.
    edges=np.stack([q,np.roll(q,-1,axis=1)],axis=2).reshape(-1,2)
    degree=np.bincount(edges[:,0],minlength=n)
    blend=1-weights.max(1)
    k=np.clip(.09+1.12*blend,0,.65)
    for form in forms:
        for _ in range(2):
            mean=np.zeros_like(v)
            np.add.at(mean,edges[:,0],form[edges[:,1]])
            form += (mean/np.maximum(1,degree)[:,None]-form)*k[:,None]
    flex = 255*smooth(24,-19,v[:,1])
    all_data, q = subdiv(np.column_stack([*forms,nail,tip,flex]),q)
    shapes = all_data[:,:9].reshape(-1,3,3).transpose(1,0,2).copy()
    nail,tip,flex=all_data[:,9:12].T
    colors = rgb(SKIN)+tip[:,None]*(rgb('e78f70')-rgb(SKIN))*.51
    colors += nail[:,None]*(rgb('f5c1ac')-colors)*.63
    skin=shapes[0]
    near=skin@palm.T-centre
    origin=np.array([-23.,70.,19.])
    colors *= (1.-.18*smooth(20,0,np.linalg.norm(near-origin,axis=1)))[:,None]
    colors *= (1.-.29*smooth(23.,33.,-skin[:,1]))[:,None]
    colors *= (.94+.06*smooth(-27.,13.,skin[:,2]))[:,None]
    triangles = q[:,[0,1,2,0,2,3]].reshape(-1,3)
    packed('pinch',skin,triangles,colors,flex,shapes[1:])


def forearm():
    # Wrist at y=0, elbow at y=270. Slightly flat on the ulnar side.
    body = Parts()
    profile = [(27,22.4,.64),(36,24,.78),(60,25.5,.85),(84,27,.77),(93,28,.75),
               (99,29,.89),(106,30,.97),(122,32.4,1),(152,36.8,1),(183,39.6,1),
               (210,40.6,.99),(236,39.5,.98),(268,36.8,.97),(288,35.3,.96),
               (301,31,.91),(312,20,.89),(317,.08,.85)]
    def shape(a,y,r,c,i,j):
        flex = sin(pi*smooth(32,312,y))
        x = r*cos(a)*(.966-.036*flex) + 4*flex
        z = r*sin(a)*(1.01+.038*flex) - 4*flex
        c = c*(1+.045*sin(a-.35))
        return (x,y,z), tint(SKIN,c)
    body.lathe(profile,32,shape)
    body.pack('arm')
    band = Parts()
    rows = [(32,21,'091422'),(30,23.4,INK),(30.3,25.7,RUBBER),(32,27.1,STORM),
            (34,27.5,'142c46'),(36,27.7,'142c46'),(36.3,27.7,CORAL),(40.8,28.1,CORAL),
            (41.4,28.2,'182935'),(44,28.5,'182935'),(44.3,28.6,PEARL),(45.4,28.6,PEARL),
            (45.7,28.6,'1a3253'),(52,29.5,'1c3656'),(76,32.4,'172d49'),(79.4,32.7,'183459'),
            (79.6,32.8,CITRON),(81.6,32.9,CITRON),(81.85,33.0,INK),(84.1,33.1,INK),
            (84.4,33.1,STORM),(87.2,33.3,STORM),(87.4,33.4,'182f4d'),(91,33.6,'142849'),
            (92.7,33.2,STORM),(94.2,32.2,'0f233a'),(93.9,30,'071322'),(92,26,'0a1527')]
    def knit(a,y,r,c,i,j):
        rib = cos(44*a)
        r += .155*rib
        return (r*cos(a), y, r*sin(a)),tint(c,.97+.06*rib)
    band.lathe(rows,88,knit)
    band.pack('knit')


def point(t,d=0,z=0):
    return ((103.5+d)*sin(t)*(1+.044*cos(t)),(130+d)*cos(t),z)


def hoop():
    p = Parts()
    # Flat inner fillet at the grommets, two raised rails on either side.
    section = [(5.15,0,.37),(5.86,2.8,.46),(6.31,3.6,.83),(6.24,5.2,1.06),
               (5.52,6.5,1.18),(3.2,8.2,1.06),(.3,8.8,1),(-3.5,7.3,.96),
               (-5.4,5.2,.87),(-5.9,2.6,.61),(-6.0,0,.42),
               (-5.9,-2.6,.61),(-5.4,-5.2,.87),(-3.5,-7.3,.96),
               (.3,-8.8,1),(3.2,-8.2,1.06),(5.52,-6.5,1.18),(6.24,-5.2,1.06),
               (6.31,-3.6,.83),(5.86,-2.8,.46)]
    bands = [(0,CITRON),(.125,INK),(.152,PEARL),(.17,CARBON),(.34,STORM),(.39,INK),
             (.707,CORAL),(.944,PEARL),(.966,CARBON),(1.000,CORAL),(1.055,INK),
             (1.29,CARBON),(1.335,STORM),(1.442,CITRON),(1.584,CARBON),(1.67,INK),
             (1.758,CITRON),(1.781,INK),(1.816,STORM),(2.08,CARBON),(2.27,PEARL),
             (2.309,CORAL),(2.552,INK),(2.602,CORAL),(2.637,CARBON),(2.81,STORM),
             (2.839,INK),(3.002,CITRON),(3.032,INK)]
    stations = sorted(set([i/152*TAU for i in range(152)] +
                       [(s*a+.0012*b)%TAU for a,c in bands if a for s in [-1,1] for b in [-1,1]]))
    def section_color(u,t,i,j):
        a = stations[j]
        d,z,bright = section[i]
        q = a if a<=pi else TAU-a
        sweep = .035*sin(4*q)*z/8.5
        tone = next(col for edge,col in reversed(bands) if q>=edge)
        if i in (0,1,19):
            tone = INK
        if tone in (INK,CARBON,STORM) and i in (4,16):
            tone = STORM
        if i in (8,12) and tone in (INK,CARBON):
            tone = '143448'
        return point(a+sweep,d,z),tint(tone,bright)
    p.grid(len(section),len(stations),section_color,wrap_y=True)
    # Actual cord endpoints rather than evenly spaced decorative holes.
    pins = []
    for j in range(-11,11):
        x = (j+.5)*8.65
        for s in (1,-1):
            a = asin(x/103.5)
            if s<0:a=pi-a
            for k in range(5):
                a = asin(x/(103.5*(1+.044*cos(a))))
                if s<0:a=pi-a
            pins.append(a)
    for j in range(-11,12):
        a = acos(j*9.8/130)
        pins.extend([a,-a])
    for a in pins:
        p.rod(point(a,-7.6),point(a,-5.37),1.47,'0d2335',1.84,8)
        p.rod(point(a,4.85),point(a,6.32),1.55,'091627',1.86,8)
    p.pack('frame')

    p = Parts()
    profile = [(-379,5.4,INK),(-370,4.4,CARBON),(-364,4.3,STORM),
               (-362,4.3,CITRON),(-357,4.3,CITRON),(-356.7,4.3,INK),
               (-349,4.25,INK),(-348,4.25,PEARL),(-346,4.25,PEARL),(-345,4.25,INK),
               (-313,4.1,CARBON),(-301,4.1,STORM),(-279,4.05,CARBON),(-274,4.05,INK),
               (-263,4.04,INK),(-262,4.04,CORAL),(-250,4.04,CORAL),(-249,4.04,INK),
               (-239,4.03,INK),(-238,4.03,PEARL),(-235,4.03,PEARL),(-234,4.02,INK),
               (-207,4.01,CARBON),(-191,4,CARBON),(-190,4,CITRON),(-177,4,CITRON),
               (-176,4,STORM),(-172,4,CARBON),(-165,4.08,INK),(-163,4.16,CORAL),
               (-159,4.29,CORAL),(-158,4.33,INK),(-151,4.8,CARBON),(-149,5.05,STORM),
               (-147.5,5.44,INK),(-142,6.61,INK),(-138,8.15,CARBON),(-134.5,9.5,INK),
               (-132,9.7,INK),(-130,9.35,INK)]
    def shaft(a,y,r,c,i,j):
        tinting = 1 if c not in [INK,CARBON,STORM] else .87+.14*cos(2*a)+.31*cos(5*a+(.03*y))
        return (r*cos(a),y,sin(a)*r*(1-.13*smooth(-151,-132,y))), tint(c,tinting)
    p.lathe(profile,16,shaft)
    p.pack('shaft')

    p = Parts()
    def octagon(a,y,r,c,i,j):
        d = (a+pi/8)%(pi/4)-pi/8
        r *= .957/cos(d)
        return (r*cos(a),y,r*sin(a)), c
    # Fine helical ridge tucked under the finishing tape at each end.
    def grip(u,t,i,j):
        a = TAU*u
        y = -520+145*t
        wrap = (u-y/17)%1
        seam = .56*exp(-((wrap-.05)/.037)**2)
        flat = smooth(-517,-505,y)*(1-smooth(-389,-377,y))
        r = 15.01-(y+450)*.006 + .76*(1-smooth(-520,-500,y))
        r += flat*(.13*cos(wrap*TAU)-seam)
        c = tint('e2dec8',(.89+.08*flat+.024*cos(wrap*TAU)-.32*seam))
        return octagon(a,y,r,c,i,j)
    p.grid(40,188,grip,reverse=True)
    def base(a,y,r,c,i,j):
        return octagon(a,y,r,tint(c,1.0+.042*cos(a*8)),i,j)
    p.lathe([(-530,.05,INK),(-530,8.3,INK),(-530,8.6,CITRON),(-530,10.12,CITRON),
             (-530,10.6,INK),(-530,14.8,INK),(-529.2,17.0,CARBON),(-528,17.98,STORM),
             (-525,18.08,INK),(-524.7,18.04,CORAL),(-522.3,18.01,CORAL),(-522,18.0,INK),
             (-520,17.6,RUBBER),(-516,16.4,INK),(-511,15.5,INK),(-510,14.38,INK)],40,base)
    p.lathe([(-386,14,INK),(-385.8,15.12,INK),(-384,15.13,STORM),(-383.7,15.13,INK),
             (-380.5,15.14,RUBBER),(-380.2,15.14,CITRON),(-377.7,15.1,CITRON),
             (-377.5,15.12,INK),(-375,15,INK),(-373,14.7,CARBON),(-371.3,13.64,STORM),
             (-365.7,7.8,CARBON),(-364,6.26,INK),(-363.1,5.52,INK),(-363,4.25,INK)],40,base)
    p.pack('wrap')


def shuttle():
    bird = Parts()
    # Leather wrapped cork base, dual winding and sixteen overlapping vanes.
    cork = [(-13,.1,'c1aa83'),(-13,10.6,'d7c7a7'),(-12.7,12.42,'fff1dc'),(-11.2,12.7,'f5edd9'),
            (-10.96,12.76,'103c33'),(-10.6,12.88,'125339'),(-9.9,13.03,'1f9b57'),
            (-6.78,13.05,'229e60'),(-6.3,12.97,'135232'),(-6.0,12.82,'fbf3d7'),
            (-5.3,12.78,'fff8dd'),(-4.94,12.77,'d9cdb0'),(-4.75,12.77,'e0d0ab'),
            (-4.4,12.78,'fff6db'),(-2,12.78,'fff6de'),(0,12.62,'fff3d8')]
    for t in [.14,.29,.43,.58,.75,.96,1.16,1.36,1.51,pi/2-.001]:
        cork.append((12.1*sin(t),12.62*cos(t),'ffefd1' if t<1.18 else 'f7e3c8'))
    bird.lathe(cork,32)
    for j in range(16):
        a = j*TAU/16
        def feather(x,y,z):
            return (x*cos(a)-z*sin(a),y,z*cos(a)+x*sin(a))
        bird.rod(feather(0,-12,10.14),feather(2.4,-39,19.4),.88,'e1d5ba',.61,5)
        bird.rod(feather(2.4,-39,19.4),feather(4.84,-72,30.38),.61,'ede3c9',.17,4)
        def leaf(u,t,i,k):
            # A shallow fold, slight curvature and asymmetric vane around a quill.
            d = u*2-1
            width = 2.65+4.5*smooth(0,.31,t)+.23*cos(t*17+d)*smooth(.74,1,t)
            x = 2.2+3*t+width*d
            y = -34.8-38.1*t-.88*abs(d)*(2*t-1)+.29*cos(4*t+j)
            z = 18.28+12.57*t-.93*d**2-1.67*d+.25*cos(4*t+j+.13*d)
            crest = .925+.080*cos(pi*d*.83)+.009*cos(3*j)+.019*sin(k*3.6+abs(d))
            crest *= .82+.18*smooth(0.,.30,t)
            return feather(x,y,z),tint('fffdf2',crest)
        bird.grid(6,9,leaf,reverse=True,wrap_x=False)
    for y in [-20.6,-29.4]:
        r = 10.14-(y+12)*.343
        bird.lathe([(y-.51,r-.5,'d6d1bd'),(y-.5,r+.8,'f4eedb'),(y-.1,r+1.08,'fff9ee'),
                    (y+.34,r+1.04,'fbf5e8'),(y+.56,r+.63,'e5d9bf'),(y+.53,r-.53,'c4c0a5')],32)
    bird.pack('quill')
    # A closed support for the sub-pixel readability pass. One silhouette,
    # so individual feather edges cannot sparkle as the bird spins.
    contour = Parts()
    contour.lathe([(y,r,INK) for y,r in [
        (-74,.01),(-74,30.5),(-72.6,31.4),(-37,19.5),(-29,17.2),
        (-14,11.9),(-11,12.7),(-7,13),(.8,12.65),(5,11.52),(8.9,8.47),
        (11,5.23),(12.1,1.2),(12.1,.01)]],24)
    contour.pack('contour')


with OUT.open('wb') as stream:
    hand()
    free_fingers()
    forearm()
    hoop()
    shuttle()

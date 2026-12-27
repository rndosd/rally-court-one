"""Bake deterministic dappled lighting for the outdoor surface."""
from pathlib import Path
from scipy.ndimage import gaussian_filter, map_coordinates
import numpy as np
from PIL import Image
r=np.random.default_rng(117)
dim=1024
def noise(f):
    x=np.arange(dim)*float(f)/dim
    return map_coordinates(r.normal(0.,1.,(f,f)),np.meshgrid(x,x),order=3,mode='grid-wrap')
field = sum(noise(n)*w for n,w in [(4,.43),(9,.38),(18,.28),(31,.24),(62,.21),(164,.19),(256,.15)])
g=gaussian_filter(np.clip(field*1.8+.52,.065,.96),1.35,mode='wrap')
Image.fromarray((255*g).astype('uint8')).save(Path(__file__).resolve().parents[1]/'pc/park/shade.png')

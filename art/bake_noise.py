"""Bake seamless multiscale brush/noise channels used by stone, river and sky."""
from pathlib import Path
import numpy as np
from PIL import Image
rng=np.random.default_rng(7348)
n=512
def layer(cells):
    grid=rng.random((cells,cells))
    p=np.arange(n)*cells/n
    i=p.astype(int); f=p-i; f=f*f*(3-2*f)
    a=grid[i[:,None],i]; b=grid[i[:,None],(i+1)%cells]
    c=grid[(i[:,None]+1)%cells,i];d=grid[(i[:,None]+1)%cells,(i+1)%cells]
    return (a*(1-f)+b*f)*(1-f[:,None])+(c*(1-f)+d*f)*f[:,None]
def fbm(base):
    v=sum(layer(base*2**i)*.52**i for i in range(5))
    return np.clip((v-np.percentile(v,.5))/(np.percentile(v,99.5)-np.percentile(v,.5)),0,1)
channels=np.stack([fbm(5),fbm(13),fbm(29)],axis=-1)
Image.fromarray((channels*255).astype('uint8')).save(Path(__file__).resolve().parents[1]/'assets/canyon/brush_noise.png')

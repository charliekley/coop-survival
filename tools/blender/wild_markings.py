"""Bake pigment into rest-pose vertices. Run with Python and NumPy on the original GLBs.
Leaves textures, rig weights, UVs and animated pivots intact. No runtime mesh processing.
"""
from pathlib import Path
import json
import struct
import numpy as np


def pigment(species, xyz):
    x, y, z = xyz.T
    u = abs(x)
    sin, cos = np.sin, np.cos
    # Each mask runs from the original hide through a colored band into a deep edge.
    if species == 'lantern_grazer':
        mask = cos(36*z + 13*u + 4*sin(8*y)) + .46*cos(27*y)
        tint = [.11, .45, .5]
    elif species == 'drifter':
        angle = np.arctan2(y, u)
        mask = cos(angle*12 + 1.3*sin(6*z)) + .28*cos(24*z)
        tint = [.56, .23, .92]
    elif species == 'wreck_crawler':
        mask = sin(25*(z+.48*u) + .82*cos(11*y))
        tint = [.86, .36, .095]
    elif species == 'spire_mantis':
        mask = cos(14*y - 5*u + 2.6*sin(6*z))
        tint = [.25, .65, .12]
    elif species == 'stalker':
        mask = cos(19*z - 8*u + 3*sin(4*y+3*z)) + .34*sin(16*y)
        tint = [.105, .14, .32]
    elif species == 'moss_leviathan':
        mask = sin(4.4*z+sin(x*3)+cos(y*4)) + .54*cos(3*x+1.7*y)
        tint = [.2, .63, .36]
    elif species == 'burrow_maw':
        mask = cos(np.arctan2(x,z)*16 + 2*sin(y*4)) + .52*cos(y*15)
        tint = [.83, .24, .08]
    else:
        raise ValueError(species)
    weight = np.clip((mask+.25)*1.2, 0, 1)[:,None]
    return np.rint(255*(1-weight*(1-np.array(tint)))).astype('u1')


def bake(path):
    raw = path.read_bytes()
    n = struct.unpack_from('<I',raw,12)[0]
    doc = json.loads(raw[20:20+n])
    binary = bytearray(raw[28+n:])
    views, accessors = doc['bufferViews'], doc['accessors']
    for mesh in doc['meshes']:
        for part in mesh['primitives']:
            attr = part['attributes']
            if 'COLOR_0' in attr or 'TEXCOORD_0' not in attr:
                continue
            a = accessors[attr['POSITION']]
            view = views[a['bufferView']]
            assert a['type']=='VEC3' and a['componentType']==5126
            start = view.get('byteOffset',0)+a.get('byteOffset',0)
            pts = np.ndarray((a['count'],3),'<f4',binary,start,(view.get('byteStride',12),4)).copy()
            color = np.full((a['count'],4),255,dtype='u1')
            color[:,:3] = pigment(path.stem,pts)
            views.append(dict(buffer=0,byteOffset=len(binary),byteLength=color.nbytes,target=34962))
            binary.extend(color.tobytes())
            attr['COLOR_0'] = len(accessors)
            accessors.append(dict(bufferView=len(views)-1,componentType=5121,normalized=True,count=a['count'],type='VEC4'))
    doc['buffers'][0]['byteLength']=len(binary)
    meta = json.dumps(doc,separators=(',',':')).encode()
    meta += b' '*(-len(meta)%4)
    path.write_bytes(struct.pack('<4sIII4s',b'glTF',2,28+len(meta)+len(binary),len(meta),b'JSON') + meta + struct.pack('<I4s',len(binary),b'BIN\0') + binary)


if __name__=='__main__':
    for model in (Path(__file__).resolve().parents[2]/'assets/models/creatures').glob('*.glb'):
        bake(model)

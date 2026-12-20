import * as THREE from 'three';
import { Tree } from '/node_modules/@dgreenheck/ez-tree/build/ez-tree.es.js';
const tl = new THREE.TextureLoader();
const cards = {};
for (const n of ['broad','small','needle','fern']) { const t = tl.load('/'+n+'_card.png'); t.colorSpace = THREE.SRGBColorSpace; t.anisotropy = 4; cards[n]=t; }
function base(){ return JSON.parse(JSON.stringify(new Tree().options)); }
function deep(a,b){ for(const k in b){ if(b[k]&&typeof b[k]==='object'&&!Array.isArray(b[k])) {a[k]=a[k]||{}; deep(a[k],b[k]);} else a[k]=b[k]; } return a; }
export function build(spec){
  const t = new Tree(); const o = deep(base(), spec.opts); t.loadFromJson(o); t.generate();
  // leaves: own card, crown-volume normals so clusters shade as one mass
  const lg = t.leavesMesh.geometry; lg.computeBoundingBox();
  const c = new THREE.Vector3(); lg.boundingBox.getCenter(c);
  const sz = new THREE.Vector3(); lg.boundingBox.getSize(sz);
  const p = lg.attributes.position, n = lg.attributes.normal;
  const v = new THREE.Vector3();
  for (let i=0;i<p.count;i++){ v.set((p.getX(i)-c.x)/sz.x,(p.getY(i)-c.y)/sz.y*0.6+0.75,(p.getZ(i)-c.z)/sz.z).normalize(); n.setXYZ(i,v.x,v.y,v.z); }
  n.needsUpdate = true;
  t.leavesMesh.material = new THREE.MeshLambertMaterial({ map: cards[spec.card], side: THREE.DoubleSide, alphaTest: 0.45, color: new THREE.Color(spec.leafTint||0xffffff) });
  t.branchesMesh.material.color = new THREE.Color(spec.barkTint||0x9a8a78);
  t.scale.setScalar(spec.scale||0.2);
  return t;
}
export const SPECS = {
 fig: { card:'broad', scale:0.22, barkTint:0xe6d6c2, opts:{ seed: 9, bark:{type:'oak',textureScale:{x:1,y:6}},
   branch:{ levels:3, angle:{1:58,2:52,3:40}, children:{0:5,1:4,2:4}, force:{direction:{x:0,y:1,z:0},strength:0.004},
     gnarliness:{0:0.05,1:0.12,2:0.2,3:0.1}, length:{0:18,1:17,2:9,3:4}, radius:{0:2.2,1:0.75,2:0.6,3:0.6},
     sections:{0:8,1:5,2:3,3:2}, segments:{0:9,1:5,2:3,3:3}, start:{1:0.42,2:0.25,3:0.2}, taper:{0:0.6,1:0.55,2:0.65,3:0.7}, twist:{0:0.1,1:0.2,2:0,3:0}},
   leaves:{ billboard:'double', angle:35, count:6, start:0.0, size:5.0, sizeVariance:0.4, alphaTest:0.45 } } },
 podocarp: { card:'needle', scale:0.2, barkTint:0xd9b9a0, opts:{ seed: 5, bark:{type:'pine',textureScale:{x:1,y:8}},
   branch:{ levels:3, angle:{1:42,2:40,3:35}, children:{0:6,1:4,2:3}, force:{direction:{x:0,y:1,z:0},strength:-0.006},
     gnarliness:{0:0.08,1:0.12,2:0.18,3:0.05}, length:{0:40,1:20,2:8,3:3}, radius:{0:1.4,1:0.6,2:0.55,3:0.5},
     sections:{0:8,1:5,2:3,3:2}, segments:{0:7,1:4,2:3,3:3}, start:{1:0.62,2:0.45,3:0.3}, taper:{0:0.75,1:0.6,2:0.7,3:0.7}, twist:{0:0,1:0.15,2:0,3:0}},
   leaves:{ billboard:'double', angle:20, count:6, start:0.3, size:4.4, sizeVariance:0.35, alphaTest:0.45 } } },
 smallleaf: { card:'small', scale:0.2, barkTint:0xe0d4c4, opts:{ seed: 3, bark:{type:'oak',textureScale:{x:1,y:6}},
   branch:{ levels:3, angle:{1:48,2:50,3:45}, children:{0:6,1:4,2:3}, force:{direction:{x:0,y:1,z:0},strength:0.01},
     gnarliness:{0:0.08,1:0.15,2:0.2,3:0.1}, length:{0:24,1:13,2:7,3:3}, radius:{0:1.3,1:0.6,2:0.6,3:0.6},
     sections:{0:8,1:6,2:4,3:2}, segments:{0:8,1:5,2:3,3:3}, start:{1:0.35,2:0.2,3:0.2}, taper:{0:0.7,1:0.6,2:0.7,3:0.7}, twist:{0:0,1:0.1,2:0,3:0}},
   leaves:{ billboard:'double', angle:40, count:8, start:0.0, size:3.0, sizeVariance:0.4, alphaTest:0.45 } } },
 araucaria: { card:'needle', scale:0.2, barkTint:0xcfae96, opts:{ seed: 4, type:'evergreen', bark:{type:'pine',textureScale:{x:1,y:10}},
   branch:{ levels:1, angle:{1:100}, children:{0:74}, force:{direction:{x:0,y:1,z:0},strength:0.004},
     gnarliness:{0:0.02,1:0.07}, length:{0:42,1:15}, radius:{0:1.1,1:0.28},
     sections:{0:12,1:5}, segments:{0:7,1:4}, start:{1:0.1}, taper:{0:0.85,1:0.7}, twist:{0:0,1:0}},
   leaves:{ billboard:'double', angle:30, count:11, start:0.12, size:2.3, sizeVariance:0.3, alphaTest:0.45 } } },
 treefern: { card:'fern', scale:0.2, barkTint:0xcbb39c, opts:{ seed: 5, bark:{type:'pine',textureScale:{x:1,y:12}},
   branch:{ levels:1, angle:{1:68}, children:{0:16}, force:{direction:{x:0,y:-1,z:0},strength:0.06},
     gnarliness:{0:0.05,1:0.0}, length:{0:24,1:16}, radius:{0:1.0,1:0.12}, sections:{0:8,1:6}, segments:{0:8,1:3}, start:{1:0.94}, taper:{0:0.35,1:0.9}, twist:{0:0,1:0}},
   leaves:{ billboard:'double', angle:15, count:4, start:0.15, size:6.0, sizeVariance:0.2, alphaTest:0.45 } } },
};

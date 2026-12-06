#!/usr/bin/env python3
"""Writes a halo shape for airport lights (#15): a camera-facing quad (Torque's BB:: billboard prefix) in several
detail levels of growing size, so a far light shrinks on screen much more slowly than a real object would and never
vanishes, while a near one keeps its real size. The engine picks the level every frame by the shape's size on screen
(no Lua): a mesh named <name>_a<N> is drawn while the shape's radius covers at least N pixels (the game's own shapes
use the same base00 > start01 > mesh_a<N> layout, e.g. art/shapes/objects/pole_light_single.dae). docs/QUIRKS.md.

The size it aims for on screen, by the size u (pixels) the halo would have at its real size:
  u >= --near-px           u (real size: near lights)
  below                    near * (u / near) ^ --exp, a slow shrink with distance (0: constant, 1: real)
  never under              --min-px
Level k is a quad --step^k units wide (1 unit = the light's halo size, the object's scale); it takes over where it
comes closer to that aim than level k-1 (the switch at the step's geometric middle).

--level-materials: each level gets its own material MATERIAL_L<k> (k: the level's step, its quad --step^k units),
so the game can set a brightness per level: lights dimming with distance, set once in Lua, no per-frame work.

    python3 tools/halo_dae.py OUT.dae MATERIAL [--level-materials] [--near-px 12] [--exp 0.25] [--min-px 5] [--step 1.414] [--max 64]
"""
import argparse
import math

HEAD = '''<?xml version="1.0" encoding="utf-8"?>
<!-- Made by tools/halo_dae.py ({args}): a halo billboard for airport lights in {n} detail levels (#15).
     Material {mat} is made at runtime. -->
<COLLADA xmlns="http://www.collada.org/2005/11/COLLADASchema" version="1.4.1">
  <asset><unit name="meter" meter="1"/><up_axis>Z_UP</up_axis></asset>
  <library_materials>
{mats}  </library_materials>
  <library_effects>
    <effect id="fx"><profile_COMMON><technique sid="common"><lambert><diffuse><color>1 1 1 1</color></diffuse></lambert></technique></profile_COMMON></effect>
  </library_effects>
  <library_geometries>
'''

GEOM = '''    <geometry id="quad{k}" name="quad{k}"><mesh>
      <source id="pos{k}"><float_array id="posA{k}" count="12">{p}</float_array>
        <technique_common><accessor source="#posA{k}" count="4" stride="3"><param name="X" type="float"/><param name="Y" type="float"/><param name="Z" type="float"/></accessor></technique_common></source>
      <source id="nrm{k}"><float_array id="nrmA{k}" count="3">0 -1 0</float_array>
        <technique_common><accessor source="#nrmA{k}" count="1" stride="3"><param name="X" type="float"/><param name="Y" type="float"/><param name="Z" type="float"/></accessor></technique_common></source>
      <source id="uv{k}"><float_array id="uvA{k}" count="8">0 0  1 0  1 1  0 1</float_array>
        <technique_common><accessor source="#uvA{k}" count="4" stride="2"><param name="S" type="float"/><param name="T" type="float"/></accessor></technique_common></source>
      <vertices id="vtx{k}"><input semantic="POSITION" source="#pos{k}"/></vertices>
      <triangles material="mat" count="2">
        <input semantic="VERTEX" source="#vtx{k}" offset="0"/><input semantic="NORMAL" source="#nrm{k}" offset="1"/><input semantic="TEXCOORD" source="#uv{k}" offset="2" set="0"/>
        <p>0 0 0  1 0 1  2 0 2  0 0 0  2 0 2  3 0 3</p>
      </triangles>
    </mesh></geometry>
'''

NODE = '''          <node id="BB::halo_a{size}" name="BB::halo_a{size}" type="NODE">
            <instance_geometry url="#quad{k}"><bind_material><technique_common>
              <instance_material symbol="mat" target="#{mat}"/>
            </technique_common></bind_material></instance_geometry>
          </node>
'''


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('out')
    ap.add_argument('material')
    ap.add_argument('--near-px', type=float, default=12)
    ap.add_argument('--exp', type=float, default=0.25)
    ap.add_argument('--min-px', type=float, default=5)
    ap.add_argument('--step', type=float, default=math.sqrt(2))
    ap.add_argument('--max', type=float, default=64, help='the largest quad, in units')
    ap.add_argument('--level-materials', action='store_true')
    a = ap.parse_args()
    n = 1 + math.ceil(math.log(a.max) / math.log(a.step) - 1e-9)
    if n > 20:
        raise SystemExit('too many levels: a larger --step or smaller --max')

    def aim(u):   # the width wanted on screen when the real halo would be u pixels wide
        if u >= a.near_px:
            return u
        return max(a.min_px, a.near_px * (u / a.near_px) ** a.exp)

    def switch(k):   # the u below which level k+1 is closer to the aim than level k (bisection, bounded)
        lo, hi = 1e-6, 1e6
        for _ in range(200):
            mid = math.sqrt(lo * hi)
            if a.step ** (k + 0.5) * mid < aim(mid):
                lo = mid
            else:
                hi = mid
        return hi

    # the shape's radius (half the largest quad's diagonal) in units: the detail sizes are in its pixels
    radius = (a.step ** (n - 1)) * math.sqrt(2) / 2
    args = f'--near-px {a.near_px:g} --exp {a.exp:g} --min-px {a.min_px:g} --step {a.step:.3f} --max {a.max:g}'
    # detail sizes are whole pixels: where two levels round to the same size, the bigger quad stays
    used = []
    for k in range(n):
        size = 1 if k == n - 1 else max(1, round(radius * switch(k)))
        if used and used[-1][0] == size:
            used[-1] = (size, k)
        else:
            used.append((size, k))
    if a.level_materials:
        args += ' --level-materials'

    def mat(k):
        return f'{a.material}_L{k}' if a.level_materials else a.material

    names = sorted({mat(k) for _, k in used})
    mats = ''.join(f'    <material id="{m}" name="{m}"><instance_effect url="#fx"/></material>\n' for m in names)
    out = [HEAD.format(args=args, n=len(used), mats=mats,
                       mat=a.material if not a.level_materials else a.material + '_L<k>')]
    for _, k in used:
        h = a.step ** k / 2
        p = f'{-h:.4f} 0 {-h:.4f}  {h:.4f} 0 {-h:.4f}  {h:.4f} 0 {h:.4f}  {-h:.4f} 0 {h:.4f}'
        out.append(GEOM.format(k=k, p=p))
    out.append('  </library_geometries>\n  <library_visual_scenes>\n    <visual_scene id="scene">\n'
               '      <node id="base00" name="base00" type="NODE">\n        <node id="start01" name="start01" type="NODE">\n')
    for size, k in used:
        out.append(NODE.format(size=size, k=k, mat=mat(k)))
    out.append('        </node>\n      </node>\n    </visual_scene>\n  </library_visual_scenes>\n'
               '  <scene><instance_visual_scene url="#scene"/></scene>\n</COLLADA>\n')
    sizes = [u[0] for u in used]
    with open(a.out, 'w') as f:
        f.write(''.join(out))
    print(a.out, len(used), 'levels (quads ' + ', '.join(f'{a.step ** k:.1f}' for _, k in used) + '), detail sizes', sizes)


if __name__ == '__main__':
    main()

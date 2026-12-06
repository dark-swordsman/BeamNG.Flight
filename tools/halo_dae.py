#!/usr/bin/env python3
"""Writes a halo shape for airport lights (#15): a camera-facing quad (Torque's BB:: billboard prefix) in several
detail levels, each twice the size of the last, so a far light never draws smaller than about --px pixels across
while a near one keeps its real size. The engine picks the level every frame by the shape's size on screen (no Lua):
a mesh named <name>_a<N> is drawn while the shape's radius covers at least N pixels (the game's own shapes use the
same base00 > start01 > mesh_a<N> layout, e.g. art/shapes/objects/pole_light_single.dae).

Level k is a quad 2^k units wide (1 unit = the light's halo size, the object's scale). It takes over when level k-1
would draw narrower than px / 2, so each level draws between px / 2 and px wide; the largest is used at any distance.

    python3 tools/halo_dae.py OUT.dae MATERIAL [--levels 7] [--px 8]
"""
import argparse
import math

HEAD = '''<?xml version="1.0" encoding="utf-8"?>
<!-- Made by tools/halo_dae.py ({args}): a halo billboard for airport lights in {n} detail levels (#15).
     Material {mat} is made at runtime. -->
<COLLADA xmlns="http://www.collada.org/2005/11/COLLADASchema" version="1.4.1">
  <asset><unit name="meter" meter="1"/><up_axis>Z_UP</up_axis></asset>
  <library_materials>
    <material id="{mat}" name="{mat}"><instance_effect url="#fx"/></material>
  </library_materials>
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
    ap.add_argument('--levels', type=int, default=7)
    ap.add_argument('--px', type=float, default=8)
    a = ap.parse_args()
    n = max(1, min(10, a.levels))
    # the shape's radius (half the largest quad's diagonal) in units: the detail sizes are in its pixels
    radius = (2 ** (n - 1)) * math.sqrt(2) / 2
    out = [HEAD.format(args=f'--levels {n} --px {a.px:g}', n=n, mat=a.material)]
    for k in range(n):
        h = 2 ** k / 2
        p = f'{-h:g} 0 {-h:g}  {h:g} 0 {-h:g}  {h:g} 0 {h:g}  {-h:g} 0 {h:g}'
        out.append(GEOM.format(k=k, p=p))
    out.append('  </library_geometries>\n  <library_visual_scenes>\n    <visual_scene id="scene">\n'
               '      <node id="base00" name="base00" type="NODE">\n        <node id="start01" name="start01" type="NODE">\n')
    sizes = []
    for k in range(n):
        # level k from where one unit is px / 2^(k+1) pixels wide; the largest level at any size (1 px of radius)
        size = 1 if k == n - 1 else max(1, round(radius * a.px / 2 ** (k + 1)))
        sizes.append(size)
        out.append(NODE.format(size=size, k=k, mat=a.material))
    out.append('        </node>\n      </node>\n    </visual_scene>\n  </library_visual_scenes>\n'
               '  <scene><instance_visual_scene url="#scene"/></scene>\n</COLLADA>\n')
    if len(set(sizes)) != len(sizes):
        raise SystemExit(f'detail sizes collide: {sizes} (fewer levels or a larger --px)')
    with open(a.out, 'w') as f:
        f.write(''.join(out))
    print(a.out, 'detail sizes', sizes)


if __name__ == '__main__':
    main()

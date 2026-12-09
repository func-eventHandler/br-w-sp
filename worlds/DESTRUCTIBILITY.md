# Destructibility in the BR4 meshes

## Traffic lights

CityIntersection groups traffic-signal geometry in CityIntersectionMisc. On one side of the junction the support pole and arm form a 42-triangle connected component, about 8.94 m across and 6.57 m high. Each of the two signal heads forms a separate 68-triangle component. The street is a separate mesh. A removable traffic light would need to group the pole and both heads, then remove their triangles from the static collision as well as the visible scene.

To check the ground, I found the lowest vertices on each support and cast vertical lines through a 7 by 7 grid over its base footprint against the exported street triangles. All 294 samples intersected pavement.

| Source mesh | Poles tested | Pavement relative to bottom of pole |
| --- | ---: | --- |
| CityIntersectionMisc | 2 | 0.076 m below |
| 04_05_WorldCityMisc | 3 | 0.134–0.346 m above |
| 04_06_WorldCityMisc | 1 | 0.349 m above |

Removing these six supports should expose continuous pavement. The junction street also uses CityIntersectionStreetLightmap_Texture. A shadow painted into that texture can remain visible after a pole falls. Other fixtures need their own footprint checks.

## Building glass

CityIntersectionBuildings has one opaque material and 3,607 triangles. One vertical facade triangle alone spans 33.19 m horizontally by 15.47 m high. The window pattern comes from CityBuildings_Texture. WorldCity also groups building faces by block and uses WorldBuildings_Texture with a building lightmap. Its night emission comes from a second atlas.

Individual window damage is feasible. A facade can map an impact to a window cell using its UVs, draw a crack or hole, and emit temporary glass shards. A see-through or drive-through breach also needs an interior backing surface or room, separation along window frames, collision that opens at the same spot, and a matching change to the night emission. Parts already authored as individual transparent quads can be treated separately. The existing transparent mesh group also contains unrelated scenery, so its name alone cannot identify glass.

## Ground and multiplayer

The street surfaces have open edges after welding coincident vertices to 1 mm. CityIntersectionStreet has 88 boundary edges and DesertDCornerTown1Street has 51. The game builds and caches concave collision shapes from these meshes. A localized crater or broken bridge is feasible with pre-authored replacement geometry and matching collision. A freely editable hole needs new rim, wall and bottom faces, UVs and collision, plus seam handling at tile boundaries. AI waypoints, respawn locations and wheel-ground queries currently assume the authored surface exists.

For the web build, tile-local damage states and authored replacements would limit collision rebuilds. In multiplayer, each damaged instance would need a stable tile and part ID, with its current state supplied to late joiners. No changes to world geometry or destruction behaviour were made for this assessment.

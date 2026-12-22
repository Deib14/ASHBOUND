# ASHBOUND — The Hollow Oath
Godot 4.3 GDScript action RPG, reconstructed browser-testing branch of the project. This is a new compact vertical slice, not the exact v0.2 ZIP, which was unavailable during publishing.

Playtest: https://deib14.github.io/ASHBOUND/ (only after successful Pages deployment).

## Controls
WASD/arrows or tap/click ground to move. Space or Attack button attacks. 1–3 cast skills. E or Interact speaks to nearby characters. Q heals, R restores mana, I equips loot, K upgrades skills. T cycles tactics. Esc pauses. Use landscape orientation on phones.
Recruit Kael and Lysa in Briarwatch. Speak to Mira, clear five forest enemies, return to Mira, then defeat the Hollow Warden and return again.

## Native project
Open project.godot in Godot 4.3+. Original procedural pixel tiles are constructed into a native TileMapLayer. Content is JSON; saves use user://. Web export is single-threaded, compatible with static hosting. The native game remains the primary project. Browser saves are local to the browser, not cloud saves.

## Deployment
Settings > Pages > Source: GitHub Actions. Run the Godot Web workflow under Actions. The workflow imports the project, runs a short engine launch and exports a single-threaded Web build. No hosting service credentials are needed. Runtime acceptance and mobile testing are pending until the workflow succeeds.

## v0.4.0 — Illustrated frontier
Original pixel-aligned actor sheets (16 characters/creatures, four direction rows, idle/walk/strike frames), 48 terrain variants, ten scenery textures, 13 skill/UI icons, timber village houses, depth-sorted props, damage numbers, torch glow, and bronze HUD. Sprite direction is basic mirrored/rear artwork; dedicated hand-animated attacks and production art review remain pending. All assets are editable SVGs imported by Godot. Browser CI verifies import and initial launch; the added smoke scene exercises actual play states.

## v0.5.0 — HD-2D
Actual 3D scenery rendered by a 480×300 orthographic SubViewport and nearest-upscaled to 960×600. Houses, roofs, shingles, foliage, crates and pillars are batched colored meshes; terrain is a textured mesh derived from the native tilemap. Sprite3D billboards, sun shadows and flickering dungeon lights retain the 2D pixel-art character style. Gameplay/collision remain on the original 2D grid. The UI adds a minimap, party cards, target bar, skill cooldown tiles, directional pad, journal and redesigned title/class menus. This is a hybrid 3D-environment/2D-character design, not fully modeled 3D characters. Tap ground or use directional buttons; single-pointer touch emulation, not full multitouch. Browser visual and performance acceptance pending.

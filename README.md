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

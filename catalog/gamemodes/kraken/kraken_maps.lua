-- kraken_maps.lua -- The maps the kraken was made for, and where it rises on each
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
-- A port of kraken_v2 (hompy; thepolm3, lecom, JohnRambozo, Monstarules; Night-Stalkers 2020, GPLv3)
--
-- Pure data, no server API: the mode reads it for the map in play
-- (kraken.lua), and lsdctl for the maps to fetch when the game is chosen
-- (its entry in GAMES names this file: `own`). The maps themselves are
-- not shipped: each is a link to a map source (catalog/core/
-- map_sources.lua), downloaded like any other map.
--
--   name      the map's file name, without .vxl: how the server knows
--             which map is in play (compared without case)
--   title     what it is called
--   source    where it is fetched from: a map source's name:id
--   x, y      the point the original map's own script started the kraken
--             at (its start_kraken(x, y)). The original puts the first
--             head 20 blocks south of it (y + 20), the middle of the
--             ring the tentacles rise in 32 south, and the last head 4
--             north: kraken.lua does the same sum
--   flip      the original's kraken_flip: head and eyes look north (-y)
--             instead of south
--   rotate_x  the original's kraken_rotate_x: they look east (+x); with
--             flip, west
--   arena     x0, y0, x1, y1: where the people fight; the tentacles "of
--             the arena" rise around its middle
--   spawns    where the people appear: rectangles {x0, y0, x1, y1} (a
--             column of it, on its ground) or points {x, y, z} (z the
--             floor's voxel), one drawn each time. A map that names
--             none (yarr: its people appeared anywhere) has its camp
--             put by the mode, on land in front of the kraken
--
-- A map not listed here has none of it: the kraken finds its own place
-- (kraken.lua, THE PLACE).
--
-- Only each map's first kraken is here. The second, harder one their
-- stories led to (the orb, the ruby, the treasure under the X) rose
-- elsewhere -- heirkraken (200, 110), yarr (221, 270) flipped, after
-- blocks of the town were taken away -- and is the setting
-- kraken_hardcore now, at the same place as the first.
return {
	{name = "skullisland", title = "Skull Island", source = "hosting.dgd.cx:skullisland",
		x = 256, y = 128,
		arena = {192, 192, 320, 320},
		spawns = {{265, 282, 304, 293}}},
	{name = "Abordage", title = "Abordage", source = "hosting.dgd.cx:Abordage",
		x = 274, y = 140,
		spawns = {{249, 265, 47}, {281, 229, 55}}},
	{name = "yarr", title = "Yarr Island", source = "hosting.dgd.cx:yarr",
		x = 320, y = 64},
	-- its two spawn strips, one a team in the original: one crew has both
	{name = "heirkraken", title = "Heir Kraken", source = "hosting.dgd.cx:heirkraken",
		x = 300, y = 110,
		spawns = {{132, 180, 152, 330}, {362, 180, 382, 330}}},
};

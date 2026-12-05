-- Run by the game's mod manager once the mod is mounted. 'manual' keeps beamngFlight_core loaded across level changes;
-- the mod manager loads every 'manual' extension right after the modScripts (as BeamNG.Earth's modScript does).
setExtensionUnloadMode('beamngFlight_core', 'manual')

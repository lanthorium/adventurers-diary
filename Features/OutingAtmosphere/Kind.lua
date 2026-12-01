-- Brief, observed conditions may give a recorded deed some setting.
local _, ns = ...
local Atmosphere = { list = "outingAtmosphere" }
ns.OutingAtmosphere = Atmosphere

ns.Journey.RegisterList(Atmosphere.list, { cap = 512 })

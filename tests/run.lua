local root = ( arg and arg[0] or "tests/run.lua" ):gsub( "tests/run%.lua$", "" )
if ( root == "" ) then root = "./" end

local passed, failed = 0, 0

local function read( path )
	local f = assert( io.open( root .. path, "rb" ), "missing file " .. path )
	local s = f:read( "a" )
	f:close()
	return s
end

local function test( name, fn )
	local ok, err = pcall( fn )
	if ( ok ) then
		passed = passed + 1
	else
		failed = failed + 1
		print( "FAIL " .. name .. ": " .. tostring( err ) )
	end
end

local function eq( a, b, msg )
	if ( a ~= b ) then
		error( ( msg or "values differ" ) .. ": expected " .. tostring( b ) .. ", got " .. tostring( a ), 2 )
	end
end

local function luaFiles()
	local list = {}
	local p = io.popen( "cd '" .. root .. "' && find . -name '*.lua' -not -path './.git/*' -not -path './tests/*' | sort" )
	for line in p:lines() do list[#list + 1] = line:gsub( "^%./", "" ) end
	p:close()
	return list
end

local function manifestVersion()
	return read( "fxmanifest.lua" ):match( '\nversion "([^"]+)"' )
end

test( "every resource Lua file compiles", function()
	local files = luaFiles()
	assert( #files > 0, "no Lua files found" )
	for i = 1, #files do
		local chunk, err = load( read( files[i] ), "@" .. files[i] )
		assert( chunk, err )
	end
end )

test( "manifest version matches version.json", function()
	local json = read( "version.json" ):match( '"version"%s*:%s*"([^"]+)"' )
	eq( manifestVersion(), json, "version" )
end )

test( "manifest version carries the statewide suffix", function()
	assert( manifestVersion():match( "^%d+%.%d+%.%d+%-statewide%.%d+$" ), "bad version " .. tostring( manifestVersion() ) )
end )

test( "the version check is the only HTTP request in Lua", function()
	local files = luaFiles()
	local calls = {}
	for i = 1, #files do
		for _ in read( files[i] ):gmatch( "PerformHttpRequest%s*%(" ) do
			calls[#calls + 1] = files[i]
		end
	end
	eq( #calls, 1, "PerformHttpRequest count" )
	eq( calls[1], "sv_version_check.lua", "PerformHttpRequest file" )
	assert( read( "sv_version_check.lua" ):find( "https://raw.githubusercontent.com/StatewideSoftware/wk_wars2x/master/version.json", 1, true ), "version check URL" )
end )

test( "LICENSE is upstream MIT", function()
	local license = read( "LICENSE" )
	assert( license:find( "MIT License", 1, true ) and license:find( "Copyright (c) 2020-2021 WolfKnight", 1, true ), "LICENSE changed" )
	assert( license:find( "Copyright (c) 2017 IllidanS4", 1, true ), "entity enumerator notice" )
end )

dofile( root .. "sh_rules.lua" )

test( "sync relay refuses a target outside the sender's vehicle", function()
	local cars = { [1] = 100, [2] = 100, [3] = 200, [4] = 0 }
	local function vehicleOf( id ) return cars[id] end
	eq( RULES.SameVehicleRelay( 1, 2, vehicleOf ), 2, "same vehicle" )
	eq( RULES.SameVehicleRelay( 1, "2", vehicleOf ), 2, "numeric string target" )
	eq( RULES.SameVehicleRelay( 3, 1, vehicleOf ), nil, "other vehicle" )
	eq( RULES.SameVehicleRelay( 4, 1, vehicleOf ), nil, "sender on foot" )
	eq( RULES.SameVehicleRelay( 1, 1, vehicleOf ), nil, "self" )
	eq( RULES.SameVehicleRelay( 1, 9, vehicleOf ), nil, "missing player" )
	eq( RULES.SameVehicleRelay( 1, -1, vehicleOf ), nil, "broadcast id" )
	eq( RULES.SameVehicleRelay( 1, 2.5, vehicleOf ), nil, "fractional id" )
	eq( RULES.SameVehicleRelay( 1, {}, vehicleOf ), nil, "table id" )
	eq( RULES.SameVehicleRelay( 1, nil, vehicleOf ), nil, "nil id" )
end )

test( "sync argument types", function()
	assert( RULES.IsAntenna( "front" ) and RULES.IsAntenna( "rear" ) )
	assert( not RULES.IsAntenna( "side" ) and not RULES.IsAntenna( 1 ) and not RULES.IsAntenna( nil ) )
	assert( RULES.IsMode( 0 ) and RULES.IsMode( 3 ) )
	assert( not RULES.IsMode( 4 ) and not RULES.IsMode( 1.5 ) and not RULES.IsMode( "1" ) )
	assert( RULES.IsPowerState( true ) and RULES.IsPowerState( 1 ) and not RULES.IsPowerState( "on" ) )
	assert( RULES.IsPlainTable( { power = true, om = { beep = 0.6 }, front = { speed = 10, dir = nil } } ) )
	assert( RULES.IsOptionalPlainTable( nil ) and RULES.IsOptionalPlainTable( { 1, 2, 3, 4 } ) )
	assert( not RULES.IsPlainTable( "x" ) )
	assert( not RULES.IsPlainTable( { string.rep( "a", 65 ) } ), "long string" )
	assert( not RULES.IsPlainTable( { function() end } ), "function value" )
	assert( not RULES.IsPlainTable( { { { { { 1 } } } } } ), "too deep" )
	local big = {}
	for i = 1, 65 do big[i] = i end
	assert( not RULES.IsPlainTable( big ), "too many keys" )
	assert( not RULES.IsPlainTable( { 0/0 } ), "nan" )
end )

test( "every sync relay handler checks its target", function()
	local src = read( "sv_sync.lua" )
	local handlers, guarded = 0, 0
	for body in src:gmatch( 'AddEventHandler%( "wk_wars2x_sync:[^"]+", function%(.-\nend %)' ) do
		handlers = handlers + 1
		if ( body:find( "relayTarget%(" ) and not body:find( "TriggerClientEvent%([^,]+, target" ) and not body:find( "TriggerClientEvent%([^,]+, playerFor" ) ) then
			guarded = guarded + 1
		end
	end
	eq( handlers, 8, "handler count" )
	eq( guarded, 8, "guarded handlers" )
end )

test( "NUI never writes variables with .html()", function()
	local js = read( "nui/radar.js" )
	assert( not js:find( "%.html%(%s*[%a_]" ), "found .html( with a variable" )
end )

local function has( file, needle )
	assert( read( file ):find( needle, 1, true ), file .. " is missing: " .. needle )
end

test( "upstream plate events keep their first three arguments", function()
	has( "cl_plate_reader.lua", 'TriggerServerEvent( "wk:onPlateScanned", cam, plate, index, ' )
	has( "cl_plate_reader.lua", 'TriggerServerEvent( "wk:onPlateLocked", cam, self:GetPlate( cam ), self:GetIndex( cam ), ' )
	has( "cl_plate_reader.lua", 'RegisterNetEvent( "wk:togglePlateLock" )' )
	has( "sv_exports.lua", "function TogglePlateLock( clientId, cam, beepAudio, boloAudio )" )
	has( "fxmanifest.lua", 'server_export "TogglePlateLock"' )
end )

test( "Sonoran compatibility names", function()
	has( "cl_radar.lua", 'TriggerEvent( "wk:integration:powerToggle", state )' )
	has( "cl_radar.lua", 'TriggerEvent( "wk:integration:update", data.antennas, self:IsFastDisplayEnabled() )' )
	has( "cl_radar.lua", 'TriggerEvent( "Sonoran::UpdateAnt", data.antennas )' )
	has( "cl_radar.lua", "lock = self:IsAntennaSpeedLocked( ant ), mode = self:GetAntennaMode( ant )" )
	has( "fxmanifest.lua", 'server_export "getVersionData"' )
	has( "sv_exports.lua", "function getVersionData()" )
	has( "sv_exports.lua", '"wk_wars2x:GetActiveRadarsTable"' )
	has( "sv_exports.lua", '"wk_wars2x:ReturnActiveRadarTable"' )
end )

test( "active radar table trusts the server source, not the client id", function()
	local src = read( "sv_exports.lua" )
	assert( not src:find( "ActiveRadars%[%s*id%s*%]" ), "keyed by client id" )
	has( "sv_exports.lua", "ActiveRadars[src] = state" )
	has( "sv_exports.lua", '"playerDropped"' )
end )

test( "plate trim", function()
	eq( RULES.TrimPlate( " 12ABC345 " ), "12ABC345" )
	eq( RULES.TrimPlate( "AB 12   " ), "AB 12" )
	eq( RULES.TrimPlate( nil ), nil )
end )

test( "setPlateLock locks only a matching, unlocked plate", function()
	assert( RULES.ShouldSetPlateLock( "12ABC345", false, "12ABC345" ), "match" )
	assert( RULES.ShouldSetPlateLock( " 12ABC345 ", false, "12abc345" ), "trim and case" )
	assert( not RULES.ShouldSetPlateLock( "99ZZZ999", false, "12ABC345" ), "different plate" )
	assert( not RULES.ShouldSetPlateLock( "12ABC345", true, "12ABC345" ), "already locked: never toggles off" )
	assert( not RULES.ShouldSetPlateLock( "99ZZZ999", true, "12ABC345" ), "different held plate left alone" )
	assert( not RULES.ShouldSetPlateLock( "", false, "" ), "empty" )
	assert( not RULES.ShouldSetPlateLock( "12ABC345", false, nil ), "nil wanted" )
end )

test( "speed parse strips the display filler", function()
	eq( RULES.ParseSpeed( "¦45" ), 45 )
	eq( RULES.ParseSpeed( "102" ), 102 )
	eq( RULES.ParseSpeed( 61 ), 61 )
	eq( RULES.ParseSpeed( "¦¦¦" ), nil )
	eq( RULES.ParseSpeed( nil ), nil )
end )

test( "alert payload is bounded and typed", function()
	local a = RULES.NormalizeAlert( { cam = "front", plate = " 12ABC345 ", title = "Stolen", lines = { "Owner: J. Doe", 42, {}, "" }, severity = "critical" } )
	eq( a.cam, "front" ); eq( a.plate, "12ABC345" ); eq( a.title, "Stolen" ); eq( a.severity, "critical" )
	eq( #a.lines, 2 ); eq( a.lines[2], "42" )
	eq( RULES.NormalizeAlert( { title = "x", severity = "boom" } ).severity, "info" )
	eq( RULES.NormalizeAlert( { cam = "side", title = "x" } ), nil )
	eq( RULES.NormalizeAlert( { title = "" } ), nil )
	eq( RULES.NormalizeAlert( "x" ), nil )
	local many = {}
	for i = 1, 20 do many[i] = "line" end
	eq( #RULES.NormalizeAlert( { title = "x", lines = many } ).lines, 6 )
	eq( #RULES.NormalizeAlert( { title = string.rep( "a", 500 ) } ).title, 80 )
	eq( RULES.NormalizeAlert( { title = "a\nb" } ).title, "a b" )
end )

test( "native events are wired", function()
	has( "cl_plate_reader.lua", 'RegisterNetEvent( "wk:setPlateLock" )' )
	has( "cl_plate_reader.lua", 'RegisterNetEvent( "wk:showAlert" )' )
	has( "cl_plate_reader.lua", "info = { v = 2, veh = 0, plate = RULES.TrimPlate( self:GetPlate( cam ) ) }" )
	has( "cl_plate_reader.lua", "info.netId = NetworkGetNetworkIdFromEntity( veh )" )
	has( "cl_radar.lua", 'if ( not lockRegardless and self:IsAntennaSpeedLocked( ant ) ) then' )
	has( "cl_radar.lua", 'TriggerServerEvent( "wk:onSpeedLocked", ant, RULES.ParseSpeed( data[1] ), data[2], plate, ' )
	has( "sv_exports.lua", "function SetPlateLock( clientId, cam, plate, bolo )" )
	has( "fxmanifest.lua", 'server_export "SetPlateLock"' )
end )

test( "alert panel renders text only", function()
	local js = read( "nui/radar.js" )
	local fn = js:match( "function showPlateAlert%(.-\n}" )
	assert( fn, "showPlateAlert missing" )
	assert( not fn:find( "%.html%(" ) and not fn:find( "innerHTML" ) and not fn:find( "%.append%(%s*[%a_]+%s*%)" ), "HTML sink in alert" )
	has( "nui/radar.html", 'id="plateAlert"' )
end )

test( "patrol vehicle allow and deny lists", function()
	local police, ambulance, sultan = 1, 2, 3
	assert( RULES.IsRadarVehicle( 18, police, {}, {} ), "emergency class default" )
	assert( not RULES.IsRadarVehicle( 6, sultan, {}, {} ), "non-emergency default" )
	assert( not RULES.IsRadarVehicle( 18, ambulance, {}, { [ambulance] = true } ), "denied" )
	assert( RULES.IsRadarVehicle( 6, sultan, { [sultan] = true }, {} ), "allowlist overrides class" )
	assert( not RULES.IsRadarVehicle( 18, police, { [sultan] = true }, {} ), "allowlist excludes others" )
	assert( not RULES.IsRadarVehicle( 18, nil, {}, {} ), "no model" )
end )

test( "class blacklist", function()
	local bl = { enable = true, classes = { 13, 14, 22 } }
	assert( RULES.IsClassBlacklisted( bl, 13 ) )
	assert( not RULES.IsClassBlacklisted( bl, 18 ) )
	assert( not RULES.IsClassBlacklisted( { enable = false, classes = { 13 } }, 13 ) )
	assert( not RULES.IsClassBlacklisted( nil, 13 ) )
end )

test( "front and rear plate realism", function()
	for camSign = -1, 1, 2 do for dir = 0, 2 do
		assert( RULES.PlateVisible( 0, camSign, dir ), "both plates" )
	end end
	assert( RULES.PlateVisible( 1, 1, 2 ), "front cam, oncoming: sees front" )
	assert( not RULES.PlateVisible( 2, 1, 2 ), "front cam, oncoming, rear plate only" )
	assert( RULES.PlateVisible( 2, 1, 1 ), "front cam, same direction: sees rear" )
	assert( not RULES.PlateVisible( 1, 1, 1 ), "front cam, same direction, front plate only" )
	assert( RULES.PlateVisible( 2, -1, 2 ), "rear cam, going away: sees rear" )
	assert( RULES.PlateVisible( 1, -1, 1 ), "rear cam, following: sees front" )
	assert( not RULES.PlateVisible( 2, -1, 1 ), "rear cam, following, rear plate only" )
	assert( not RULES.PlateVisible( 3, 1, 2 ), "no plates" )
end )

test( "realisticPlateScanning gates the realism check", function()
	has( "cl_plate_reader.lua", "elseif ( CONFIG.realisticPlateScanning and not RULES.PlateVisible( GetVehiclePlateType( veh ), i, dir ) ) then" )
	has( "cl_plate_reader.lua", "if ( RULES.IsClassBlacklisted( CONFIG.blacklist, GetVehicleClass( veh ) ) ) then" )
	has( "cl_plate_reader.lua", "and plate ~= CONFIG.noPlateValue then" )
end )

test( "multiple BOLO plates", function()
	local list = RULES.NormalizeBoloList( { " 12ABC345", "abc", "ABC", "", 5, "TOOLONG123" } )
	eq( #list, 2 ); eq( list[1], "12ABC345" ); eq( list[2], "ABC" )
	assert( RULES.IsBoloPlate( list, "  abc   " ) )
	assert( not RULES.IsBoloPlate( list, "XYZ" ) )
	assert( not RULES.IsBoloPlate( list, nil ) )
	eq( #RULES.NormalizeBoloList( "x" ), 0 )
	local many = {}
	for i = 1, 80 do many[i] = "P" .. i end
	eq( #RULES.NormalizeBoloList( many ), 50 )
end )

test( "works under any resource folder name", function()
	local js = read( "nui/radar.js" )
	assert( not js:find( "https://wk_wars2x/", 1, true ), "hard-coded NUI callback host" )
	has( "nui/radar.js", "const RESOURCE = GetParentResourceName();" )
	has( "cl_utils.lua", "function UTIL:IsResourceNameValid()\n\treturn true\nend" )
	assert( not read( "sv_version_check.lua" ):find( "Resource name is not wk_wars2x", 1, true ) )
end )

test( "NUI builds BOLO rows without HTML strings", function()
	assert( not read( "nui/radar.js" ):find( "%.append%(%s*`" ), "template literal appended as HTML" )
end )

test( "one doppler set only", function()
	assert( not io.open( root .. "nui/sounds/speed.ogg", "rb" ), "recorded doppler sample present" )
	has( "nui/radar.js", "function updateDoppler( ant, speed )" )
end )

test( "jammer: a driver can only jam their own plate", function()
	assert( RULES.CanJamPlate( "12ABC345", " 12abc345 " ) )
	assert( not RULES.CanJamPlate( "99ZZZ999", "12ABC345" ), "someone else's plate" )
	assert( not RULES.CanJamPlate( "", "" ), "empty" )
	assert( not RULES.CanJamPlate( nil, "12ABC345" ), "nil" )
	assert( not RULES.CanJamPlate( "TOOLONG99", "TOOLONG99" ), "longer than a plate" )
end )

test( "sendPlate and line of sight", function()
	has( "cl_plate_reader.lua", 'TriggerServerEvent( "wk:sendPlate", plate, cam )' )
	has( "fxmanifest.lua", 'server_script "sv_events.lua"' )
	has( "cl_radar.lua", 'RegisterKeyMapping( "radar_fr_send", "Send Front Plate", "keyboard", CONFIG.keyDefaults.plate_front_send )' )
	has( "nui/radar.js", 'sendData( "sendPlate", { cam: this.id === "frontPlate" ? "front" : "rear" } );' )
	has( "cl_plate_reader.lua", "( not CONFIG.plateLineOfSight or HasEntityClearLosToEntity( PLY.veh, veh, 17 ) )" )
end )

local function loadInStub( files, globals )
	local stub
	stub = setmetatable( {}, { __index = function() return stub end, __call = function() return nil end } )
	local env = setmetatable( globals or {}, { __index = function( _, k )
		local v = _G[k]
		if ( v ~= nil ) then return v end
		return stub
	end } )
	env._G = env
	for i = 1, #files do
		assert( load( read( files[i] ), "@" .. files[i], "t", env ) )()
	end
	return env
end

test( "an upstream 1.3.1 saved operator menu profile loads with the new settings", function()
	local saved = { fastDisplay = true, same = 0.6, opp = 0.6, beep = 0.6, voice = 0.6, plateAudio = 0.6, speedType = "kmh", fastLock = false, fastLimit = 60 }
	local env = loadInStub( { "config.lua", "sh_rules.lua", "cl_utils.lua", "cl_radar.lua" }, {
		GetResourceKvpString = function() return "{}" end,
		json = { decode = function() return saved end, encode = function() return "" end },
		GetCurrentResourceName = function() return "wk_wars2x" end,
		print = function() end
	} )
	local radar = env.RADAR
	radar:UpdateOptionIndexes( true )
	local s = radar.vars.settings
	eq( s.speedType, "kmh", "saved value kept" )
	eq( s.dopDirection, radar.defaultSettings.dopDirection, "dopDirection default" )
	eq( type( s.dopAudio ), "number", "dopAudio default" )
	for i = 1, #radar.vars.menuOptions do
		local o = radar.vars.menuOptions[i]
		assert( o.optionIndex ~= -1, "unresolved option index for " .. tostring( o.settingText ) )
	end
	saved = { speedType = 5, junk = "x" }
	radar:UpdateOptionIndexes( true )
	eq( radar.vars.settings.speedType, radar.defaultSettings.speedType, "wrong type falls back" )
	eq( radar.vars.settings.junk, nil, "unknown key dropped" )
end )

test( "speed calibration applies only when enabled is true", function()
	local env = loadInStub( { "config.lua", "sh_rules.lua", "cl_utils.lua", "cl_radar.lua" }, {
		GetCurrentResourceName = function() return "wk_wars2x" end,
		print = function() end
	} )
	local radar = env.RADAR
	env.CONFIG.speedCalibration = { mphMultiplier = 2.0, kmhMultiplier = 2.0 }
	eq( radar:ApplySpeedCalibration( 50 ), 50, "missing enabled" )
	env.CONFIG.speedCalibration.enabled = "yes"
	eq( radar:ApplySpeedCalibration( 50 ), 50, "truthy non-boolean" )
	env.CONFIG.speedCalibration.enabled = true
	eq( radar:ApplySpeedCalibration( 50 ), 100, "enabled" )
end )

test( "verified plate and speed lock events", function()
	local fired, now = {}, 0
	local inCar = { [1] = true, [2] = false }
	local handlers = {}
	local env = loadInStub( { "sh_rules.lua", "sv_events.lua" }, {
		RegisterNetEvent = function( name, fn ) handlers[name] = fn end,
		AddEventHandler = function( name, fn ) handlers[name] = fn end,
		TriggerEvent = function( name, ... ) fired[#fired + 1] = { name, ... } end,
		GetGameTimer = function() return now end,
		GetPlayerPed = function( id ) return inCar[tonumber( id )] ~= nil and 10 + tonumber( id ) or 0 end,
		GetVehiclePedIsIn = function( ped ) return inCar[ped - 10] and 99 or 0 end,
		DoesEntityExist = function( e ) return e == 99 end
	} )
	local function call( name, src, ... )
		env.source = src
		handlers[name]( ... )
	end
	call( "wk:sendPlate", 1, " 12abc345 ", "front" )
	eq( #fired, 1 ); eq( fired[1][1], "wk:sendPlateVerified" ); eq( fired[1][2], 1 ); eq( fired[1][3], "12ABC345" )
	call( "wk:sendPlate", 1, "12ABC345", "front" )
	eq( #fired, 1, "throttled" )
	now = 1000
	call( "wk:sendPlate", 1, "12ABC345", "side" )
	call( "wk:sendPlate", 1, "WAYTOOLONGPLATE", "front" )
	call( "wk:sendPlate", 2, "12ABC345", "front" )
	call( "wk:sendPlate", 3, "12ABC345", "front" )
	eq( #fired, 1, "bad cam, bad plate, on foot, missing player" )
	call( "wk:onSpeedLocked", 1, "front", 61, 2, nil, { unit = "mph" } )
	eq( #fired, 2 ); eq( fired[2][1], "wk:onSpeedLockedVerified" ); eq( fired[2][4], 61 ); eq( fired[2][7].unit, "mph" )
	now = 5000
	call( "wk:onSpeedLocked", 1, "front", 1000, 2 )
	call( "wk:onSpeedLocked", 1, "front", 61.5, 2 )
	call( "wk:onSpeedLocked", 1, "front", 61, 7 )
	call( "wk:onSpeedLocked", 1, "front", 61, 2, "x", { unit = "knots" } )
	call( "wk:onSpeedLocked", 1, "up", 61, 2 )
	eq( #fired, 2, "out of range or bad types" )
	env.source = 1
	handlers["playerDropped"]()
end )

test( "jam registry: one jam per player, own plate only, cap", function()
	local reg = RULES.NewJamRegistry( 2 )
	local car = function( id, plate ) return { veh = id, netId = id + 1000, plate = plate } end
	eq( #reg.Toggle( 1, "OTHER", car( 1, "MINE" ) ), 0, "someone else's plate" )
	local d = reg.Toggle( 1, " mine ", car( 1, "MINE" ) )
	eq( #d, 1 ); eq( d[1].netId, 1001 ); eq( d[1].state, true )
	eq( reg.Count(), 1 )
	d = reg.Toggle( 1, "MINE", car( 1, "MINE" ) )
	eq( d[1].state, false, "second toggle clears" ); eq( reg.Count(), 0 )
	reg.Toggle( 1, nil, car( 1, "A" ) )
	reg.Toggle( 2, nil, car( 2, "B" ) )
	eq( #reg.Toggle( 3, nil, car( 3, "C" ) ), 0, "cap reached" )
	eq( reg.Count(), 2 )
	eq( #reg.Toggle( 4, nil, nil ), 0, "not driving" )
end )

test( "jam registry: cleanup on drop and when no longer driving", function()
	local reg = RULES.NewJamRegistry( 10 )
	reg.Toggle( 1, nil, { veh = 11, netId = 111, plate = "A" } )
	reg.Toggle( 2, nil, { veh = 22, netId = 222, plate = "B" } )
	reg.Toggle( 3, nil, { veh = 33, netId = 333, plate = "C" } )
	local d = reg.Drop( 1 )
	eq( #d, 1 ); eq( d[1].netId, 111 ); eq( d[1].state, false )
	eq( #reg.Drop( 1 ), 0, "drop twice" )
	d = reg.Sweep( function( owner, veh ) return owner == 3 and veh == 33 end )
	eq( #d, 1 ); eq( d[1].netId, 222 )
	eq( reg.Count(), 1 )
	local plates = { [33] = " c " }
	assert( reg.IsPlateJammed( "C", function( veh ) return plates[veh] end ) )
	plates[33] = "NEWPLATE"
	assert( not reg.IsPlateJammed( "C", function( veh ) return plates[veh] end ), "reads the current plate" )
end )

test( "throttle", function()
	local t = RULES.NewThrottle( 1000 )
	assert( t.Allow( 1, 0 ) ); assert( not t.Allow( 1, 999 ) ); assert( t.Allow( 1, 1000 ) )
	assert( t.Allow( 2, 1000 ), "per key" )
	eq( t.Size(), 2 ); t.Clear( 1 ); eq( t.Size(), 1 )
	assert( t.Allow( 1, 1001 ), "cleared" )
end )

test( "jammer server wiring", function()
	local src = read( "sv_exports.lua" )
	assert( not src:find( "SendJammedListToClient", 1, true ), "full-table broadcast" )
	has( "sv_exports.lua", 'TriggerClientEvent( "wk_wars2x:JamUpdate", -1, deltas[i].netId, deltas[i].state )' )
	has( "sv_exports.lua", "broadcastJams( jamRegistry.Drop( src ) )" )
	has( "sv_exports.lua", "Wait( 5000 )" )
	has( "cl_plate_reader.lua", "local index = GetVehicleNumberPlateTextIndex( veh )\n\n\t\t\t\t\tself:SetCamVehicle( cam, veh )" )
	assert( not read( "cl_utils.lua" ):find( "isInArray", 1, true ) )
end )

test( "speed calibration is off by default", function()
	assert( read( "config.lua" ):find( "CONFIG.speedCalibration =%s*{[^}]-\n%s*enabled = false" ), "calibration default" )
end )

local function skipQuoted( src, i, q )
	local j, n = i + 1, #src
	while j <= n and src:sub( j, j ) ~= q do
		if ( src:sub( j, j ) == "\\" ) then j = j + 1 end
		j = j + 1
	end
	return j + 1
end

local function luaComments( src )
	local spans, i, n = {}, 1, #src
	while i <= n do
		local c = src:sub( i, i )
		if ( src:sub( i, i + 1 ) == "--" ) then
			local eqs = src:match( "^%[(=*)%[", i + 2 )
			local e
			if ( eqs ) then
				local _, close = src:find( "]" .. eqs .. "]", i + 2, true )
				e = close or n
			else
				e = ( src:find( "\n", i, true ) or n + 1 ) - 1
			end
			spans[#spans + 1] = { i, e }
			i = e + 1
		elseif ( c == '"' or c == "'" ) then
			i = skipQuoted( src, i, c )
		elseif ( c == "[" and src:find( "^%[=*%[", i ) ) then
			local eqs = src:match( "^%[(=*)%[", i )
			local _, e = src:find( "]" .. eqs .. "]", i, true )
			i = ( e or n ) + 1
		else
			i = i + 1
		end
	end
	return spans
end

local REGEX_PREV = "[%(,=:%[!&|%?{};%+%-%*%%<>~%^]"

local function jsComments( src )
	local spans, i, n, prev, word = {}, 1, #src, "", ""
	while i <= n do
		local c = src:sub( i, i )
		local two = src:sub( i, i + 1 )
		if ( two == "//" ) then
			local e = ( src:find( "\n", i, true ) or n + 1 ) - 1
			spans[#spans + 1] = { i, e }
			i = e + 1
		elseif ( two == "/*" ) then
			local _, e = src:find( "*/", i + 2, true )
			e = e or n
			spans[#spans + 1] = { i, e }
			i = e + 1
		elseif ( c == '"' or c == "'" or c == "`" ) then
			i = skipQuoted( src, i, c ); prev = c; word = ""
		elseif ( c == "/" and ( prev == "" or prev:find( REGEX_PREV ) or word == "return" ) ) then
			local j, inClass = i + 1, false
			while j <= n do
				local d = src:sub( j, j )
				if ( d == "\\" ) then j = j + 1
				elseif ( d == "[" ) then inClass = true
				elseif ( d == "]" ) then inClass = false
				elseif ( d == "/" and not inClass ) then break end
				j = j + 1
			end
			i = j + 1; prev = "/"; word = ""
		elseif ( c:find( "[%w_%$]" ) ) then
			local w = src:match( "^[%w_%$]+", i )
			i = i + #w; prev = w:sub( -1 ); word = w
		else
			if ( not c:find( "%s" ) ) then prev = c; word = "" end
			i = i + 1
		end
	end
	return spans
end

local function cssComments( src )
	local spans, i, n = {}, 1, #src
	while i <= n do
		local c = src:sub( i, i )
		if ( src:sub( i, i + 1 ) == "/*" ) then
			local _, e = src:find( "*/", i + 2, true )
			e = e or n
			spans[#spans + 1] = { i, e }
			i = e + 1
		elseif ( c == '"' or c == "'" ) then
			i = skipQuoted( src, i, c )
		else
			i = i + 1
		end
	end
	return spans
end

local function htmlComments( src )
	local spans, i = {}, 1
	while true do
		local s = src:find( "<!--", i, true )
		if ( not s ) then break end
		local _, e = src:find( "-->", s + 4, true )
		e = e or #src
		spans[#spans + 1] = { s, e }
		i = e + 1
	end
	return spans
end

local COMMENT_SCANNERS = { lua = luaComments, js = jsComments, css = cssComments, html = htmlComments }

local function commentLineCount( path, src )
	local scan = COMMENT_SCANNERS[path:match( "%.(%w+)$" )]
	if ( scan == nil ) then return nil end
	local lineStarts = { 1 }
	for pos in src:gmatch( "()\n" ) do lineStarts[#lineStarts + 1] = pos + 1 end
	local function lineOf( pos )
		local lo, hi = 1, #lineStarts
		while lo < hi do
			local mid = ( lo + hi + 1 ) // 2
			if ( lineStarts[mid] <= pos ) then lo = mid else hi = mid - 1 end
		end
		return lo
	end
	local lines = {}
	for _, span in ipairs( scan( src ) ) do
		for l = lineOf( span[1] ), lineOf( span[2] ) do lines[l] = true end
	end
	local count = 0
	for _ in pairs( lines ) do count = count + 1 end
	return count
end

local function shippedCodeFiles()
	local list = {}
	local p = io.popen( "cd '" .. root .. "' && git ls-files -co --exclude-standard | grep -v -E '^(tests/|\\.github/)' | grep -E '\\.(lua|js|css|html)$' | sort" )
	for line in p:lines() do list[#list + 1] = line end
	p:close()
	return list
end

local function commentBaseline()
	local base = {}
	for line in read( "tests/comment-baseline.txt" ):gmatch( "[^\n]+" ) do
		local count, file = line:match( "^(%d+)%s+(%S+)$" )
		assert( count, "bad baseline line: " .. line )
		base[file] = tonumber( count )
	end
	return base
end

if ( arg and arg[1] == "--comment-counts" ) then
	local files = shippedCodeFiles()
	for i = 1, #files do print( commentLineCount( files[i], read( files[i] ) ) .. " " .. files[i] ) end
	os.exit( 0 )
end

test( "font licenses ship with the fonts", function()
	assert( read( "nui/fonts/OFL-Heebo.txt" ):find( "Copyright 2014 The Heebo Project Authors", 1, true ) )
	assert( read( "nui/fonts/OFL-Segment7.txt" ):find( "Copyright (c) 2014, Cedric Knight", 1, true ) )
	for _, f in ipairs( { "OFL-Heebo.txt", "OFL-Segment7.txt" } ) do
		assert( read( "nui/fonts/" .. f ):find( "SIL OPEN FONT LICENSE Version 1.1", 1, true ), f )
	end
	has( ".github/workflows/release.yml", "test -f dist/wk_wars2x/nui/fonts/OFL-Heebo.txt" )
	has( ".github/workflows/release.yml", "test -f dist/wk_wars2x/nui/fonts/OFL-Segment7.txt" )
end )

test( "comment scanners find comments and ignore strings", function()
	eq( commentLineCount( "a.lua", "local a = 1 -- x\n--[[ y\nz ]] local b" ), 3 )
	eq( commentLineCount( "a.lua", 'local a = "--x" .. [[--y]] .. \'--\'' ), 0 )
	eq( commentLineCount( "a.js", "let a = 1; // x\n/* y */ let b" ), 2 )
	eq( commentLineCount( "a.js", 'let u = "https://x"; let r = /[a-z]\\//g; let t = `//${ a }`; let d = a / b / c;' ), 0 )
	eq( commentLineCount( "a.css", "a { b: c; } /* x */" ), 1 )
	eq( commentLineCount( "a.css", 'a { background: url("//x/*.png"); }' ), 0 )
	eq( commentLineCount( "a.html", "<p>x</p>\n<!-- a\nb -->" ), 2 )
end )

test( "shipped files add no comments beyond the upstream and fork baseline", function()
	local base, files, over, missing = commentBaseline(), shippedCodeFiles(), {}, {}
	for i = 1, #files do
		local f = files[i]
		local count = commentLineCount( f, read( f ) )
		local allowed = base[f] or 0
		if ( count > allowed ) then over[#over + 1] = f .. " " .. count .. " > " .. allowed end
	end
	for f in pairs( base ) do
		if ( not io.open( root .. f, "rb" ) ) then missing[#missing + 1] = f end
	end
	assert( #files >= 15, "only " .. #files .. " shipped code files found" )
	assert( #over == 0, "new comments: " .. table.concat( over, ", " ) )
	assert( #missing == 0, "baseline lists missing files: " .. table.concat( missing, ", " ) )
end )

test( "workflows carry no comments", function()
	for _, f in ipairs( { ".github/workflows/ci.yml", ".github/workflows/release.yml" } ) do
		assert( not read( f ):find( "\n%s*#" ) and not read( f ):find( "^%s*#" ), f )
	end
end )

test( "the release zip keeps LICENSE", function()
	local release = read( ".github/workflows/release.yml" )
	assert( not release:find( "dist/wk_wars2x/LICENSE", 1, true ) or release:find( "test -f dist/wk_wars2x/LICENSE", 1, true ), "LICENSE removed" )
	has( ".github/workflows/release.yml", "test -f dist/wk_wars2x/LICENSE" )
end )

-- CASES

print( string.format( "%d passed, %d failed", passed, failed ) )
os.exit( failed == 0 and 0 or 1 )

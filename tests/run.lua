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
	assert( license:find( "Copyright (c) 2020 Dan", 1, true ), "manual copyright line" )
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

test( "the fork exposes only upstream and Statewide names", function()
	for _, f in ipairs( { "cl_radar.lua", "cl_plate_reader.lua", "sv_exports.lua", "sv_events.lua", "config.lua", "fxmanifest.lua", "nui/radar.js" } ) do
		local src = read( f ):lower()
		assert( not src:find( "wk:integration:", 1, true ), f .. " has integration events" )
		assert( not src:find( '"wk_wars2x:', 1, true ), f .. " has wk_wars2x: events" )
	end
	has( "sv_exports.lua", 'RegisterNetEvent( "wk:requestJamList"' )
	has( "cl_radar.lua", 'RegisterNetEvent( "wk:jamUpdate"' )
	has( "cl_radar.lua", 'RegisterNetEvent( "wk:jamList"' )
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
	has( "cl_plate_reader.lua", "if ( plate ~= CONFIG.noPlateValue ) then" )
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

local function manifestScripts( side )
	local shared, own = {}, {}
	local src = read( "fxmanifest.lua" )
	local pos = 1
	while true do
		local s, e, kind = src:find( "\n(%a+)_scripts?%s*", pos )
		if ( not s ) then break end
		local body = src:match( "^%b{}", e + 1 ) or src:match( '^"[^"]+"', e + 1 ) or ""
		local target = ( kind == "shared" and shared ) or ( kind == side and own ) or nil
		if ( target ) then
			for file in body:gmatch( '"([^"]+)"' ) do target[#target + 1] = file end
		end
		pos = e + 1
	end
	for i = 1, #own do shared[#shared + 1] = own[i] end
	return shared
end

local function resourceGlobals( files )
	local names = {}
	for i = 1, #files do
		for name in ( "\n" .. read( files[i] ) ):gmatch( "\n([%u_][%u%d_]*)%s*=[^=]" ) do names[name] = true end
	end
	return names
end

local function loadInManifestOrder( side )
	local files = manifestScripts( side )
	assert( #files > 0, "no " .. side .. " scripts in the manifest" )
	local owned = resourceGlobals( files )
	local stub
	stub = setmetatable( {}, { __index = function() return stub end, __call = function() return nil end } )
	local current = "?"
	local env = setmetatable( { print = function() end, GetCurrentResourceName = function() return "wk_wars2x" end }, { __index = function( _, k )
		if ( owned[k] ) then error( current .. " uses " .. k .. " before the table is created", 2 ) end
		local v = _G[k]
		if ( v ~= nil ) then return v end
		return stub
	end } )
	env._G = env
	for i = 1, #files do
		current = files[i]
		local chunk = assert( load( read( files[i] ), "@" .. files[i], "t", env ) )
		local ok, err = pcall( chunk )
		assert( ok, files[i] .. ": " .. tostring( err ) )
	end
	return env, owned
end

test( "client scripts load in manifest order without using a table before it exists", function()
	local env, owned = loadInManifestOrder( "client" )
	for _, name in ipairs( { "CONFIG", "UTIL", "PLY", "RADAR", "READER", "SYNC", "RULES" } ) do
		assert( owned[name], name .. " is not created by a client script" )
		eq( type( rawget( env, name ) ), "table", name )
	end
	eq( type( rawget( env, "RADAR" ).IsVehicleJammed ), "function", "RADAR:IsVehicleJammed" )
end )

test( "server scripts load in manifest order without using a table before it exists", function()
	local env = loadInManifestOrder( "server" )
	eq( type( rawget( env, "RULES" ) ), "table", "RULES" )
end )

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
		GetPedInVehicleSeat = function( veh, seat ) return seat == -1 and 11 or 0 end,
		DoesEntityExist = function( e ) return e == 99 or e == 98 end,
		GetAllVehicles = function() return { 99, 98 } end,
		GetVehicleNumberPlateText = function( v ) return v == 98 and "12ABC345" or "OWNCAR1" end,
		GetEntityCoords = function( v ) return v == 98 and { x = 0.0, y = 20.0, z = 0.0 } or { x = 0.0, y = 0.0, z = 0.0 } end,
		GetEntityHeading = function() return 0.0 end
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

local VECTOR3 = {}

local function plateSendWorld( vehicles, seats )
	local fired, handlers = {}, {}
	local byId = {}
	for i = 1, #vehicles do byId[vehicles[i].id] = vehicles[i] end
	local env = loadInStub( { "sh_rules.lua", "sv_events.lua" }, {
		RegisterNetEvent = function( name, fn ) handlers[name] = fn end,
		AddEventHandler = function( name, fn ) handlers[name] = fn end,
		TriggerEvent = function( name, ... ) fired[#fired + 1] = { name, ... } end,
		GetGameTimer = function() return handlers._now or 0 end,
		GetPlayerPed = function( id ) return tonumber( id ) == 1 and 11 or 0 end,
		GetVehiclePedIsIn = function( ped ) return ped == 11 and 1 or 0 end,
		GetPedInVehicleSeat = function( veh, seat ) return ( seats or { [-1] = 11 } )[seat] or 0 end,
		DoesEntityExist = function( e ) return byId[e] ~= nil end,
		GetAllVehicles = function()
			local list = {}
			for i = 1, #vehicles do list[#list + 1] = vehicles[i].id end
			return list
		end,
		GetVehicleNumberPlateText = function( v ) return byId[v] and byId[v].plate end,
		GetEntityCoords = function( v ) local o = byId[v] return setmetatable( { x = o.x, y = o.y, z = o.z or 0.0 }, VECTOR3 ) end,
		GetEntityHeading = function( v ) return byId[v].heading or 0.0 end,
		type = function( v ) if ( getmetatable( v ) == VECTOR3 ) then return "vector3" end return type( v ) end
	} )
	local function send( plate, cam )
		handlers._now = ( handlers._now or 0 ) + 5000
		env.source = 1
		local before = #fired
		handlers["wk:sendPlate"]( plate, cam )
		return #fired > before and fired[#fired][1] == "wk:sendPlateVerified"
	end
	local function speedLock( plate, ant )
		handlers._now = ( handlers._now or 0 ) + 5000
		env.source = 1
		local before = #fired
		handlers["wk:onSpeedLocked"]( ant, 61, 2, plate, { unit = "mph" } )
		if ( #fired == before or fired[#fired][1] ~= "wk:onSpeedLockedVerified" ) then return false, nil end
		return true, fired[#fired][6]
	end
	return send, speedLock
end

test( "a sent plate must belong to a vehicle in the reader's zone", function()
	local send = plateSendWorld( {
		{ id = 1, plate = "PATROL1", x = 0.0, y = 0.0 },
		{ id = 2, plate = " real 12 ", x = 1.5, y = 25.0 },
		{ id = 3, plate = "BEHIND1", x = -1.0, y = -30.0 },
		{ id = 4, plate = "FARAWAY1", x = 0.0, y = 400.0 },
		{ id = 5, plate = "SIDE1", x = 60.0, y = 10.0 },
		{ id = 6, plate = "ABOVE1", x = 0.0, y = 20.0, z = 200.0 }
	} )
	eq( send( "FORGED1", "front" ), false, "forged plate" )
	eq( send( "REAL 12", "front" ), true, "real plate ahead" )
	eq( send( "REAL 12", "rear" ), false, "real plate on the wrong camera" )
	eq( send( "BEHIND1", "rear" ), true, "real plate behind" )
	eq( send( "FARAWAY1", "front" ), false, "far plate" )
	eq( send( "SIDE1", "front" ), false, "plate beside the reader's zone" )
	eq( send( "ABOVE1", "front" ), false, "plate out of range vertically" )
	eq( send( "PATROL1", "front" ), false, "the sender's own plate" )
end )

test( "a speed lock keeps its plate only when the plate is in the antenna's zone", function()
	local _, speedLock = plateSendWorld( {
		{ id = 1, plate = "PATROL1", x = 0.0, y = 0.0 },
		{ id = 2, plate = "REAL12", x = 0.0, y = 25.0 },
		{ id = 3, plate = "FARAWAY1", x = 0.0, y = 400.0 }
	} )
	local ok, plate = speedLock( "real12", "front" )
	eq( ok, true, "real plate ahead verified" ); eq( plate, "REAL12", "real plate kept" )
	ok, plate = speedLock( "FORGED1", "front" )
	eq( ok, true, "speed still verified" ); eq( plate, nil, "forged plate dropped" )
	ok, plate = speedLock( "FARAWAY1", "front" )
	eq( ok, true, "speed still verified" ); eq( plate, nil, "far plate dropped" )
	ok, plate = speedLock( "REAL12", "rear" )
	eq( ok, true, "speed still verified" ); eq( plate, nil, "plate on the other antenna dropped" )
	ok, plate = speedLock( "PATROL1", "front" )
	eq( plate, nil, "own plate dropped" )
	ok, plate = speedLock( nil, "front" )
	eq( ok, true, "no plate" ); eq( plate, nil )
end )

test( "the reader's zone follows the sender's heading", function()
	local send = plateSendWorld( {
		{ id = 1, plate = "PATROL1", x = 0.0, y = 0.0, heading = 90.0 },
		{ id = 2, plate = "WEST1", x = -30.0, y = 0.0 },
		{ id = 3, plate = "NORTH1", x = 0.0, y = 30.0 }
	} )
	eq( send( "WEST1", "front" ), true, "ahead when facing west" )
	eq( send( "NORTH1", "front" ), false, "beside when facing west" )
end )

test( "only the driver or front passenger can send a plate", function()
	local world = {
		{ id = 1, plate = "PATROL1", x = 0.0, y = 0.0 },
		{ id = 2, plate = "REAL12", x = 0.0, y = 20.0 }
	}
	eq( plateSendWorld( world, { [-1] = 11 } )( "REAL12", "front" ), true, "driver" )
	eq( plateSendWorld( world, { [-1] = 50, [0] = 11 } )( "REAL12", "front" ), true, "front passenger" )
	eq( plateSendWorld( world, { [-1] = 50, [0] = 51, [1] = 11 } )( "REAL12", "front" ), false, "rear passenger" )
end )

test( "jam registry: one jam per player and a cap", function()
	local reg = RULES.NewJamRegistry( 2 )
	local car = function( id ) return { veh = id, netId = id + 1000 } end
	local d = reg.Toggle( 1, car( 1 ) )
	eq( #d, 1 ); eq( d[1].netId, 1001 ); eq( d[1].state, true )
	eq( reg.Count(), 1 )
	d = reg.Toggle( 1, car( 1 ) )
	eq( d[1].state, false, "second toggle clears" ); eq( reg.Count(), 0 )
	reg.Toggle( 1, car( 1 ) )
	eq( #reg.Toggle( 1, car( 5 ) ), 1, "a player with a jam toggles it off, never holds two" )
	eq( reg.Count(), 0 )
	reg.Toggle( 1, car( 1 ) )
	reg.Toggle( 2, car( 2 ) )
	eq( #reg.Toggle( 3, car( 3 ) ), 0, "cap reached" )
	eq( reg.Count(), 2 )
	eq( #reg.Toggle( 4, nil ), 0, "not driving" )
end )

test( "jam registry: cleanup on drop and when no longer driving", function()
	local reg = RULES.NewJamRegistry( 10 )
	reg.Toggle( 1, { veh = 11, netId = 111 } )
	reg.Toggle( 2, { veh = 22, netId = 222 } )
	reg.Toggle( 3, { veh = 33, netId = 333 } )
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
	has( "sv_exports.lua", 'TriggerClientEvent( "wk:jamUpdate", -1, deltas[i].netId, deltas[i].state )' )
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

local function globToPattern( glob )
	return "^" .. glob:gsub( "[%-%.%+%[%]%(%)%$%^%%%?]", "%%%0" ):gsub( "%*", "[^/]*" ) .. "$"
end

test( "the help window shows bundled manual page images", function()
	local html = read( "nui/radar.html" )
	local manifestFiles = {}
	for entry in read( "fxmanifest.lua" ):match( "\nfiles%s*(%b{})" ):gmatch( '"([^"]+)"' ) do
		manifestFiles[#manifestFiles + 1] = globToPattern( entry )
	end
	local pages = {}
	for src in html:gmatch( 'data%-src="([^"]+)"' ) do pages[#pages + 1] = src end
	eq( #pages, 11, "manual pages" )
	for i = 1, #pages do
		eq( pages[i], string.format( "manual/page-%02d.webp", i ), "page order" )
		local f = io.open( root .. "nui/" .. pages[i], "rb" )
		assert( f, pages[i] .. " is missing" )
		assert( f:read( 12 ):sub( 9, 12 ) == "WEBP", pages[i] .. " is not WebP" )
		f:close()
		local listed = false
		for j = 1, #manifestFiles do
			if ( ( "nui/" .. pages[i] ):match( manifestFiles[j] ) ) then listed = true end
		end
		assert( listed, pages[i] .. " is not in the manifest files" )
	end
	assert( not html:find( "<iframe", 1, true ), "help still uses an iframe" )
	assert( not read( "fxmanifest.lua" ):find( "manual.pdf", 1, true ), "manifest still ships the PDF" )
	assert( not read( "nui/radar.js" ):find( "manual.pdf", 1, true ), "radar.js still loads the PDF" )
	assert( not io.open( root .. "nui/manual.pdf", "rb" ), "manual.pdf is still in the repository" )
	assert( not read( "nui/radar.js" ):find( "wolfknight98.github.io", 1, true ) )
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

local vec3mt = {}
vec3mt.__index = vec3mt
local function vec3( x, y, z ) return setmetatable( { x = x, y = y, z = z or 0.0 }, vec3mt ) end
vec3mt.__sub = function( a, b ) return vec3( a.x - b.x, a.y - b.y, ( a.z or 0.0 ) - ( b.z or 0.0 ) ) end
vec3mt.__len = function( a ) return math.sqrt( a.x * a.x + a.y * a.y + ( a.z or 0.0 ) * ( a.z or 0.0 ) ) end

local function scanWorld( seed, count, opts )
	opts = opts or {}
	local rnd = seed
	local function r()
		rnd = ( rnd * 1103515245 + 12345 ) % 2147483648
		return rnd / 2147483648
	end
	local w = { own = 1, ents = {}, list = {}, losCalls = 0 }
	w.ents[1] = { pos = vec3( r() * 100, r() * 100, r() * 4 ), hdg = r() * 360, pitch = opts.pitch or ( r() * 20 - 10 ), speed = 20, mdl = 1 }
	for i = 2, count + 1 do
		local p = w.ents[1].pos
		local lateral = opts.farLateral and 60.0 or 0.0
		w.ents[i] = {
			pos = vec3( p.x + lateral + ( r() * 2 - 1 ) * 420, p.y + ( r() * 2 - 1 ) * 420, p.z + ( r() * 2 - 1 ) * 30 ),
			hdg = r() * 360,
			speed = r() < 0.2 and 0.0 or r() * 50,
			mdl = 1 + math.floor( r() * 5 ),
			exists = r() > 0.05,
			los = r() > 0.3
		}
		w.list[#w.list + 1] = i
	end
	if ( opts.farLateral ) then
		local p, h = w.ents[1].pos, math.rad( w.ents[1].hdg )
		for i = 2, count + 1 do
			local along = ( r() * 2 - 1 ) * 300
			w.ents[i].pos = vec3( p.x - math.sin( h ) * along + math.cos( h ) * 60.0, p.y + math.cos( h ) * along + math.sin( h ) * 60.0, p.z )
		end
	end
	return w
end

local function scanEnv( w )
	local dims = { { 1.0, 2.2, 0.8 }, { 1.1, 2.6, 0.9 }, { 1.4, 3.8, 1.6 }, { 0.5, 1.1, 0.7 }, { 1.6, 6.0, 2.0 } }
	return loadInStub( { "config.lua", "sh_rules.lua", "cl_utils.lua", "cl_radar.lua" }, {
		GetCurrentResourceName = function() return "wk_wars2x" end,
		print = function() end,
		PLY = { veh = w.own },
		vector2 = function( x, y ) return vec3( x, y, 0.0 ) end,
		norm = function( v ) local l = #v return vec3( v.x / l, v.y / l, 0.0 ) end,
		dot = function( a, b ) return a.x * b.x + a.y * b.y + ( a.z or 0.0 ) * ( b.z or 0.0 ) end,
		DoesEntityExist = function( v ) return w.ents[v] ~= nil and w.ents[v].exists ~= false end,
		GetEntityCoords = function( v ) return w.ents[v].pos end,
		GetEntitySpeed = function( v ) return w.ents[v].speed end,
		GetEntityHeading = function( v ) return w.ents[v].hdg end,
		GetEntityPitch = function( v ) return w.ents[v].pitch or 0.0 end,
		GetEntityModel = function( v ) return w.ents[v].mdl end,
		GetModelDimensions = function( m )
			local d = dims[m]
			return vec3( -d[1], -d[2], -d[3] ), vec3( d[1], d[2], d[3] )
		end,
		HasEntityClearLosToEntity = function( a, b )
			w.losCalls = w.losCalls + 1
			return w.ents[b].los
		end,
		GetOffsetFromEntityInWorldCoords = function( v, x, y, z )
			local e = w.ents[v]
			local h = math.rad( e.hdg )
			return vec3( e.pos.x + math.cos( h ) * x - math.sin( h ) * y, e.pos.y + math.sin( h ) * x + math.cos( h ) * y, e.pos.z + z )
		end
	} )
end

local function referenceScan( radar, w )
	local out = {}
	local own = w.ents[w.own]
	for _, ray in ipairs( radar.rayTraces ) do
		local h = math.rad( own.hdg )
		local function off( x, y ) return vec3( own.pos.x + math.cos( h ) * x - math.sin( h ) * y, own.pos.y + math.sin( h ) * x + math.cos( h ) * y, own.pos.z ) end
		local s, e = off( ray.startVec.x, 0.0 ), off( ray.endVec.x, ray.endVec.y )
		for _, v in ipairs( w.list ) do
			local t = w.ents[v]
			local dist = #( t.pos - s )
			if ( t.exists ~= false and v ~= w.own and dist < radar:GetMaxCheckDist() and t.speed > 0.1 and own.pitch > -35 and own.pitch < 35 and t.los ) then
				local radius, size = radar:GetDynamicRadius( v )
				local rx, ry = e.x - s.x, e.y - s.y
				local rl = math.sqrt( rx * rx + ry * ry )
				local nx, ny = rx / rl, ry / rl
				local cx, cy = t.pos.x - s.x, t.pos.y - s.y
				local tp = cx * nx + cy * ny
				local opp = cx * cx + cy * cy - tp * tp
				if ( opp < radius * radius and not ( math.sqrt( cx * cx + cy * cy ) - radius * 2 > rl ) ) then
					local rel = tp > 8.0 and 1 or ( tp < -8.0 and -1 or 0 )
					local hd = math.abs( ( own.hdg - t.hdg + 180 ) % 360 - 180 )
					local blocked = ( rel == 1 and hd > 45 and hd < 135 ) or ( rel == -1 and hd > 45 and ( hd < 135 or hd > 215 ) )
					if ( not blocked ) then
						out[#out + 1] = { veh = v, relPos = rel, dist = dist, speed = t.speed, size = size, rayType = ray.rayType }
					end
				end
			end
		end
	end
	return out
end

local function runScan( radar, w )
	for _, ray in ipairs( radar.rayTraces ) do ray.endVec.y = ( ray.rayType == "same" and 0.6 or 0.4 ) * radar:GetMaxCheckDist() end
	radar:ResetCapturedVehicles()
	w.losCalls = 0
	radar:CreateRayThreads( w.own, w.list )
	return radar:GetCapturedVehicles()
end

test( "radar scan returns the same hits as the original trace", function()
	local total = 0
	for seed = 1, 300 do
		local w = scanWorld( seed, 120, { pitch = seed % 25 == 0 and 40.0 or nil } )
		local radar = scanEnv( w ).RADAR
		local got = runScan( radar, w )
		local want = referenceScan( radar, w )
		eq( #got, #want, "hit count seed " .. seed )
		for i = 1, #want do
			local a, b = got[i], want[i]
			eq( a.veh, b.veh, "veh seed " .. seed .. " row " .. i )
			eq( a.relPos, b.relPos, "relPos seed " .. seed )
			eq( a.rayType, b.rayType, "rayType seed " .. seed )
			eq( a.speed, b.speed, "speed seed " .. seed )
			eq( a.size, b.size, "size seed " .. seed )
			assert( math.abs( a.dist - b.dist ) < 1e-9, "dist seed " .. seed )
		end
		total = total + #want
	end
	assert( total > 300, "too few hits to compare: " .. total )
end )

test( "radar scan checks line of sight at most once per vehicle and only for hits", function()
	for seed = 1, 50 do
		local w = scanWorld( seed, 60 )
		local radar = scanEnv( w ).RADAR
		runScan( radar, w )
		assert( w.losCalls <= #w.list, "seed " .. seed .. ": " .. w.losCalls .. " LOS calls for " .. #w.list .. " vehicles" )
	end
	local w = scanWorld( 7, 40, { farLateral = true } )
	local radar = scanEnv( w ).RADAR
	eq( #runScan( radar, w ), 0, "nothing in a beam" )
	eq( w.losCalls, 0, "no LOS calls without a beam hit" )
end )

test( "radar display updates are sent only on change, with a heartbeat", function()
	local sent, now = {}, 0
	local env = loadInStub( { "config.lua", "sh_rules.lua", "cl_utils.lua", "cl_radar.lua" }, {
		GetCurrentResourceName = function() return "wk_wars2x" end,
		print = function() end,
		GetGameTimer = function() return now end,
		SendNUIMessage = function( msg ) sent[#sent + 1] = msg end
	} )
	local radar = env.RADAR
	local function ants( speed, dop )
		return { front = { { speed = speed, dir = 1, dopValue = dop }, { speed = "¦¦¦", dir = 0 } } }
	end
	local function updates()
		local n = 0
		for i = 1, #sent do if ( sent[i]._type == "update" ) then n = n + 1 end end
		return n
	end
	radar:SendDisplayUpdate( "¦50", ants( "¦60", 26.8 ) )
	radar:SendDisplayUpdate( "¦50", ants( "¦60", 26.8 ) )
	eq( updates(), 1, "unchanged display is not resent" )
	now = 300
	radar:SendDisplayUpdate( "¦50", ants( "¦60", 27.1 ) )
	eq( updates(), 2, "doppler change is sent even when the speed text is the same" )
	radar:SendDisplayUpdate( "¦50", { front = nil } )
	eq( updates(), 3, "antenna turning off is sent" )
	radar:SendSettingUpdate()
	radar:SendDisplayUpdate( "¦50", { front = nil } )
	eq( updates(), 4, "any other radar message forces the next update" )
	now = 1400
	radar:SendDisplayUpdate( "¦50", { front = nil } )
	eq( updates(), 5, "heartbeat after a second" )
	radar.vars.dopplerState = true
	radar:SendDisplayUpdate( "¦50", { front = nil } )
	radar:SendDisplayUpdate( "¦50", { front = nil } )
	eq( updates(), 7, "every tick is sent while the doppler tone plays" )
end )

test( "speed formatting and rounding helpers", function()
	local env = loadInStub( { "config.lua", "sh_rules.lua", "cl_utils.lua" }, {
		GetCurrentResourceName = function() return "wk_wars2x" end,
		print = function() end
	} )
	local U = env.UTIL
	eq( U:Round( 4.4 ), 4 )
	eq( U:Round( 4.6, 0 ), 4 + 1 )
	eq( math.type( U:Round( 4.6 ) ), "integer", "whole rounding stays an integer" )
	eq( U:Round( 4.567, 2 ), 4.57 )
	eq( U:Round( 2.5 ), 2, "upstream rounding is kept" )
	eq( U:Round( 90.5 ), 90, "upstream rounding is kept" )
	eq( U:FormatSpeed( 7 ), "¦¦7" )
	eq( U:FormatSpeed( 75 ), "¦75" )
	eq( U:FormatSpeed( 750 ), "750" )
	eq( U:FormatSpeed( 1000 ), "Err" )
	eq( U:IsTableEmpty( {} ), true )
	eq( U:IsTableEmpty( { x = 1 } ), false )
	eq( U:IsTableEmpty( { 1 } ), false )
	eq( #U.ANTS, 2 )
end )

test( "vehicle pool skips boats, helicopters and planes and caches by model", function()
	local checks = 0
	local models = { [11] = "car", [12] = "boat", [13] = "heli", [14] = "plane", [15] = "car" }
	local env = loadInStub( { "config.lua", "sh_rules.lua", "cl_utils.lua", "cl_radar.lua" }, {
		GetCurrentResourceName = function() return "wk_wars2x" end,
		print = function() end,
		GetGamePool = function( name ) eq( name, "CVehicle" ) return { 11, 12, 13, 14, 15, 11 } end,
		GetEntityModel = function( v ) return v end,
		IsThisModelABoat = function( m ) checks = checks + 1 return models[m] == "boat" end,
		IsThisModelAHeli = function( m ) return models[m] == "heli" end,
		IsThisModelAPlane = function( m ) return models[m] == "plane" end
	} )
	local list = env.RADAR:GetAllVehicles()
	eq( table.concat( list, "," ), "11,15,11" )
	eq( checks, 5, "each model is classified once" )
end )

-- CASES

print( string.format( "%d passed, %d failed", passed, failed ) )
os.exit( failed == 0 and 0 or 1 )

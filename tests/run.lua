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

-- CASES

print( string.format( "%d passed, %d failed", passed, failed ) )
os.exit( failed == 0 and 0 or 1 )

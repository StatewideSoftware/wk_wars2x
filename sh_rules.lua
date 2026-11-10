RULES = {}

local ANTENNAS = { front = true, rear = true }
local MAX_STRING = 64
local MAX_KEYS = 64
local MAX_DEPTH = 4

function RULES.SyncTarget( value )
	local id = tonumber( value )
	if ( id == nil or id < 1 or id ~= math.floor( id ) or id > 65535 ) then return nil end
	return math.tointeger( id ) or id
end

function RULES.IsAntenna( value )
	return type( value ) == "string" and ANTENNAS[value] == true
end

function RULES.IsMode( value )
	return type( value ) == "number" and value >= 0 and value <= 3 and value == math.floor( value )
end

function RULES.IsPowerState( value )
	local kind = type( value )
	return kind == "boolean" or kind == "number"
end

local function isPlainValue( value, depth )
	local kind = type( value )
	if ( kind == "nil" or kind == "boolean" ) then return true end
	if ( kind == "number" ) then return value == value and value ~= math.huge and value ~= -math.huge end
	if ( kind == "string" ) then return #value <= MAX_STRING end
	if ( kind ~= "table" or depth >= MAX_DEPTH ) then return false end

	local count = 0
	for k, v in pairs( value ) do
		count = count + 1
		if ( count > MAX_KEYS ) then return false end
		local keyKind = type( k )
		if ( keyKind ~= "string" and keyKind ~= "number" ) then return false end
		if ( keyKind == "string" and #k > MAX_STRING ) then return false end
		if ( not isPlainValue( v, depth + 1 ) ) then return false end
	end

	return true
end

function RULES.IsPlainTable( value )
	return type( value ) == "table" and isPlainValue( value, 0 )
end

function RULES.IsOptionalPlainTable( value )
	return value == nil or RULES.IsPlainTable( value )
end

function RULES.SameVehicleRelay( source, target, vehicleOf )
	local from = RULES.SyncTarget( source )
	local to = RULES.SyncTarget( target )
	if ( from == nil or to == nil or from == to ) then return nil end

	local vehicle = vehicleOf( from )
	if ( vehicle == nil or vehicle == 0 ) then return nil end
	if ( vehicleOf( to ) ~= vehicle ) then return nil end

	return to
end

local ALERT_SEVERITIES = { info = true, warning = true, critical = true }
local ALERT_MAX_LINES = 6
local ALERT_MAX_TEXT = 80

function RULES.TrimPlate( value )
	if ( type( value ) ~= "string" ) then return nil end
	return ( value:gsub( "^%s+", "" ):gsub( "%s+$", "" ) )
end

function RULES.ShouldSetPlateLock( currentPlate, locked, wantedPlate )
	if ( locked ) then return false end
	local current = RULES.TrimPlate( currentPlate )
	local wanted = RULES.TrimPlate( wantedPlate )
	if ( current == nil or wanted == nil or wanted == "" ) then return false end
	return current:upper() == wanted:upper()
end

function RULES.ParseSpeed( value )
	if ( type( value ) == "number" ) then return value end
	if ( type( value ) ~= "string" ) then return nil end
	local digits = value:gsub( "%D", "" )
	if ( digits == "" ) then return nil end
	return tonumber( digits )
end

local function alertText( value )
	if ( type( value ) == "number" ) then value = tostring( value ) end
	if ( type( value ) ~= "string" ) then return nil end
	value = value:gsub( "[%c]", " " )
	if ( #value > ALERT_MAX_TEXT ) then value = value:sub( 1, ALERT_MAX_TEXT ) end
	return value
end

function RULES.NormalizeAlert( payload )
	if ( type( payload ) ~= "table" ) then return nil end

	local cam = payload.cam
	if ( cam ~= nil and not RULES.IsAntenna( cam ) ) then return nil end

	local title = alertText( payload.title )
	if ( title == nil or title == "" ) then return nil end

	local lines = {}
	if ( type( payload.lines ) == "table" ) then
		for i = 1, math.min( #payload.lines, ALERT_MAX_LINES ) do
			local line = alertText( payload.lines[i] )
			if ( line ~= nil and line ~= "" ) then lines[#lines + 1] = line end
		end
	end

	local severity = payload.severity
	if ( not ALERT_SEVERITIES[severity] ) then severity = "info" end

	return {
		cam = cam,
		plate = alertText( RULES.TrimPlate( payload.plate ) ),
		title = title,
		lines = lines,
		severity = severity
	}
end

local EMERGENCY_CLASS = 18
local PLATE_FRONT_AND_BACK = 0
local PLATE_FRONT = 1
local PLATE_BACK = 2
local MAX_BOLO_PLATES = 50

function RULES.IsRadarVehicle( class, model, allowSet, denySet )
	if ( model == nil ) then return false end
	if ( type( allowSet ) == "table" and next( allowSet ) ~= nil ) then
		return allowSet[model] == true
	end
	if ( class ~= EMERGENCY_CLASS ) then return false end
	return not ( type( denySet ) == "table" and denySet[model] == true )
end

function RULES.IsClassBlacklisted( blacklist, class )
	if ( type( blacklist ) ~= "table" or blacklist.enable == false or type( blacklist.classes ) ~= "table" ) then return false end
	for i = 1, #blacklist.classes do
		if ( blacklist.classes[i] == class ) then return true end
	end
	return false
end

function RULES.PlateVisible( plateType, camSign, dir )
	if ( plateType == PLATE_FRONT_AND_BACK ) then return true end
	if ( dir ~= 1 and dir ~= 2 ) then return true end
	local seesFront = ( camSign == 1 ) == ( dir == 2 )
	if ( seesFront ) then return plateType == PLATE_FRONT end
	return plateType == PLATE_BACK
end

function RULES.NormalizeBoloList( list )
	local out, seen = {}, {}
	if ( type( list ) ~= "table" ) then return out end
	for i = 1, math.min( #list, MAX_BOLO_PLATES ) do
		local plate = RULES.TrimPlate( list[i] )
		if ( plate ~= nil and plate ~= "" and #plate <= 8 ) then
			plate = plate:upper()
			if ( not seen[plate] ) then
				seen[plate] = true
				out[#out + 1] = plate
			end
		end
	end
	return out
end

function RULES.IsBoloPlate( list, plate )
	local wanted = RULES.TrimPlate( plate )
	if ( wanted == nil or wanted == "" or type( list ) ~= "table" ) then return false end
	wanted = wanted:upper()
	for i = 1, #list do
		if ( list[i] == wanted ) then return true end
	end
	return false
end

function RULES.PlateKey( plate )
	local key = RULES.TrimPlate( plate )
	if ( key == nil or key == "" or #key > 8 ) then return nil end
	return key:upper()
end



function RULES.MergeSettings( defaults, saved )
	local merged = {}
	for k, v in pairs( defaults ) do merged[k] = v end
	if ( type( saved ) ~= "table" ) then return merged end
	for k, v in pairs( saved ) do
		local default = defaults[k]
		if ( default ~= nil and type( v ) == type( default ) ) then merged[k] = v end
	end
	return merged
end

function RULES.NewThrottle( cooldown )
	local last = {}
	local throttle = {}

	function throttle.Allow( key, now )
		local previous = last[key]
		if ( previous ~= nil and now - previous < cooldown ) then return false end
		last[key] = now
		return true
	end

	function throttle.Clear( key )
		last[key] = nil
	end

	function throttle.Size()
		local count = 0
		for _ in pairs( last ) do count = count + 1 end
		return count
	end

	return throttle
end

local SPEED_UNITS = { mph = true, kmh = true }

function RULES.ValidSendPlate( plate, cam )
	local key = RULES.PlateKey( plate )
	if ( key == nil or not RULES.IsAntenna( cam ) ) then return nil end
	return key
end

local READER_RANGE = 80.0
local READER_BACK_SLACK = 5.0
local READER_HALF_WIDTH = 25.0

local COORD_TYPES = { table = true, vector3 = true }

local function coordsOf( v )
	if ( not COORD_TYPES[type( v )] ) then return nil end
	local x, y, z = v.x, v.y, v.z
	if ( type( x ) ~= "number" or type( y ) ~= "number" ) then return nil end
	return x, y, ( type( z ) == "number" and z or 0.0 )
end

function RULES.InReaderZone( cam, origin, heading, target )
	if ( not RULES.IsAntenna( cam ) or type( heading ) ~= "number" ) then return false end

	local ox, oy, oz = coordsOf( origin )
	local tx, ty, tz = coordsOf( target )
	if ( ox == nil or tx == nil ) then return false end

	local dx, dy, dz = tx - ox, ty - oy, tz - oz
	if ( dx * dx + dy * dy + dz * dz > READER_RANGE * READER_RANGE ) then return false end

	local h = math.rad( heading )
	local fx, fy = -math.sin( h ), math.cos( h )
	local along = ( dx * fx + dy * fy ) * ( cam == "front" and 1 or -1 )
	local lateral = dx * fy - dy * fx

	return along >= -READER_BACK_SLACK and math.abs( lateral ) <= READER_HALF_WIDTH
end

function RULES.ValidSpeedLock( ant, speed, dir, plate, info )
	if ( not RULES.IsAntenna( ant ) ) then return nil end
	if ( type( speed ) ~= "number" or speed ~= speed or speed < 0 or speed > 999 or speed ~= math.floor( speed ) ) then return nil end
	if ( dir ~= nil and dir ~= 0 and dir ~= 1 and dir ~= 2 ) then return nil end

	local key = nil
	if ( plate ~= nil ) then
		key = RULES.PlateKey( plate )
		if ( key == nil ) then return nil end
	end

	local unit = nil
	if ( info ~= nil ) then
		if ( type( info ) ~= "table" ) then return nil end
		unit = info.unit
		if ( unit ~= nil and not SPEED_UNITS[unit] ) then return nil end
	end

	return { ant = ant, speed = speed, dir = dir, plate = key, unit = unit }
end

function RULES.NewJamRegistry( maxJams )
	local jams = {}
	local count = 0
	local registry = {}

	local function remove( owner, deltas )
		local jam = jams[owner]
		if ( jam == nil ) then return end
		jams[owner] = nil
		count = count - 1
		deltas[#deltas + 1] = { netId = jam.netId, state = false }
	end

	function registry.Toggle( owner, driving )
		local deltas = {}
		if ( jams[owner] ~= nil ) then
			remove( owner, deltas )
			return deltas
		end
		if ( driving == nil or driving.netId == nil or driving.netId == 0 ) then return deltas end
		if ( count >= maxJams ) then return deltas end
		jams[owner] = { veh = driving.veh, netId = driving.netId }
		count = count + 1
		deltas[#deltas + 1] = { netId = driving.netId, state = true }
		return deltas
	end

	function registry.Drop( owner )
		local deltas = {}
		remove( owner, deltas )
		return deltas
	end

	function registry.Sweep( stillDriving )
		local deltas = {}
		local stale = {}
		for owner, jam in pairs( jams ) do
			if ( not stillDriving( owner, jam.veh ) ) then stale[#stale + 1] = owner end
		end
		for i = 1, #stale do remove( stale[i], deltas ) end
		return deltas
	end

	function registry.IsPlateJammed( plate, plateOf )
		local key = RULES.PlateKey( plate )
		if ( key == nil ) then return false end
		for _, jam in pairs( jams ) do
			if ( RULES.PlateKey( plateOf( jam.veh ) ) == key ) then return true end
		end
		return false
	end

	function registry.NetIds()
		local list = {}
		for _, jam in pairs( jams ) do list[#list + 1] = jam.netId end
		return list
	end

	function registry.Count()
		return count
	end

	function registry.Has( owner )
		return jams[owner] ~= nil
	end

	return registry
end

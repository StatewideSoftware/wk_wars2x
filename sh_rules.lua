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

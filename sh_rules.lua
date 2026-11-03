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

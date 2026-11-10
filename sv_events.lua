local plateThrottle = RULES.NewThrottle( 1000 )
local speedThrottle = RULES.NewThrottle( 500 )

local function senderVehicle( src )
	local ped = GetPlayerPed( tostring( src ) )
	if ( ped == 0 ) then return nil end

	local veh = GetVehiclePedIsIn( ped, false )
	if ( veh == 0 or not DoesEntityExist( veh ) ) then return nil end

	return veh, ped
end

local function readerVehicle( src )
	local veh, ped = senderVehicle( src )
	if ( veh == nil ) then return nil end
	if ( GetPedInVehicleSeat( veh, -1 ) ~= ped and GetPedInVehicleSeat( veh, 0 ) ~= ped ) then return nil end

	return veh
end

local function plateInReaderZone( key, cam, veh )
	local vehicles = GetAllVehicles()
	if ( type( vehicles ) ~= "table" ) then return false end

	local origin, heading = nil, nil

	for i = 1, #vehicles do
		local other = vehicles[i]
		if ( other ~= veh and RULES.PlateKey( GetVehicleNumberPlateText( other ) ) == key and DoesEntityExist( other ) ) then
			if ( origin == nil ) then
				origin, heading = GetEntityCoords( veh ), GetEntityHeading( veh )
			end
			if ( RULES.InReaderZone( cam, origin, heading, GetEntityCoords( other ) ) ) then return true end
		end
	end

	return false
end

RegisterNetEvent( "wk:sendPlate", function( plate, cam )
	local src = source
	local key = RULES.ValidSendPlate( plate, cam )
	if ( key == nil ) then return end
	if ( not plateThrottle.Allow( src, GetGameTimer() ) ) then return end

	local veh = readerVehicle( src )
	if ( veh == nil or not plateInReaderZone( key, cam, veh ) ) then return end

	TriggerEvent( "wk:sendPlateVerified", src, key, cam )
end )

RegisterNetEvent( "wk:onSpeedLocked", function( ant, speed, dir, plate, info )
	local src = source
	local lock = RULES.ValidSpeedLock( ant, speed, dir, plate, info )
	if ( lock == nil ) then return end
	if ( not speedThrottle.Allow( src, GetGameTimer() ) ) then return end

	local veh = senderVehicle( src )
	if ( veh == nil ) then return end

	local plate = lock.plate
	if ( plate ~= nil and not plateInReaderZone( plate, lock.ant, veh ) ) then plate = nil end

	TriggerEvent( "wk:onSpeedLockedVerified", src, lock.ant, lock.speed, lock.dir, plate, { unit = lock.unit } )
end )

AddEventHandler( "playerDropped", function()
	plateThrottle.Clear( source )
	speedThrottle.Clear( source )
end )

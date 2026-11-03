local plateThrottle = RULES.NewThrottle( 1000 )
local speedThrottle = RULES.NewThrottle( 500 )

local function inVehicle( src )
	local ped = GetPlayerPed( tostring( src ) )
	if ( ped == 0 ) then return false end

	local veh = GetVehiclePedIsIn( ped, false )
	return veh ~= 0 and DoesEntityExist( veh )
end

RegisterNetEvent( "wk:sendPlate", function( plate, cam )
	local src = source
	local key = RULES.ValidSendPlate( plate, cam )
	if ( key == nil ) then return end
	if ( not plateThrottle.Allow( src, GetGameTimer() ) ) then return end
	if ( not inVehicle( src ) ) then return end

	TriggerEvent( "wk:sendPlateVerified", src, key, cam )
end )

RegisterNetEvent( "wk:onSpeedLocked", function( ant, speed, dir, plate, info )
	local src = source
	local lock = RULES.ValidSpeedLock( ant, speed, dir, plate, info )
	if ( lock == nil ) then return end
	if ( not speedThrottle.Allow( src, GetGameTimer() ) ) then return end
	if ( not inVehicle( src ) ) then return end

	TriggerEvent( "wk:onSpeedLockedVerified", src, lock.ant, lock.speed, lock.dir, lock.plate, { unit = lock.unit } )
end )

AddEventHandler( "playerDropped", function()
	plateThrottle.Clear( source )
	speedThrottle.Clear( source )
end )

--[[---------------------------------------------------------------------------------------

	Wraith ARS 2X
	Created by WolfKnight
	
	For discussions, information on future updates, and more, join 
	my Discord: https://discord.gg/fD4e6WD 
	
	MIT License

	Copyright (c) 2020-2021 WolfKnight

	Permission is hereby granted, free of charge, to any person obtaining a copy
	of this software and associated documentation files (the "Software"), to deal
	in the Software without restriction, including without limitation the rights
	to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
	copies of the Software, and to permit persons to whom the Software is
	furnished to do so, subject to the following conditions:

	The above copyright notice and this permission notice shall be included in all
	copies or substantial portions of the Software.

	THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
	IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
	FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
	AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
	LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
	OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
	SOFTWARE.

---------------------------------------------------------------------------------------]]--

local function vehicleOf( id )
	local playerId = tostring( id )
	if ( not DoesPlayerExist( playerId ) ) then return nil end

	local ped = GetPlayerPed( playerId )
	if ( ped == 0 ) then return nil end

	local vehicle = GetVehiclePedIsIn( ped, false )
	if ( vehicle == 0 or not DoesEntityExist( vehicle ) ) then return nil end

	return vehicle
end

local function relayTarget( src, target )
	return RULES.SameVehicleRelay( src, target, vehicleOf )
end


--[[----------------------------------------------------------------------------------
	Sync server events
----------------------------------------------------------------------------------]]--
RegisterNetEvent( "wk_wars2x_sync:sendPowerState" )
AddEventHandler( "wk_wars2x_sync:sendPowerState", function( target, state )
	if ( not RULES.IsPowerState( state ) ) then return end

	local to = relayTarget( source, target )
	if ( to == nil ) then return end

	TriggerClientEvent( "wk_wars2x_sync:receivePowerState", to, state )
end )

RegisterNetEvent( "wk_wars2x_sync:sendAntennaPowerState" )
AddEventHandler( "wk_wars2x_sync:sendAntennaPowerState", function( target, state, ant )
	if ( type( state ) ~= "boolean" or not RULES.IsAntenna( ant ) ) then return end

	local to = relayTarget( source, target )
	if ( to == nil ) then return end

	TriggerClientEvent( "wk_wars2x_sync:receiveAntennaPowerState", to, state, ant )
end )

RegisterNetEvent( "wk_wars2x_sync:sendAntennaMode" )
AddEventHandler( "wk_wars2x_sync:sendAntennaMode", function( target, ant, mode )
	if ( not RULES.IsAntenna( ant ) or not RULES.IsMode( mode ) ) then return end

	local to = relayTarget( source, target )
	if ( to == nil ) then return end

	TriggerClientEvent( "wk_wars2x_sync:receiveAntennaMode", to, ant, mode )
end )

RegisterNetEvent( "wk_wars2x_sync:sendLockAntennaSpeed" )
AddEventHandler( "wk_wars2x_sync:sendLockAntennaSpeed", function( target, ant, data )
	if ( not RULES.IsAntenna( ant ) or not RULES.IsOptionalPlainTable( data ) ) then return end

	local to = relayTarget( source, target )
	if ( to == nil ) then return end

	TriggerClientEvent( "wk_wars2x_sync:receiveLockAntennaSpeed", to, ant, data )
end )

RegisterNetEvent( "wk_wars2x_sync:sendLockCameraPlate" )
AddEventHandler( "wk_wars2x_sync:sendLockCameraPlate", function( target, cam, data )
	if ( not RULES.IsAntenna( cam ) or not RULES.IsOptionalPlainTable( data ) ) then return end

	local to = relayTarget( source, target )
	if ( to == nil ) then return end

	TriggerClientEvent( "wk_wars2x_sync:receiveLockCameraPlate", to, cam, data )
end )


--[[----------------------------------------------------------------------------------
	Radar data sync server events
----------------------------------------------------------------------------------]]--
RegisterNetEvent( "wk_wars2x_sync:requestRadarData" )
AddEventHandler( "wk_wars2x_sync:requestRadarData", function( target )
	local src = source
	local to = relayTarget( src, target )
	if ( to == nil ) then return end

	TriggerClientEvent( "wk_wars2x_sync:getRadarDataFromDriver", to, src )
end )

RegisterNetEvent( "wk_wars2x_sync:sendRadarDataForPassenger" )
AddEventHandler( "wk_wars2x_sync:sendRadarDataForPassenger", function( playerFor, data )
	if ( not RULES.IsPlainTable( data ) ) then return end

	local to = relayTarget( source, playerFor )
	if ( to == nil ) then return end

	TriggerClientEvent( "wk_wars2x_sync:receiveRadarData", to, data )
end )

RegisterNetEvent( "wk_wars2x_sync:sendUpdatedOMData" )
AddEventHandler( "wk_wars2x_sync:sendUpdatedOMData", function( playerFor, data )
	if ( not RULES.IsPlainTable( data ) ) then return end

	local to = relayTarget( source, playerFor )
	if ( to == nil ) then return end

	TriggerClientEvent( "wk_wars2x_sync:receiveUpdatedOMData", to, data )
end )

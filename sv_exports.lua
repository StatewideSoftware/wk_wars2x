--[[---------------------------------------------------------------------------------------

	Wraith ARS 2X
	Created by WolfKnight
	
	For discussions, information on future updates, and more, join 
	my Discord: https://discord.gg/fD4e6WD 
	
	MIT License

	Copyright (c) 2020 WolfKnight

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

-- Although there is only one export at the moment, more may be added down the line. 

--[[---------------------------------------------------------------------------------------
	Locks the designated plate reader camera for the given client. 

	Parameters:
		clientId:
			The id of the client
		cam:
			The camera to lock, either "front" or "rear"
		beepAudio:
			Play an audible beep, either true or false
		boloAudio:
			Play the bolo lock sound, either true or false
---------------------------------------------------------------------------------------]]--
function TogglePlateLock( clientId, cam, beepAudio, boloAudio )
	TriggerClientEvent( "wk:togglePlateLock", clientId, cam, beepAudio, boloAudio )
end

function SetPlateLock( clientId, cam, plate, bolo )
	TriggerClientEvent( "wk:setPlateLock", clientId, cam, plate, nil, bolo )
end

function getVersionData()
	return GetResourceMetadata( GetCurrentResourceName(), "version" )
end

ActiveRadars = {}

RegisterNetEvent( "wk_wars2x:ActiveRadarsTable", function( _, state )
	local src = source
	if ( type( state ) ~= "boolean" ) then return end
	ActiveRadars[src] = state and "show" or nil
end )

RegisterNetEvent( "wk_wars2x:ActiveRadarsTableHidden", function( _, state )
	local src = source
	if ( type( state ) ~= "boolean" ) then return end
	ActiveRadars[src] = ( not state ) and "show" or nil
end )

RegisterNetEvent( "wk_wars2x:GetActiveRadarsTable", function()
	local src = source
	TriggerClientEvent( "wk_wars2x:ReturnActiveRadarTable", src, next( ActiveRadars ) ~= nil and ActiveRadars or false )
end )

local MAX_JAMS = 128

local jamRegistry = RULES.NewJamRegistry( MAX_JAMS )
local jamThrottle = RULES.NewThrottle( 2000 )
local listThrottle = RULES.NewThrottle( 2000 )

local function drivenVehicle( src )
	local ped = GetPlayerPed( tostring( src ) )
	if ( ped == 0 ) then return nil end

	local veh = GetVehiclePedIsIn( ped, false )
	if ( veh == 0 or not DoesEntityExist( veh ) or GetPedInVehicleSeat( veh, -1 ) ~= ped ) then return nil end

	return veh
end

local function broadcastJams( deltas )
	for i = 1, #deltas do
		TriggerClientEvent( "wk_wars2x:JamUpdate", -1, deltas[i].netId, deltas[i].state )
	end
end

local function toggleJam( src, plate )
	local driving = nil
	local veh = drivenVehicle( src )

	if ( veh ~= nil ) then
		driving = { veh = veh, netId = NetworkGetNetworkIdFromEntity( veh ), plate = GetVehicleNumberPlateText( veh ) }
	end

	broadcastJams( jamRegistry.Toggle( src, plate, driving ) )
end

local function currentPlate( veh )
	if ( veh == nil or not DoesEntityExist( veh ) ) then return nil end
	return GetVehicleNumberPlateText( veh )
end

function SetPlayerJam( playerId, state )
	local src = RULES.SyncTarget( playerId )
	if ( src == nil or ( state == true ) == jamRegistry.Has( src ) ) then return jamRegistry.Has( src or 0 ) end

	toggleJam( src, nil )
	return jamRegistry.Has( src )
end

function IsPlateJammed( plate )
	return jamRegistry.IsPlateJammed( plate, currentPlate )
end

RegisterNetEvent( "wk_wars2x:SendJammedPlate", function( plate )
	local src = source
	if ( type( plate ) ~= "string" ) then return end
	if ( not jamThrottle.Allow( src, GetGameTimer() ) ) then return end

	toggleJam( src, plate )
end )

RegisterNetEvent( "wk_wars2x:RequestJammedList", function()
	local src = source
	if ( not listThrottle.Allow( src, GetGameTimer() ) ) then return end

	TriggerClientEvent( "wk_wars2x:JamList", src, jamRegistry.NetIds() )
end )

CreateThread( function()
	while ( true ) do
		Wait( 5000 )

		if ( jamRegistry.Count() > 0 ) then
			broadcastJams( jamRegistry.Sweep( function( owner, veh )
				return drivenVehicle( owner ) == veh
			end ) )
		end
	end
end )

AddEventHandler( "playerDropped", function()
	local src = source
	ActiveRadars[src] = nil
	jamThrottle.Clear( src )
	listThrottle.Clear( src )
	broadcastJams( jamRegistry.Drop( src ) )
end )

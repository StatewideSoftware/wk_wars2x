# Wraith ARS 2X

The Statewide radar and plate reader for FiveM, built on [Wraith ARS 2X](https://github.com/WolfKnight98/wk_wars2x) by WolfKnight. It pairs with the Statewide CAD: plate reads, locks and speed locks reach the CAD through the `statewide` resource, and the CAD can lock a plate or show an alert on the radar. It works with scripts written for upstream Wraith ARS 2X. The server makes no web requests except its version check, and the in-game help manual ships with the resource.

## Installation
1. Download `wk_wars2x-<version>.zip` from the [releases page](https://github.com/StatewideSoftware/wk_wars2x/releases).
2. Unzip it into your server's `resources` folder. Any folder name works.
3. Add `ensure wk_wars2x` (or your folder name) to your server configuration.

The resource has no dependencies.

## Default key binds
Players can change every key in GTA Settings > Key Bindings > FiveM.

| Action | Default key | Command |
| --- | --- | --- |
| Open remote | F5 | `radar_remote` |
| Toggle doppler audio mute | Left Shift + open remote key | |
| Lock/unlock front antenna | Numpad 8 | `radar_fr_ant` |
| Lock/unlock rear antenna | Numpad 5 | `radar_bk_ant` |
| Front antenna transmit/hold | unbound | `radar_fr_ant_st` |
| Rear antenna transmit/hold | unbound | `radar_bk_ant_st` |
| Lock/unlock front plate | Numpad 9 | `radar_fr_cam` |
| Lock/unlock rear plate | Numpad 6 | `radar_bk_cam` |
| Send front plate | unbound | `radar_fr_send` |
| Send rear plate | unbound | `radar_bk_send` |
| Toggle key lock | L | `radar_key_lock` |

Double-clicking a plate in the plate reader also sends it. `/reset_radar_data` clears a player's saved settings; the Reset UI Positions button in UI settings brings back a window that ended up off screen.

## Configuration
Everything lives in `config.lua`. The settings added by this fork:

| Setting | Default | What it does |
| --- | --- | --- |
| `enable_doppler` | `true` | Allows doppler audio. Each player starts with it at zero volume and turns it up in the operator menu. |
| `blacklist` | enabled, classes 13 to 16 and 22 | Vehicle classes the plate reader shows as `noPlateValue`. |
| `realisticPlateScanning` | `true` | Reads only the plate that faces the camera, so a car with no front plate cannot be read from the front. |
| `noPlateValue` | `"NO PLATE"` | Text shown when a plate cannot be read. No plate event is sent for it. |
| `patrolVehicleModels` | empty | Spawn names allowed to use the radar. When empty, every emergency class vehicle can. |
| `patrolVehicleDenyModels` | empty | Emergency class spawn names that never get the radar. Ignored while the allow list has entries. |
| `speedCalibration` | off | Per-unit multiplier, offset, dead zone and smoothing. Applies only when `enabled = true`. |
| `plateLineOfSight` | `true` | The plate reader ignores vehicles hidden behind buildings or objects. |
| `keyDefaults.front_state`, `rear_state` | unbound | Antenna transmit/hold keys. |
| `keyDefaults.plate_front_send`, `plate_rear_send` | unbound | Send plate keys. |

A `config.lua` from an earlier version keeps its old behavior: when `enable_doppler`, `realisticPlateScanning` or `plateLineOfSight` is missing it counts as `false`, and speed calibration stays off unless `speedCalibration.enabled` is `true`.

Saved operator menu settings from earlier versions load as they are; settings they lack take the defaults.

## Events and exports

### Use the verified events
Any player can trigger a net event from their own client with any arguments. The raw events below exist for compatibility, but a consumer that acts on them can be fed forged data. Listen to the `*Verified` server events instead.

"Verified" means the server checked that the arguments are well formed, the sender is within the rate limit, and the sender is in a vehicle. For `wk:sendPlateVerified` the sender must also be the driver or front passenger, and the plate must belong to another vehicle within 80 m on the side of the sending camera (up to 25 m to either side). It does not prove the player's job, department or duty status, or that the vehicle is an emergency vehicle; check that in your own resource. On `wk:onSpeedLockedVerified`, `ant`, `speed` and `dir` are what the operator's client reports, not a reading the server took, and any occupant of the vehicle can send it: check the seat and treat the speed as the operator's claim before you issue a citation from it.

Register verified events with `AddEventHandler` only, never `RegisterNetEvent`, so clients cannot trigger them.

| Server event | Arguments | Fired when |
| --- | --- | --- |
| `wk:sendPlateVerified` | `source, plate, cam` | The operator sends a plate. `plate` is trimmed and upper case, `cam` is `"front"` or `"rear"`. At most once per second per player; a refused plate still uses the second. |
| `wk:onSpeedLockedVerified` | `source, ant, speed, dir, plate, info` | The operator locks a speed. `speed` is a whole number from 0 to 999 in the operator's unit, `dir` is `0` unknown, `1` same direction, `2` opposite, `plate` is the matching camera's locked plate, or `nil` when there is none or it is not on another vehicle in that camera's zone (the same check as `wk:sendPlateVerified`), `info.unit` is `"mph"` or `"kmh"`. |

```lua
AddEventHandler( "wk:sendPlateVerified", function( source, plate, cam )
	if ( not IsPlayerOnDuty( source ) ) then return end
	LookUpPlate( source, plate, cam )
end )
```

### Raw client to server events
Unchanged argument order from upstream 1.3.1; new arguments are appended.

| Event | Arguments |
| --- | --- |
| `wk:onPlateScanned` | `cam, plate, index, info` |
| `wk:onPlateLocked` | `cam, plate, index, info` |
| `wk:onSpeedLocked` | `ant, speed, dir, plate, info` |
| `wk:sendPlate` | `plate, cam` |

`info` on the plate events is `{ v = 2, class, veh, netId, model, coords, plate }`. `veh` is the client's entity handle and means nothing on the server, so use `netId`. `plate` is trimmed. Plate events are not verified; treat them as untrusted input.

### Server to client events
| Event | Arguments | Behavior |
| --- | --- | --- |
| `wk:togglePlateLock` | `cam, beep, bolo` | Upstream toggle. |
| `wk:setPlateLock` | `cam, plate, index, bolo` | Locks `cam` only when it currently shows `plate`. Leaves a different plate alone and never unlocks. |
| `wk:showAlert` | `{ cam, plate, title, lines, severity }` | Shows an alert under the plate reader for 10 seconds. Text only, up to 6 lines of 80 characters. `severity` is `info`, `warning` or `critical`. |

### Exports
| Side | Export | Arguments | Returns |
| --- | --- | --- | --- |
| Server | `TogglePlateLock` | `clientId, cam, beepAudio, boloAudio` | |
| Server | `SetPlateLock` | `clientId, cam, plate, bolo` | |
| Server | `SetPlayerJam` | `playerId, state` | whether the player now has a jam |
| Server | `IsPlateJammed` | `plate` | boolean |
| Client | `GetDisplayState` | | boolean |
| Client | `IsEitherAntennaOn` | | boolean |

### Radar jamming
A jam belongs to a driver and the vehicle they are driving. Each player can hold one jam. A jam ends when the player turns it off, leaves the driver's seat (checked when they toggle and every 5 seconds) or leaves the server. Jammed vehicles show no speed on any radar.

- `SetPlayerJam( playerId, true )` jams the vehicle that player is driving; `false` clears it.
- `IsPlateJammed( plate )` compares against each jammed vehicle's current plate, read on the server, so changing plates after jamming is reflected.
- Clients receive `wk:jamUpdate( netId, state )` for each change and `wk:jamList( netIds )` after they ask with `wk:requestJamList`.

## Compatibility
| Consumer | What it uses | Works with this build |
| --- | --- | --- |
| Scripts written for upstream Wraith ARS 2X 1.3.1 | The first three arguments of the plate events, `TogglePlateLock`, `wk:togglePlateLock` | Yes, unchanged. Every upstream event and export keeps its name and argument order; new arguments are appended. |
| Scripts that read a fourth `{ class, veh }` argument on the plate events | `info.class`, `info.veh` | Yes. Both keys are still in `info`, next to the new ones. |
| The `statewide` resource | Native path: `info.netId`, `SetPlateLock`, `wk:showAlert`, the `*Verified` events | Yes. It turns on the native path when the resource's `version` metadata has the `-statewide.` suffix, and falls back to the upstream events on any other build. |

A script can tell this build apart by the `-statewide.` suffix in the resource's `version` metadata, for example `GetResourceMetadata( "wk_wars2x", "version", 0 )`.

## Upstream issues addressed
| Issue | Change |
| --- | --- |
| #34, #44, #48, #55, #63 | Key binds, settings and NUI callbacks work under any folder name. |
| #37, #42, #50, #53 | Reset UI Positions button. |
| #47, #49, #54 | `wk:onSpeedLocked` and `wk:onSpeedLockedVerified`. |
| #52 | Send plate key binds, double-click and `wk:sendPlateVerified`. |
| #60 | Missing settings fall back to defaults. |
| #39 | Server-checked radar jamming. |

Fixes that have no upstream issue:

| Area | Change |
| --- | --- |
| Radar sync | The server relays sync events only between players in the same vehicle and checks every argument's type. Upstream relays to any player id the client names. |
| Plate reader | Plates are written to the radar as text, so a plate cannot inject HTML into another player's radar. |
| Plate reader | The plate reader menu holds more than one BOLO plate. |

## License
MIT, see `LICENSE`. The Heebo and Segment7 fonts are under the SIL Open Font License; their license files are in `nui/fonts`.

## Reporting issues
Open an issue on the [issue tracker](https://github.com/StatewideSoftware/wk_wars2x/issues) with your server build, the steps to reproduce, and any errors from the F8 console or the server console.

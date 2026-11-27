/*
    ================================================================================
    File: fn_mvSquadDetachToHold.sqf
    Module: Movement
    Author: FTCS Team
    Description: Takes a whole squad OUT of the platoon formation world.

                 It is the SINGLE WRITER of "outside the formation" for a
                 squad-scope order (teamAttachment = DETACHED_HOLD). Before this
                 function existed, that value only appeared in comments and in a
                 backup file: no live code ever wrote it, which is why "Move to
                 Target & Hold" could not leave the formation and the squad kept
                 marching with the lieutenant (RPT 2026-11-27 18:58).

                 ============================ WHAT IT WRITES ==========================
                 anchor + every SQUAD_BOUND team of the squad (registry only, Rule
                 15/16 - no AI command is issued here):

                     teamAttachment = <attachment>        (default DETACHED_HOLD)
                         -> the platoon pipelines (cross-country, trail, road) stop
                            giving these groups a seat (Lesson 40 contract).

                     movingMode = <mode>                  (default HOLD_POSITION)
                         -> this is what makes every follow loop EXIT: each loop's
                            `while` compares its own mode, so any other value ends
                            it on the next tick.

                 The MODE is a parameter because the two phases of a hold order need
                 different values:
                     "HOLD_POSITION"       -> CONSOLIDATION (arrived): anchored to the
                                              world, only a new order moves it.
                     "MOVING_TO_OBJECTIVE" -> MARCH phase: leaves the formation (so
                                              the follow loop stops dragging) while
                                              still allowing a march thread to run.
                 Hard-coding HOLD_POSITION here is what killed the march that had
                 just been launched (Lesson 45: "only the first one moved").

                 ====================== DETACHED-FREE IS NOT TOUCHED ==================
                 Only SQUAD_BOUND teams are written. A deployed scout
                 (DETACHED_FREE) is deliberately left out: it is outside the squad's
                 movement world until the explicit rejoin restores SQUAD_BOUND.

                 The march itself is NOT started here (one responsibility per
                 function): fn_mvSquadHoldMove / fn_mvSquadAdvanceToPoint own it.

     Params:
         0: GROUP  - Squad anchor group.
         1: STRING - OPTIONAL attachment to stamp (default "DETACHED_HOLD";
                     "DETACHED_FREE" is used for autonomous screens).
         2: STRING - OPTIONAL movingMode to write (default "HOLD_POSITION").
     Returns:
         NUMBER - Number of groups detached (anchor included).
     Compatibility: Arma 3 (SQF) | Designed for Enforce Script (Arma 4) port.
    ================================================================================
*/

params [
    ["_squad", grpNull],
    ["_attachment", "DETACHED_HOLD"],
    ["_mode", "HOLD_POSITION"]
];

if (!(_squad isEqualType grpNull) || { isNull _squad }) exitWith { 0 };
if (!(_attachment isEqualType "")) then { _attachment = "DETACHED_HOLD"; };
if (!(_mode isEqualType "")) then { _mode = "HOLD_POSITION"; };

private _grpId = groupId _squad;

// The squad itself plus every SQUAD_BOUND team: fn_movementBoundTeams already
// filters by the sentinel, so a deployed scout is neither frozen nor detached by
// this order (it belongs to the squad doctrinally, but not to its movement world).
private _boundTeams = [_squad] call FTCS_fnc_movementBoundTeams;
private _groups = [_squad];
{
    if (!isNull _x && { !(_x isEqualTo _squad) }) then { _groups pushBack _x; };
} forEach _boundTeams;

{
    private _g = _x;
    if (!isNull _g) then {
        private _gid = groupId _g;
        // Mode first: it is what releases every follow loop (they compare their own
        // mode against the value they were launched with).
        [_gid, "movingMode", _mode] call FTCS_fnc_registrySet;
        // Outside the formation: no seat in any column/formation from now on.
        [_gid, "teamAttachment", _attachment] call FTCS_fnc_registrySet;
    };
} forEach _groups;

if (missionNamespace getVariable ["FTCS_Debug_Mode", false]) then {
    diag_log format ["[FTCS][MV] DETACH %1: %2 groups -> movingMode=%3, teamAttachment=%4",
        _grpId, count _groups, _mode, _attachment];
};

count _groups

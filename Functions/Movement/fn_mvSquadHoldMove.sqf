/*
    ================================================================================
    File: fn_mvSquadHoldMove.sqf
    Module: Movement
    Author: FTCS Team
    Description: SQUAD "take and hold this ground" order (HOLD / DEFEND).
                 It is the ROOT-MOVE primitive: only the squad ROOT marches to the
                 marked point, and the squad's own hierarchy drags the rest.

                 ============================== WHY ROOT =============================
                 The squad is a TWO-LEVEL tree, not a flat list (verified in code):
                     anchor (isSquadLeaderGroup) : relPosition[2] -> platoon HQ group
                     every inner team            : relPosition[2] -> its squad anchor
                 Each follow thread projects its slot from ITS OWN `_leader`, so
                 moving the ANCHOR makes every team follow with its own offset: the
                 formation geometry is preserved BY CONSTRUCTION (that is exactly why
                 Keep works). Giving every team an absolute destination instead (the
                 previous attempt) fought the hierarchy and the squad straggled.

                 ============================ ORDER LIFECYCLE =========================
                     PHASE 1 - MARCH
                         root only: movingMode = MOVING_TO_OBJECTIVE
                             -> the root's follow loop exits (it no longer follows
                                the lieutenant) and the march loop can own it.
                         inner teams: NOT touched. They stay FOLLOWING_COMMANDER_*
                             and keep following the root, so they arrive in formation.
                         The previous implementation froze the whole squad BEFORE the
                         march, which killed the very threads that had to move it
                         (Lesson 45: "only the first one moved").
                     PHASE 2 - CONSOLIDATE (on arrival)
                         fn_mvSquadDetachToHold writes HOLD_POSITION + DETACHED_HOLD on
                         the root and on every team -> every follow thread exits and
                         the squad is anchored to the world.
                         Facing: DEFEND faces the marked point; HOLD keeps the
                         platoon axis of advance.
                         >>> EXTENSION POINT: "seek cover" for DEFEND belongs HERE,
                         >>> after the freeze, using fn_platoonAdvanceAxis (or the
                         >>> marked point) as the threat direction. The march above
                         >>> must not change for that.

                 =========================== DETACHED-FREE CONTRACT ====================
                 A group with teamAttachment = "DETACHED_FREE" is OUTSIDE the squad's
                 movement world (deployed scouts): it is neither moved nor frozen by
                 this order. It rejoins only through the explicit scout rejoin, which
                 restores SQUAD_BOUND. The root itself is rejected in that state.

     Params:
         0: GROUP  - Squad anchor group (the ROOT).
         1: ARRAY  - Target world position [x, y, z] (the marked point).
         2: STRING - OPTIONAL intent: "HOLD" (default) | "DEFEND".
         3: NUMBER - OPTIONAL explicit arrival facing in degrees (-1 = derive).
     Returns:
         BOOLEAN - true when the root march was dispatched.
     Compatibility: Arma 3 (SQF) | Designed for Enforce Script (Arma 4) port.
    ================================================================================
*/

params [
    ["_squad", grpNull],
    ["_targetPos", [0, 0, 0]],
    ["_intent", "HOLD"],
    ["_arrivalFacing", -1]
];

if (!(_squad isEqualType grpNull) || { isNull _squad } || { count _targetPos < 2 }) exitWith { false };
if (!(_intent isEqualType "")) then { _intent = "HOLD"; };
_intent = toUpper _intent;
if (!(_arrivalFacing isEqualType 0)) then { _arrivalFacing = -1; };

private _grpId = groupId _squad;

// --- 0. DETACHED-FREE guard (single source: the registry sentinel) -----------
private _rootEntry = (missionNamespace getVariable ["FTCS_Groups_Registry_Table", createHashMap]) getOrDefault [_grpId, createHashMap];
private _rootAttachment = if (_rootEntry isEqualType createHashMap) then { _rootEntry getOrDefault ["teamAttachment", "SQUAD_BOUND"] } else { "SQUAD_BOUND" };
if (_rootAttachment == "DETACHED_FREE") exitWith {
    systemChat format ["[MV ORDER] %1: squad is detached (scouts) - rejoin it before ordering a hold.", _grpId];
    diag_log format ["[FTCS][MV] *** HOLD REFUSED %1: teamAttachment=DETACHED_FREE.", _grpId];
    false
};

// --- 1. Resolve the squad's own teams (SQUAD_BOUND only) ---------------------
// fn_movementBoundTeams already filters by the sentinel, so a deployed scout is
// neither moved nor frozen by this order.
private _boundTeams = [_squad] call FTCS_fnc_movementBoundTeams;
private _teams = [];
{
    if (!isNull _x && { !(_x isEqualTo _squad) }) then { _teams pushBack _x; };
} forEach _boundTeams;

// --- 2. Arrival facing ------------------------------------------------------
//   DEFEND -> face the marked point (defending a position means watching it).
//   HOLD   -> keep the platoon axis of advance (canonical source, Rule 20).
private _facing = _arrivalFacing;
if (_facing < 0) then {
    if (_intent == "DEFEND") then {
        _facing = [_targetPos, getPosATL (leader _squad)] call BIS_fnc_dirTo;
    } else {
        _facing = [leader _squad] call FTCS_fnc_platoonAdvanceAxis;
    };
};

// --- 3. PHASE 1: the ROOT leaves the formation and marches -------------------
// Only the root's mode changes: its follow loop exits, its own teams keep
// following it (they still see the root as their reference leader).
[_grpId, "movingMode", "MOVING_TO_OBJECTIVE"] call FTCS_fnc_registrySet;

// Wake the root: the march primitive only navigates (Lesson 19 - the deployment
// leaves the movement AI frozen and `move` on a sleeping group is ignored).
[_squad, (leader _squad), false] call FTCS_fnc_groupAwakenForMarch;
[_squad, _targetPos, "HOLD", _facing] spawn FTCS_fnc_mvTeamMarchLoop;

if (missionNamespace getVariable ["FTCS_Debug_Mode", false]) then {
    diag_log format ["[FTCS][MV] HOLD-MOVE root='%1' intent=%2 target=%3 facing=%4 teams=%5",
        _grpId, _intent, _targetPos, round _facing, count _teams];
};

// --- 4. PHASE 2 supervisor: consolidate on arrival --------------------------
// Separate thread because the march loop owns navigation and exits on arrival
// (it writes HOLD_POSITION for the root). This supervisor only waits for that
// terminal state and then freezes the squad as a unit.
[_squad, _teams, _intent, _facing] spawn {
    params ["_root", "_teams", "_intent", "_facing"];

    private _rootId = groupId _root;
    private _waited = 0;

    // Wait for the march loop to finish (root no longer MOVING_TO_OBJECTIVE) or
    // for the safety timeout. The loop already flips the mode on arrival.
    waitUntil {
        sleep 0.5;
        _waited = _waited + 0.5;
        private _m = [_rootId, "movingMode"] call FTCS_fnc_registryGet;
        (isNil "_m") || { _m != "MOVING_TO_OBJECTIVE" } || { _waited > 120 } || { isNull _root } || { count (units _root) == 0 }
    };

    if (isNull _root || { count (units _root) == 0 }) exitWith {};

    // Freeze the squad: HOLD_POSITION + DETACHED_HOLD on the root and every team.
    // This is what stops the inner follow loops (they compare their own mode) and
    // removes the squad from every platoon pipeline (Lesson 40 contract).
    [_root, "DETACHED_HOLD", "HOLD_POSITION"] call FTCS_fnc_mvSquadDetachToHold;

    // Defensive posture + final facing pass (the march loop aligned the root;
    // teams take the same facing so the squad holds a coherent sector).
    {
        if (!isNull _x) then {
            _x setFormation "LINE";
            _x setBehaviour "AWARE";
            _x setCombatMode "YELLOW";
            if (!isNull (leader _x)) then { _x setFormDir _facing; };
            { _x setUnitPos "AUTO"; } forEach (units _x);
        };
    } forEach ([_root] + _teams);

    if (missionNamespace getVariable ["FTCS_Debug_Mode", false]) then {
        diag_log format ["[FTCS][MV] HOLD-CONSOLIDATED %1: %2 groups anchored (intent %3, facing %4)",
            _rootId, 1 + count _teams, _intent, round _facing];
    };
};

true

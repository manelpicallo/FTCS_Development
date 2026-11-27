/*
    ================================================================================
    File: fn_squadOrderApply.sqf
    Module: Squads
    Author: FTCS Team
    Description: Single dispatcher that applies a commander order to the squad
                 currently addressed through the Squad & Scout Directives menu.
                 Orders are resolved against the persisted commander target
                 (Targeting class) when the order needs a world point.

                 ACCEPTED ORDER CODES (the real ones, as dispatched by the router
                 fn_applyCommandToTarget; every code is also accepted WITHOUT the
                 "SQD_" prefix for callers of the older convention):
                     SQD_ADVANCE             : fixed 25m bound FORWARD along the
                                               platoon's canonical axis of advance
                                               (symmetric to SQD_FALL_BACK). Works
                                               both in formation (contextual
                                               dispatcher re-anchors the slot) and
                                               detached (free-move primitive).
                     SQD_FLANK_OPEN_L/_R     : fixed 25m bound perpendicular to the
                                               axis; the formation slot is NOT
                                               rotated permanently.
                     SQD_FALL_BACK           : fixed 25m bound 180deg of the axis.
                     SQD_MOVE_ADVANCE_DETACH : move to target, then HOLD (anchored
                                               to that world point via the march
                                               loop's terminal HOLD_POSITION).
                     SQD_MOVE_ADVANCE_KEEP   : move to target; the contextual
                                               dispatcher re-anchors the formation
                                               slot there (Move & Keep).
                     SQD_DEFEND              : hold and defend. Context-sensitive:
                                               with a marked target, a directed
                                               bound ends with the squad anchored in
                                               HOLD_POSITION facing the point; with
                                               no target, freeze in place (STOP).
                     SQD_REJOIN_FORMATION / REJOIN : clear any pinned anchor and
                                               RESTART the formation-follow chain
                                               (the follow thread is relaunched).
                     SQD_TARGET_MARK         : legacy - the real capture is handled
                                               by fn_squadTarget3DScan; this case
                                               only reports the persisted target.
                 All movement orders operate in the commander's platoon (the
                 player's platoon); scout squads resolve through the scout
                 registry exactly like the formation menus do.
    Params:
        0: NUMBER | GROUP | STRING - Squad slot index (1-based, matches
                                     FTCS_MENU_SquadOrders_X), the squad anchor
                                     GROUP, or a registry groupId STRING.
        1: STRING - Order token (see table above).
    Returns:
        BOOLEAN - true when the order was applied.
    Compatibility: Arma 3 (SQF) | Designed for Enforce Script (Arma 4) port.
    ================================================================================
*/

// Hard argument contract: the addressed squad may arrive as a GROUP (the router
// passes the group object), a STRING (groupId) or a NUMBER (legacy slot index),
// and a typed `params` element would silently CONVERT it (Lesson 41) - a group
// would become a number and the order would land on the wrong squad. The
// parameter is therefore UNTYPED and validated below; the order token is a
// plain String (non-string values are mapped to "" by the conversion, which
// lands on the "unknown order" default instead of executing anything).
params [
    ["_slotIndex", 1],
    ["_order", ""]
];

if (_order == "") exitWith { false };

// --- Resolve the addressed squad group --------------------------------------
// Dual input contract: callers may pass a GROUP directly (as the Squad Directives
// menu dispatcher in fn_applyCommandToTarget does for slot-parsed order tokens)
// or a NUMBER slot index (legacy contract). A STRING is also accepted when it
// matches a group ID in the groups registry (FTCS_Groups_Registry_Table key).
private _group = objNull;
private _groupID = "";
private _entry = locationNull;
private _registryEntryValid = false;

private _pltId = missionNamespace getVariable ["FTCS_Player_Platoon_ID", 1];
private _registry = missionNamespace getVariable ["FTCS_Platoons_Registry", createHashMap];
private _plt = _registry getOrDefault [_pltId, createHashMap];
private _squadList = _plt getOrDefault ["squads", []];

switch (typeName _slotIndex) do {
    case "GROUP";
    case "OBJECT": {
        if (!isNull _slotIndex && { { _x == (leader _slotIndex) } count (units _slotIndex) > 0 }) then {
            _group = _slotIndex;
            _groupID = groupId _group;
            _entry = FTCS_Groups_Registry_Table getOrDefault [_groupID, createHashMap];
            _registryEntryValid = (count _entry > 0);
        };
    };
    case "STRING": {
        _groupID = _slotIndex;
        _group = missionNamespace getVariable [_groupID, objNull];
        if (isNull _group) then {
            // Fallback: search the platoon squad list by groupId string
            { if (groupId _x == _groupID) exitWith { _group = _x }; } forEach _squadList;
        };
        _entry = FTCS_Groups_Registry_Table getOrDefault [_groupID, createHashMap];
        _registryEntryValid = (count _entry > 0);
    };
    default {
        if (_slotIndex <= count _squadList) then {
            _group = _squadList select (_slotIndex - 1);
        };
        if (!isNull _group) then {
            _groupID = groupId _group;
            _entry = FTCS_Groups_Registry_Table getOrDefault [_groupID, createHashMap];
            _registryEntryValid = (count _entry > 0);
        };
    };
};
// Scout slot fallback: the scout submenu shares this dispatcher with a special index
if (isNull _group && { typeName _slotIndex == "SCALAR" && { _slotIndex == 99 } }) then {
    _group = missionNamespace getVariable ["FTCS_Scout_Group", objNull];
};
if (isNull _group) exitWith {
    systemChat format ["[SQD ORDER] Error: no squad resolved for slot %1.", _slotIndex];
    false
};

private _grpId = groupId _group;

// --- Resolve the marked commander target ------------------------------------
// The tuple is POSITIONAL and starts with a BOOLEAN:
//   [isObject, targetType, objectRef, approachPos, impactPos, distance, bearing, label, markTime]
// It must be read BY INDEX. The old `_target params [["_tPos",[0,0,0]], ...]`
// assigned the fields in ORDER (position 0 -> _tPos), so _tPos received the
// isObject BOOLEAN and _tObj the "terrain" STRING: every order that needed the
// marked position got false, i.e. "no target" (silent refusal).
private _target = [] call FTCS_fnc_targetGet;
private _tPos = [0, 0, 0];
private _tObj = objNull;
private _tLabel = "";
if (_target isEqualType [] && { count _target >= 8 }) then {
    _tPos = _target select 3;                  // approachPos - where to march to
    _tObj = _target select 2;                  // objectRef (objNull for terrain)
    _tLabel = _target select 7;                // human-readable label
};
if (!(_tPos isEqualType [])) then { _tPos = [0, 0, 0]; };
if (!(_tLabel isEqualType "")) then { _tLabel = ""; };
private _hasTarget = ((count _tPos) >= 2) && { !(_tPos isEqualTo [0, 0, 0]) };

// Movement orders require a target (they are gated disabled in the menu, but the
// runtime re-validation keeps the guarantee even if the menu state went stale).
// Row 1 ("Mark Target at Crosshair") never reaches this dispatcher: the router
// handles SQD_TARGET_MARK_<n> with fn_squadTarget3DScan. The legacy case is kept
// so a hand-typed token still resolves, but it only reports the persisted target.
private _needsTarget = _order in
    ["SQD_MOVE_ADVANCE_DETACH", "SQD_MOVE_ADVANCE_KEEP", "SQD_DEFEND"];

if (_needsTarget && { !_hasTarget }) exitWith {
    systemChat "[SQD ORDER] No marked target - mark a target first (option 1).";
    false
};

switch (_order) do
{
    case "SQD_TARGET_MARK": {
        // Handled by fn_squadTarget3DScan (menu rebuild + auto reopen). Here we
        // only confirm the persisted target exists.
        if (_hasTarget) then {
            systemChat format ["[SQD ORDER] Target marked: %1 (%2m).", _tLabel, round ((getPosATL player) distance2D _tPos)];
        };
        true
    };

    case "SQD_MOVE_ADVANCE_DETACH": {
        // Advance to the target and HOLD.
        // NOTE (do NOT reintroduce the old writes): writing movingMode = "STOP"
        // BEFORE calling the movement dispatcher made it land on its default
        // branch and refuse the order ("no movement primitive for mode 'STOP'");
        // and the pinnedAnchorPos it used to write has no reader. The HOLD is
        // produced by fn_mvTeamMarchLoop itself (terminal HOLD_POSITION on
        // arrival), which is the canonical "anchored, only a new order moves it"
        // state documented in FTCS_Data_Structure_Reference.md.
        // Intent HOLD: march to the marked point and STAY there, OUT of the
        // formation. The dispatcher detaches the squad (teamAttachment =
        // DETACHED_HOLD + movingMode HOLD_POSITION on the anchor and every team,
        // so the follow loop exits) before starting the march. Without the intent
        // the squad kept marching with the lieutenant (RPT 2026-11-27 18:58).
        [_group, _tPos, -1, "HOLD"] call FTCS_fnc_mvSquadMoveOrder;
        systemChat format ["[SQD ORDER] %1: advance & hold at %2.", _grpId, _tLabel];
        true
    };

    case "SQD_MOVE_ADVANCE_KEEP": {
        // Contextual move-to-point: the Movement dispatcher picks the primitive
        // by the squad's active movingMode (formation shift preserves geometry
        // in cross-country; free-move primitive when detached; road refused).
        // Intent KEEP = re-anchor the formation slot at the point (the squad keeps
        // following the platoon from its new slot - the historical behaviour).
        // (Legacy raw move/doMove + orphan pinnedAnchor removed.)
        [_group, _tPos, -1, "KEEP"] call FTCS_fnc_mvSquadMoveOrder;
        systemChat format ["[SQD ORDER] %1: move to %2.", _grpId, _tLabel];
        true
    };

    // NOTE: legacy dead cases SQD_MOVE_FLANK / SQD_MOVE_FALL_BACK removed -
    // they wrote movingMode STOP before dispatching, which made
    // mvFormationShift refuse the order (pre-Movement-era code, never invoked).

    // The router (fn_applyCommandToTarget) prefixes every squad-scope token it
    // forwards here with "SQD_" (ADVANCE -> "SQD_ADVANCE", FLANK_OPEN_L ->
    // "SQD_FLANK_OPEN_L"). Those prefixed codes are accepted alongside the legacy
    // bare names, so either calling convention lands on the same branch.
    case "ADVANCE";
    case "SQD_ADVANCE": {
        // ADVANCE: move 0deg ALONG the platoon's CURRENT axis of advance, a
        // fixed 25m (symmetric to FALL_BACK's 180deg), keeping the platoon's
        // facing on arrival. In formation the contextual dispatcher re-anchors
        // the squad's formation slot 25m forward (geometry preserved); detached,
        // the free-move primitive (mvSquadAdvanceToPoint) owns the march.
        private _refLeader = leader _group;
        private _pltIdA = missionNamespace getVariable ["FTCS_Player_Platoon_ID", 1];
        private _pltGrpA = missionNamespace getVariable [format ["FTCS_Platoon_Group_%1", _pltIdA], objNull];
        if (!isNull _pltGrpA) then { _refLeader = leader _pltGrpA; };
        if (isNull _refLeader) exitWith {
            systemChat "[SQD ORDER] Error: no platoon leader to derive the axis of advance from.";
            false
        };

        // Axis of advance - CANONICAL platoon reference (same as FLANK/FALL_BACK)
        private _axisDir = [_refLeader] call FTCS_fnc_platoonAdvanceAxis;
        private _sqdPos = getPosATL (leader _group);
        if (count _sqdPos < 2) then { _sqdPos = getPosATL _refLeader; };
        private _tgt = _sqdPos getPos [25, _axisDir];

        // Walk the squad forward THROUGH THE FORMATION SYSTEM (same contract as
        // the flank/fall-back bounds: dispatcher picks the primitive by mode,
        // arrival facing = platoon axis of advance).
        [_group, _tgt, _axisDir] call FTCS_fnc_mvSquadMoveOrder;
        systemChat format ["[SQD ORDER] %1: advancing 25m (along advance %2deg).", _grpId, round _axisDir];
        true
    };

    case "FLANK_OPEN_R";
    case "FLANK_OPEN_L";
    case "SQD_FLANK_OPEN_R";
    case "SQD_FLANK_OPEN_L": {
        // FLANK MOVE (perpendicular bound): the squad moves 90deg LEFT/RIGHT of
        // the platoon's CURRENT axis of advance, a fixed 25m, then stops there
        // facing the platoon's direction of advance. The formation slot bearing
        // is NOT rotated permanently - this is a positional bound, not a slot
        // re-anchor (the follow loop keeps the canonical slot as-is).
        // Axis of advance = the platoon leader's heading (world direction the
        // formation is moving in right now).
        private _refLeader = leader _group;
        private _pltIdF = missionNamespace getVariable ["FTCS_Player_Platoon_ID", 1];
        private _pltGrpF = missionNamespace getVariable [format ["FTCS_Platoon_Group_%1", _pltIdF], objNull];
        if (!isNull _pltGrpF) then { _refLeader = leader _pltGrpF; };
        if (isNull _refLeader) exitWith {
            systemChat "[SQD ORDER] Error: no platoon leader to derive the axis of advance from.";
            false
        };

        // Axis of advance - CANONICAL platoon reference (fn_platoonAdvanceAxis):
        // road anchor advanceDir > ABS frozen lock > live REL direction.
        private _axisDir = [_refLeader] call FTCS_fnc_platoonAdvanceAxis;
        private _flankRight = (_order in ["FLANK_OPEN_R", "SQD_FLANK_OPEN_R"]);
        private _flankDir = _axisDir + (if (_flankRight) then { 90 } else { -90 });
        private _sqdPos = getPosATL (leader _group);
        if (count _sqdPos < 2) then { _sqdPos = getPosATL _refLeader; };
        private _tgt = _sqdPos getPos [25, _flankDir];

        // Walk the squad to the flank point THROUGH THE FORMATION SYSTEM:
        // mvSquadMoveOrder delegates to the mode-matching primitive, which owns
        // the march and the ON-ARRIVAL alignment. The platoon axis of advance
        // is passed as the arrival facing (4th dispatcher param) so the squad
        // ends up facing the platoon's direction of march - no synchronous
        // setFormDir here (it would fight the follow loop).
        [_group, _tgt, _axisDir] call FTCS_fnc_mvSquadMoveOrder;
        systemChat format ["[SQD ORDER] %1: flanking %2 25m (perpendicular to advance %3deg).", _grpId, if (_flankRight) then { "RIGHT" } else { "LEFT" }, round _axisDir];
        true
    };

    case "FALL_BACK";
    case "SQD_FALL_BACK": {
        // FALL BACK: move 180deg opposite to the platoon's CURRENT axis of
        // advance, a fixed 25m, keeping the platoon's facing on arrival.
        private _refLeader = leader _group;
        private _pltIdB = missionNamespace getVariable ["FTCS_Player_Platoon_ID", 1];
        private _pltGrpB = missionNamespace getVariable [format ["FTCS_Platoon_Group_%1", _pltIdB], objNull];
        if (!isNull _pltGrpB) then { _refLeader = leader _pltGrpB; };
        if (isNull _refLeader) exitWith {
            systemChat "[SQD ORDER] Error: no platoon leader to derive the axis of advance from.";
            false
        };

        // Axis of advance - CANONICAL platoon reference (see FLANK branch above)
        private _axisDir = [_refLeader] call FTCS_fnc_platoonAdvanceAxis;
        private _backDir = _axisDir + 180;
        private _sqdPos = getPosATL (leader _group);
        if (count _sqdPos < 2) then { _sqdPos = getPosATL _refLeader; };
        private _tgt = _sqdPos getPos [25, _backDir];

        // Walk the squad back THROUGH THE FORMATION SYSTEM (same contract as
        // the flank bound: dispatcher picks the primitive, which owns the march
        // and aligns the squad to the platoon axis on arrival - no synchronous
        // setFormDir, no detach race on platoon advance).
        [_group, _tgt, _axisDir] call FTCS_fnc_mvSquadMoveOrder;
        systemChat format ["[SQD ORDER] %1: falling back 25m (opposite to advance %2deg).", _grpId, round _axisDir];
        true
    };

    case "SQD_DEFEND": {
        // HOLD & DEFEND, context-sensitive by marked target:
        //   - target marked -> the squad LEAVES the formation, marches to the
        //     marked point as a unit, stops ON it and faces it. "Leaves the
        //     formation" is the whole point: Defend used to go through the
        //     formation-shift primitive, so the squad re-anchored its slot and
        //     kept marching with the lieutenant (RPT 2026-11-27 18:59).
        //     The intent DEFEND makes the dispatcher detach the squad
        //     (fn_mvSquadDetachToHold) and run the anchor march; the arrival
        //     facing toward the point is applied by the march loop itself.
        //     HOLD_POSITION is the canonical "anchored, only a NEW order moves it"
        //     state (see FTCS_Data_Structure_Reference.md): it does not respond to
        //     platoon formation orders, only to an explicit rejoin or a new one.
        //   - no target    -> freeze in place exactly where it stands (STOP +
        //     doStop), the legacy behaviour.
        // Both variants adopt a defensive posture.
        if (_hasTarget) then {
            private _holdDir = [_tPos, getPosATL (leader _group)] call BIS_fnc_dirTo;
            [_group, _tPos, -1, "DEFEND"] call FTCS_fnc_mvSquadMoveOrder;
            { _x setUnitPos "AUTO"; } forEach (units _group);
            systemChat format ["[SQD ORDER] %1: holding and defending %2 (facing %3deg).", _grpId, _tLabel, round _holdDir];
        } else {
            // No point to defend: freeze where the squad stands, as a unit. No
            // detachment is written here - the squad keeps its formation seat and
            // simply does not move until a new order arrives (detaching is a
            // movement-world decision and belongs to fn_mvSquadHoldMove).
            [_grpId, "movingMode", "HOLD_POSITION"] call FTCS_fnc_registrySet;
            { doStop _x; } forEach (units _group);
            systemChat format ["[SQD ORDER] %1: holding and defending current position.", _grpId];
        };
        _group setBehaviour "AWARE";
        _group setCombatMode "YELLOW";
        true
    };

    case "REJOIN";
    case "SQD_REJOIN_FORMATION": {
        // REJOIN: the router's default translation for an unrecognised squad
        // token (and the explicit "Rejoin Platoon Formation" row) lands here.
        // Clear pinned anchors and resume the formation-follow chain.
        [_grpId, "pinnedAnchorPos", nil] call FTCS_fnc_registrySet;
        [_grpId, "pinnedKeepFormation", nil] call FTCS_fnc_registrySet;

        // HOLD / DEFEND detach the squad (teamAttachment = DETACHED_HOLD) so the
        // platoon pipelines stop giving it a seat (Lesson 40 contract). REJOIN is
        // the ONLY order that undoes that: without restoring SQUAD_BOUND on the
        // anchor and on every team, the squad would come back with a follow mode
        // but NO formation seat - "rejoined" on paper, ignored by every order.
        //
        // MEMBERSHIP BY IDENTITY, NEVER BY ATTACHMENT (RPT 2026-11-27 20:04):
        // this used to call fn_movementBoundTeams, which filters on
        // `teamAttachment == "SQUAD_BOUND"`. A squad just released from Hold is ALL
        // DETACHED_HOLD, so that call returned [] and only the anchor was rejoined -
        // "only the first group moved" again, by another route. The squad is now
        // enumerated from the registry by "squadId" (the doctrinal membership that
        // survives any attachment state), excluding DETACHED_FREE groups: a deployed
        // scout was detached ON PURPOSE and has its own rejoin.
        private _squadKey = if (_entry isEqualType createHashMap) then { _entry getOrDefault ["squadId", ""] } else { "" };
        private _rejoinGroups = [_group];
        private _liveMapRJ = createHashMap;
        { if (!isNull _x) then { _liveMapRJ set [groupId _x, _x]; }; } forEach allGroups;
        private _scoutSkip = [];
        if (_squadKey != "") then {
            {
                private _gidRJ = _x;
                private _entryRJ = _y;
                if (_entryRJ isEqualType createHashMap
                    && { (_entryRJ getOrDefault ["squadId", ""]) isEqualTo _squadKey }) then {
                    // Deployed scouts keep their own state: they rejoin through the
                    // Scout Directives menu, not through the squad row.
                    if ((_entryRJ getOrDefault ["teamAttachment", "SQUAD_BOUND"]) != "DETACHED_FREE") then {
                        private _gRJ = _liveMapRJ getOrDefault [_gidRJ, grpNull];
                        if (!isNull _gRJ && { !(_gRJ in _rejoinGroups) }) then { _rejoinGroups pushBack _gRJ; };
                    } else {
                        _scoutSkip pushBack _gidRJ;
                    };
                };
            } forEach FTCS_Groups_Registry_Table;
        };

        // FALLBACK BY LINK FIELD (Lesson 3 / Point 18): if the targeted anchor has
        // no squadId in its registry entry, the squad is resolved through the
        // registry-stamped link "parentSquadGroup" (teams point at their anchor)
        // instead of being abandoned. Reference equality only, never names.
        if (_squadKey == "") then {
            private _anchorSelf = _group;
            {
                private _entryFB = _y;
                if (_entryFB isEqualType createHashMap
                    && { (_entryFB getOrDefault ["parentSquadGroup", grpNull]) isEqualTo _anchorSelf }) then {
                    private _gFB = _liveMapRJ getOrDefault [_x, grpNull];
                    if (!isNull _gFB && { !(_gFB in _rejoinGroups) }) then { _rejoinGroups pushBack _gFB; };
                };
            } forEach FTCS_Groups_Registry_Table;
            diag_log format ["[FTCS][REJOIN] *** %1 has no squadId - resolved %2 groups by parentSquadGroup.", _grpId, count _rejoinGroups];
        };

        {
            if (!isNull _x) then {
                private _rgid = groupId _x;
                [_rgid, "teamAttachment", "SQUAD_BOUND"] call FTCS_fnc_registrySet;
                [_rgid, "movingMode", "FOLLOWING_COMMANDER_REL"] call FTCS_fnc_registrySet;
            };
        } forEach _rejoinGroups;

        if (missionNamespace getVariable ["FTCS_Debug_Mode", false]) then {
            diag_log format ["[FTCS][REJOIN] %1 squadId='%2' -> %3 groups rejoined, %4 scouts left detached (%5)",
                _grpId, _squadKey, count _rejoinGroups, count _scoutSkip, _scoutSkip];
        };

        // Restart the follow thread for EVERY rejoined group. The mode above is not
        // enough: a follow loop exists only for groups whose thread was launched,
        // and the ones coming back from Hold/Defend have none (their loop exited
        // when HOLD_POSITION was written). The launcher also halts the list first
        // and relaunches each group, so passing the FULL squad list here is what
        // made the difference between "one group moved" and "the squad moved".
        if (count _rejoinGroups > 0) then {
            [[_rejoinGroups, "FOLLOWING_COMMANDER_REL"], FTCS_fnc_formationsGroupListFollowCommander] spawn {
                params ["_args", "_fnc"];
                _args call _fnc;
            };
        };
        systemChat format ["[SQD ORDER] %1: rejoining formation.", _grpId];
        true
    };

    default {
        systemChat format ["[SQD ORDER] Unknown order token: %1.", _order];
        false
    };
};

/*
    ================================================================================
    File: fn_mvSquadMoveOrder.sqf
    Module: Movement
    Author: FTCS Team
    Description: Contextual movement dispatcher for squad move-to-point orders.
                 The SINGLE entry point every squad movement menu/shortcut must
                 use: it reads the ORDER INTENT and the squad's active movingMode
                 and delegates to the matching Movement-class primitive, so each
                 movement context has exactly one implementation of its arrival
                 geometry.

                 ORDER INTENT (3rd param, the decisive input):
                     "KEEP"   - march to the point and RE-ANCHOR the formation slot
                                there (squad stays in the formation and follows the
                                lieutenant from the new slot)          -> mvFormationShift
                     "HOLD"   - march the ROOT to the point, leave the formation
                                and anchor the whole squad there on arrival
                                -> fn_mvSquadHoldMove
                     "DEFEND" - same lifecycle, and on arrival the squad faces the
                                marked point (extension point for future cover-seeking)
                                -> fn_mvSquadHoldMove
                     "MOVE"   - neutral point movement decided by movingMode alone
                                (ADVANCE / FLANK / FALL BACK bounds and any legacy
                                caller that carries no intent)

                 WHY THE INTENT IS NEEDED (RPT 2026-11-27 18:58-18:59):
                 deciding on movingMode alone made the three rows collapse into one.
                 A squad in a formation is ALWAYS FOLLOWING_COMMANDER_REL/ABS, so
                 Keep, Hold and Defend all selected mvFormationShift - which only
                 re-anchors the slot. The squad walked to the mark and then kept
                 marching with the lieutenant, whatever the row said.

                 MODE TABLE (used when the intent does not force a primitive):
                     FOLLOWING_COMMANDER_REL / _ABS -> fn_mvFormationShift
                         (cross-country formation shift: geometry preserved,
                          target becomes the new squad anchor)
                     HOLD_POSITION / MOVING_TO_OBJECTIVE / FREE_MOVE / STOP / AT_WILL
                                                    -> fn_mvSquadAdvanceToPoint
                         (detached movement: contact-line arrival geometry;
                          HOLD_POSITION = squad anchored by a previous order,
                          a NEW order re-dispatches it; MOVING_TO_OBJECTIVE =
                          a march in progress, a newer order supersedes it)
                     FOLLOWING_ROAD / FOLLOWING_TRAIL -> (future primitives;
                         refused for now with clear feedback)
    Params:
        0: GROUP - Squad group receiving the move order.
        1: ARRAY - Target world position [x, y, z] (marked/confirmed point).
        2: NUMBER - OPTIONAL arrival facing in degrees (world bearing the squad
                    aligns to ON ARRIVAL). Default -1 = face the objective (the
                    marked-point behaviour). Flank/fall-back orders pass the
                    platoon axis of advance so the squad ends up facing the
                    formation's direction of march.
        3: STRING - OPTIONAL order intent: "KEEP" (default, the historical
                    behaviour) | "HOLD" | "DEFEND" | "MOVE".
    Returns:
        BOOLEAN - true when a primitive accepted the order.
    Compatibility: Arma 3 (SQF) | Designed for Enforce Script (Arma 4) port.
    ================================================================================
*/

params [
    ["_squad", grpNull],
    ["_targetPos", [0, 0, 0]],
    ["_arrivalFacing", -1, [0]],
    ["_intent", "KEEP"]
];

if (isNull _squad || { count _targetPos < 2 }) exitWith { false };
if (!(_squad isEqualType grpNull)) exitWith { false };
if (!(_intent isEqualType "")) then { _intent = "KEEP"; };
_intent = toUpper _intent;

private _grpId = groupId _squad;
private _mode = [_grpId, "movingMode"] call FTCS_fnc_registryGet;

// ENTRY TRACE (debug only): proves the call ARRIVED and with which mode/intent.
// Without it, an order that dies between the router and the primitive (as happened
// on 2026-11-27 18:44: dispatch + TARGET-GET and then NOTHING) is indistinguishable
// from an order that never left the menu.
if (missionNamespace getVariable ["FTCS_Debug_Mode", false]) then {
    diag_log format ["[FTCS][MV-ORDER] %1 mode='%2' intent='%3' target=%4 squad=%5",
        _grpId, _mode, _intent, _targetPos, (str _squad)];
};

// -----------------------------------------------------------------------------
// 1. HOLD / DEFEND: a ROOT MOVE, not a flat list move.
//
//    The squad is a two-level tree (anchor -> teams) and each follow thread
//    projects its slot from ITS OWN leader. Therefore only the ROOT is sent to the
//    marked point; the teams arrive by following it (formation preserved by
//    construction, exactly like Keep). Freezing the whole squad BEFORE the march
//    is what killed the threads in earlier attempts (Lesson 45).
//    fn_mvSquadHoldMove owns the lifecycle: march phase -> freeze on arrival.
// -----------------------------------------------------------------------------
if (_intent in ["HOLD", "DEFEND"]) then {
    if (_mode in ["FOLLOWING_ROAD", "FOLLOWING_TRAIL"]) exitWith {
        systemChat format ["[MV ORDER] %1: leave the column march first (%2).", _grpId, _mode];
        diag_log format ["[FTCS][MV-ORDER] Refused %1 (intent %2 in mode %3).", _grpId, _intent, _mode];
        false
    };
    [_squad, _targetPos, _intent, _arrivalFacing] call FTCS_fnc_mvSquadHoldMove;
} else {

    // -------------------------------------------------------------------------
    // 2. KEEP / MOVE: the historical mode-driven dispatch.
    // -------------------------------------------------------------------------
    switch (true) do {
        case (_mode in ["FOLLOWING_COMMANDER_REL", "FOLLOWING_COMMANDER_ABS"]): {
            [_squad, _targetPos] call FTCS_fnc_mvFormationShift;
            true
        };
        // Detached contexts: the squad is NOT in a platoon formation follow chain,
        // so the free-move primitive owns the march and its arrival geometry.
        // HOLD_POSITION (squad anchored by a previous order) and MOVING_TO_OBJECTIVE
        // (march in progress) must accept a new order here: without this case a
        // detached squad could never be re-addressed by any movement command.
        // FREE_MOVE is reserved (no writer yet) but maps to the same primitive.
        // STOP and AT_WILL are included because they are the states a squad really
        // holds after a hold/defend order or before any formation exists: leaving
        // them out made "Move to Target & Hold" refuse itself (it wrote STOP right
        // before calling this dispatcher) and made every order on a squad without a
        // formation fall through to the refusal below (RPT 2026-11-27).
        case (_mode in ["HOLD_POSITION", "MOVING_TO_OBJECTIVE", "FREE_MOVE", "STOP", "AT_WILL"]): {
            [_squad, _targetPos, "KEEP_FORMATION", _arrivalFacing, _intent] call FTCS_fnc_mvSquadAdvanceToPoint;
            true
        };
        default {
            systemChat format ["[MV ORDER] %1: no movement primitive for mode '%2'.", _grpId, _mode];
            diag_log format ["[FTCS][MV-ORDER] Refused %1 (mode %2).", _grpId, _mode];
            false
        };
    };
};

/*
    ================================================================================
    File: fn_mvSquadAdvanceToPoint.sqf
    Module: Movement
    Author: FTCS Team
    Description: SQUAD-scope movement primitive "ADVANCE_TO_POINT" (Movement
                 class). Dispatches every BOUND team of the squad to pre-computed
                 arrival points around a marked world position, replicating the
                 validated formation march pipeline:
                     1. Geometry: each bound team receives a ring/staggered
                        arrival point around the target, sized with its measured
                        footprint (leader->rearmost distance floored by men*3.5)
                        plus a tactical gap - the same spacing model as the
                        road/trail compact columns.
                     2. Registry first: each team writes its arrival point
                        ("mvTargetPos"), switches its movingMode to
                        "MOVING_TO_OBJECTIVE" and stamps its movementType to
                        "NORMAL_MOVE" BEFORE moving - every follow flow observes
                        the state change and yields.
                     3. Per-team march loop (fn_mvTeamMarchLoop, spawned): 1s
                        tick, group move + doFollow, constant pace (no
                        distance-based acceleration), single setFormDir align
                        on arrival - identical behaviour to road/trail marches.
                     4. IA discipline: the standard march profile applied through
                        the project's group functions (rule 15) - never raw
                        native commands scattered here.
                 DETACHED teams (teamAttachment != SQUAD_BOUND: emplaced MG,
                 deployed scouts) are SKIPPED entirely - the whole point of the
                 attachment field (see fn_movementBoundTeams).
                 Future primitives (bounding overwatch, assault, suppression)
                 build on this same skeleton, changing only the point generation
                 and sequencing.
    Params:
        0: GROUP  - Squad group issuing the movement (actor).
        1: ARRAY  - Target world position [x, y, z] (the marked/confirmed point).
        2: STRING - On-arrival behaviour: "KEEP_FORMATION" (re-anchor the slot at
                    the target and resume follow) or "HOLD" (detach + hold at
                    the arrival point) (default "KEEP_FORMATION").
        3: NUMBER - OPTIONAL arrival facing in degrees. Default -1 = face the
                    objective (approach axis, the marked-point behaviour).
                    Flank/fall-back orders pass the platoon axis of advance.
        4: STRING - OPTIONAL order intent (default "MOVE"):
                    "HOLD" / "DEFEND" -> ANCHOR mode: only the squad anchor marches,
                    to the point itself, and its teams follow it (the squad holds
                    as a formation, not on an assault contact line). DEFEND also
                    faces the marked point on arrival.
                    Anything else     -> contact-line arrival around the objective.
    Returns:
        NUMBER - Count of teams dispatched (0 when nothing was bound).
    Compatibility: Arma 3 (SQF) | Designed for Enforce Script (Arma 4) port.
    ================================================================================
*/

// ARGUMENT CONTRACT (Lesson 41/45): _squad stays UNTYPED on purpose. A typed
// slot (`grpNull`) makes SQF convert the group instead of rejecting a wrong
// value, so the argument is validated in the body with isEqualType. Same for
// _arrivalFacing: it is read as a NUMBER or replaced by the documented default.
params [
    ["_squad", grpNull],
    ["_targetPos", [0, 0, 0]],
    ["_arrivalBehaviour", "KEEP_FORMATION"],
    ["_arrivalFacing", -1],
    ["_intent", "MOVE"]
];

if (!(_squad isEqualType grpNull) || { isNull _squad } || { count _targetPos < 2 }) exitWith { 0 };
if (!(_arrivalFacing isEqualType 0)) then { _arrivalFacing = -1; };
if (!(_intent isEqualType "")) then { _intent = "MOVE"; };
_intent = toUpper _intent;

// HOLD / DEFEND are ANCHOR orders: the squad must END on the marked point, so the
// contact-line spread below (which parks every team 6 m short of the objective, the
// classic assault arrival) does not apply. Anchor orders march the ANCHOR to the
// point and let its bound teams keep their internal geometry around it.
private _isAnchorOrder = (_intent in ["HOLD", "DEFEND"]);

private _boundTeams = [_squad] call FTCS_fnc_movementBoundTeams;
// The ADDRESSED squad is always part of its own movement order, even when its
// own registry entry is not "SQUAD_BOUND" (a squad that was holding/anchored, or
// a unified support group): the order comes from the commander to THAT squad,
// so it must obey it. DETACHED teams other than the addressed one stay excluded
// (an emplaced MG or a deployed screen is deliberately not dragged along).
if (!isNull _squad && { !(_squad in _boundTeams) }) then { _boundTeams pushBack _squad; };

// ANCHOR ORDER FLAG - kept for API compatibility.
//
// Hold / Defend NO LONGER come through this primitive: they are a ROOT MOVE and are
// owned by fn_mvSquadHoldMove (only the anchor marches; the teams follow it and keep
// the formation). The flag is accepted and logged, and it keeps the legacy behaviour
// of dispatching every team, but the squad-scope orders that use it are now only the
// bound moves (ADVANCE / FLANK / FALL BACK) and the plain move-to-point.
if (_isAnchorOrder) then {
    diag_log format ["[FTCS][MV] NOTE: ADVANCE_TO_POINT called with intent %1 on %2 - anchor orders use fn_mvSquadHoldMove.",
        _intent, groupId _squad];
};

if (count _boundTeams == 0) exitWith {
    diag_log format ["[FTCS][MV] ADVANCE_TO_POINT: no bound teams for %1 - nothing dispatched.", groupId _squad];
    0
};

// Axis toward the target from the squad's current position (arrival ring is
// oriented so teams end up BEHIND/AROUND the objective relative to the approach)
private _squadLeader = leader _squad;
private _approachBearing = if (!isNull _squadLeader) then { (getPosATL _squadLeader) getDir _targetPos } else { 0 };

// Nominal team footprint helper (same model as trail/road compact columns):
// men * 3.5m + 3m tactical interval. The MEASURED leader->rearmost distance is
// deliberately NOT used here: it reflects the team's CURRENT dispersion, so a
// spread-out squad would inflate the depth and park later teams tens of meters
// behind the objective (observed live: only the first team arrived near the
// mark). Formation footprint scales with headcount, not with dispersion.
private _fnc_teamFootprint = {
    params ["_grp"];
    private _unitCount = count (units _grp) max 1;
    (_unitCount * 3.5) + 3.0
};

// Arrival geometry: a single CONTACT LINE of bound teams at fixed depth in front of
// the marked point, spread laterally along that line (+/-5m, +/-10m...). This is the
// "move up to the objective" arrival used by the bound moves and the plain
// move-to-point. HOLD / DEFEND do NOT come through here: they are a ROOT MOVE
// (fn_mvSquadHoldMove) where only the anchor marches and the teams keep the
// formation.
private _sortedTeams = _boundTeams;           // bound list already in march order
private _leftSide = true;
private _lateralStep = 0;                     // +5m per completed pair
private _dispatched = 0;

// Arrival facing: explicit platoon-axis facing (flank/fall-back) when supplied,
// otherwise the approach axis toward the objective (marked-point default).
private _effectiveFacing = if (_arrivalFacing >= 0) then { _arrivalFacing } else { _approachBearing };

{
    private _team = _x;
    private _footprint = [_team] call _fnc_teamFootprint; // documented model
    private _lateral = if (_leftSide) then { -1 } else { 1 };

    // Lateral distance: first pair 5m each side, then 10m, 15m... as pairs widen
    private _lateralDist = (5.0 + _lateralStep) * _lateral;

    // Advance the outward spread after completing each PAIR (both members placed)
    if (!_leftSide) then { _lateralStep = _lateralStep + 5.0; };
    _leftSide = !_leftSide;

    // Arrival point: 6m short of the objective (teams must NOT stand on the marked
    // point itself), spread purely laterally.
    private _depth = 6.0;
    private _behindPos = _targetPos getPos [_depth, (_approachBearing + 180) % 360];
    private _arrivalPos = _behindPos getPos [abs _lateralDist, if (_lateralDist < 0) then { (_approachBearing + 270) % 360 } else { (_approachBearing + 90) % 360 }];

    // 2. Registry-first state transition. movementType records the ACTIVE
    // tactical manoeuvre (NORMAL_MOVE for this primitive) so future movement
    // types (bounding overwatch, assault...) can gate/interrupt consistently;
    // fn_mvTeamMarchLoop restores it to NORMAL_MOVE-free state on completion.
    private _grpId = groupId _team;
    private _entry = FTCS_Groups_Registry_Table getOrDefault [_grpId, createHashMap];
    _entry set ["mvTargetPos", _arrivalPos];
    _entry set ["movingMode", "MOVING_TO_OBJECTIVE"];
    _entry set ["movementType", "NORMAL_MOVE"];
    FTCS_Groups_Registry_Table set [_grpId, _entry];

    // Objective bearing for the arrival alignment: an explicit facing always wins
    // (flank/fall-back keep the platoon axis); otherwise face the approach axis.
    private _arrivalBearing = _effectiveFacing;

    // 3. Per-team march loop (same skeleton as the formation follow loops).
    // The objective bearing is passed in (approach axis) so the arrival
    // alignment faces the objective regardless of where the team came from.
    // Lesson 19: the march primitive must WAKE the team (deployment leaves the
    // movement AI frozen, and `move` on a sleeping group is silently ignored).
    // The march loop only navigates; waking is the standardised call.
    [_team, (leader _team), false] call FTCS_fnc_groupAwakenForMarch;
    [_team, _arrivalPos, _arrivalBehaviour, _arrivalBearing] spawn FTCS_fnc_mvTeamMarchLoop;

    _dispatched = _dispatched + 1;
} forEach _sortedTeams;

diag_log format ["[FTCS][MV] ADVANCE_TO_POINT: %1 teams dispatched to %2 (%3, intent %4).", _dispatched, _targetPos, _arrivalBehaviour, _intent];
_dispatched

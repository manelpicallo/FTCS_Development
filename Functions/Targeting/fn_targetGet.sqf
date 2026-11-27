/*
    ================================================================================
    File: fn_targetGet.sqf
    Module: Targeting
    Author: FTCS Team
    Description: Reads the currently marked commander target with validation.
                 Returns the standard target tuple persisted by fn_targetMark,
                 optionally enforcing freshness (maxAge seconds): a stale target
                 warns the caller and is treated as absent (consumers can react
                 to staleness instead of silently using outdated coordinates).
    Params:
        0: BOOLEAN - Require the target to exist (default true; false = returns
                     [] instead of failing when there is no target).
        1: NUMBER  - Maximum age in seconds of the mark (0 = no expiry check).
    Returns:
        ARRAY - [isObject, targetType, objectRef, approachPos, impactPos,
                 distance, bearing, label, markTime] or [] when absent/stale.
    Compatibility: Arma 3 (SQF) | Designed for Enforce Script (Arma 4) port.
    ================================================================================
*/

params [["_requireTarget", true], ["_maxAge", 0]];
diag_log format ["[FTCS][TARGET-GET] Called (require %1).", _requireTarget];

private _tuple = missionNamespace getVariable ["FTCS_Commander_Target", []];
diag_log format ["[FTCS][TARGET-GET] tuple count=%1 type=%2", (if (_tuple isEqualType []) then { count _tuple } else { -1 }), typeName _tuple];
// The tuple is 9 fields (index 8 = mark time) since the timestamp was added to
// fn_targetMark. A LEGACY 8-field tuple (captured before that field existed, or
// stored by an older build and restored from a save) is still a valid target: it
// is normalised with a 0 timestamp and NO expiry check is applied to it, instead
// of being reported as "no target marked" (which silently disabled every
// squad order that consumed it - RPT 2026-11-27 18:44).
private _hasMarkTime = (count _tuple >= 9);
if (count _tuple < 8) exitWith {
    if (_requireTarget) then {
        systemChat "[TARGET] No target marked. Use 'Mark Target (aim & confirm)' first.";
    };
    []
};
if (!_hasMarkTime) then { _tuple pushBack 0; };

// Freshness check (tuple index 8 holds the mark timestamp). A legacy tuple has
// no timestamp (0): it cannot be proven stale, so it is accepted as-is.
if (_maxAge > 0 && { _hasMarkTime }) then {
    private _markTime = _tuple select 8;
    if ((time - _markTime) > _maxAge) exitWith {
        if (_requireTarget) then {
            systemChat format ["[TARGET] Marked target is stale (%1s old) - re-mark it.", round (time - _markTime)];
        };
        []
    };
};

_tuple

/*
    ================================================================================
    File: fn_groupSetAwareMode.sqf
    Module: Core / Groups
    Author: FTCS Team / Manel P.
    Description: Configures AI group combat awareness, behavior, and micro-AI features
                 (AUTOCOMBAT, TARGET, COVER, SUPPRESSION) and synchronizes the state
                 cleanly into FTCS_Groups_Registry_Table.
    Compatibility: Arma 3 (SQF) | Designed for Enforce Script (Arma 4)
    ================================================================================
*/

params [
    ["_group", grpNull],
    ["_mode", "AWARE"]
];

if (isNull _group) exitWith { false };

private _groupID = groupId _group;

switch (_mode) do {

    // STAY_CALM / STAY_READY are FLAGS-ONLY profiles: they toggle AI micro-behaviour
    // but do NOT change setBehaviour nor write "awareMode" (Lesson 50). They are
    // therefore NOT returned by FTCS_fnc_groupGetAwareMode - that getter reports the
    // last FULL profile applied by this setter.
    case "STAY_CALM": {
        {
            _x disableAI "TARGET";
            _x disableAI "AUTOCOMBAT";
        } forEach (units _group);
    };

    case "STAY_READY": {
        {
            _x disableAI "TARGET";
            _x enableAI "AUTOCOMBAT";
        } forEach (units _group);
    };

    case "CARELESS": {
        {
            _x disableAI "TARGET";
            _x disableAI "AUTOCOMBAT";
            _x enableAI "AUTOTARGET";
            _x enableAI "SUPPRESSION";
            _x enableAI "COVER";
        } forEach (units _group);

        [_group, "AUTO"] call FTCS_fnc_groupSetStance;
        _group setBehaviour "CARELESS";
        [_groupID, "awareMode", "CARELESS"] call FTCS_fnc_registrySet;
    };

    case "SAFE": {
        {
            _x disableAI "TARGET";
            _x disableAI "AUTOCOMBAT";
            _x enableAI "AUTOTARGET";
            _x enableAI "SUPPRESSION";
            _x enableAI "COVER";
        } forEach (units _group);

        [_group, "AUTO"] call FTCS_fnc_groupSetStance;
        _group setBehaviour "SAFE";
        [_groupID, "awareMode", "SAFE"] call FTCS_fnc_registrySet;
    };

    case "AWARE": {
        {
            _x disableAI "TARGET";
            _x disableAI "AUTOCOMBAT";
            _x enableAI "AUTOTARGET";
            _x enableAI "SUPPRESSION";
            _x enableAI "COVER";
        } forEach (units _group);

        _group setBehaviour "AWARE";
        [_groupID, "awareMode", "AWARE"] call FTCS_fnc_registrySet;
    };

    case "COMBAT": {
        {
            _x disableAI "TARGET";
            _x enableAI "AUTOTARGET";
            _x enableAI "SUPPRESSION";
            _x enableAI "COVER";
            _x enableAI "AUTOCOMBAT";
        } forEach (units _group);

        [_group, "AUTO"] call FTCS_fnc_groupSetStance;
        _group setBehaviourStrong "COMBAT";
        [_groupID, "awareMode", "COMBAT"] call FTCS_fnc_registrySet;
    };

    case "ROAD_MARCH": {
        // Disciplined road march profile: AWARE spacing preserved for formation
        // integrity, but COVER and AUTOTARGET disabled - neither seek-cover
        // detours nor threat-anticipation lead soldiers off the assigned lane.
        // Suppression remains active (react to real fire only).
        {
            _x disableAI "TARGET";
            _x disableAI "AUTOCOMBAT";
            _x disableAI "AUTOTARGET";
            _x disableAI "COVER";
            _x enableAI "SUPPRESSION";
        } forEach (units _group);

        _group setBehaviour "AWARE";
        [_groupID, "awareMode", "ROAD_MARCH"] call FTCS_fnc_registrySet;
    };

    case "STEALTH": {
        {
            _x disableAI "TARGET";
            _x disableAI "AUTOCOMBAT";
            _x enableAI "AUTOTARGET";
            _x enableAI "SUPPRESSION";
            _x enableAI "COVER";
        } forEach (units _group);

        [_group, "AUTO"] call FTCS_fnc_groupSetStance;
        _group setBehaviourStrong "STEALTH";
        [_groupID, "awareMode", "STEALTH"] call FTCS_fnc_registrySet;
    };

    case "ASSAULT_ADVANCE": {
        {
            _x disableAI "TARGET";
            _x disableAI "SUPPRESSION";
            _x disableAI "COVER";
            _x disableAI "AUTOCOMBAT";
        } forEach (units _group);

        _group setBehaviourStrong "AWARE";
        [_groupID, "awareMode", "ASSAULT_ADVANCE"] call FTCS_fnc_registrySet;
    };

    // RETREAT profiles (retired MPG_fnc_groupSetAdvanceMode). They existed as VALID
    // values of that table but never had a dedicated case here, so they fell into the
    // old silent default: the registry said "FAST_RETREAT" while the engine ran plain
    // AWARE. Now they are real profiles; the registry can no longer lie.
    case "FAST_RETREAT": {
        // Withdrawal under pressure: shoot back while manoeuvring, no heroics.
        {
            _x disableAI "TARGET";
            _x enableAI "AUTOTARGET";
            _x enableAI "AUTOCOMBAT";
            _x enableAI "SUPPRESSION";
            _x disableAI "COVER";
        } forEach (units _group);

        _group setBehaviour "AWARE";
        [_groupID, "awareMode", "FAST_RETREAT"] call FTCS_fnc_registrySet;
    };

    case "STEALTH_RETREAT": {
        // Same as STEALTH (no noise, no detours to cover) - the difference is speed,
        // ROE and stance, which belong to the CALLER, not to this axis.
        {
            _x disableAI "TARGET";
            _x disableAI "AUTOCOMBAT";
            _x enableAI "AUTOTARGET";
            _x enableAI "SUPPRESSION";
            _x enableAI "COVER";
        } forEach (units _group);

        _group setBehaviourStrong "STEALTH";
        [_groupID, "awareMode", "STEALTH_RETREAT"] call FTCS_fnc_registrySet;
    };

    case "SAME_MODE_ADVANCE": {
        // Explicit no-op: "do not touch the awareness profile, keep the one you carry".
        // It is a legitimate table value (inherited from the advance-mode table), so it
        // must NOT fall into the default, which would force AWARE and overwrite the
        // registry with a value the engine is not running.
    };

    default {
        // Unknown value: never poison the enum. Apply the safe profile, KEEP the last
        // known awareMode in the registry and shout in the RPT.
        _group setBehaviour "AWARE";
        diag_log format ["[FTCS][AWARE] *** UNKNOWN awareMode '%1' for group %2 - applied AWARE, registry unchanged", _mode, _groupID];
    };
};

true;
	
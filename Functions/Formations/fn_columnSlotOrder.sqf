/*
    ================================================================================
    File: fn_columnSlotOrder.sqf
    Module: Formations
    Author: FTCS Team
    Description: Returns THE canonical march-order slot list shared by ALL THREE
                 platoon march pipelines (cross-country column, trail column and
                 road column). Extracted from the duplicated private arrays in
                 fn_formationsRoadColumnSet and fn_trailColumnSet (PENDING-5).
    Params: None.
    Returns:
        ARRAY - The march order of macro slots along the column:
            9  HQ Escort / Command Element (RTO)   <- FIRST behind the leader
            0  Vanguard / 1st Squad
            4  Platoon Sergeant (Support Element)
            1 2nd Squad
            2 3rd Squad
            3 4th Squad / Mortars
            10 Platoon Guide                       <- rear of the column
            5  Rear Reserve
        (Slots 6, 7, 8 - forward scouts - are intentionally NOT in the list:
         they march 40m AHEAD of the leader and are excluded from the rear file.)
    Contract: any pipeline adding a new march order MUST call this function
        instead of re-declaring the list, so cross-country, trail and road keep
        placing the platoon HQ at the SAME slots (9/4/10) in every mode.
    Compatibility: Arma 3 (SQF | Designed for Enforce Script (Arma 4) port.
    ================================================================================
*/

[9, 0, 4, 1, 2, 3, 10, 5]

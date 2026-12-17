asm spectreV2

import StandardLibrary

export *

signature:

    domain AttackerAgent subsetof Agent
    domain VictimAgent   subsetof Agent

    enum domain AttackerPhases = {SETUP, POISON_BTB, TRIGGER_CALL, RELOAD_PROBE, TERMINATED}
    enum domain VictimPhases = {IDLE, SPECULATIVE_EXECUTION, RESOLVE_MISPREDICT}
    enum domain Outcomes = {SUCCESS, FAILURE}

    dynamic controlled attackerPhase: Agent -> AttackerPhases
    dynamic controlled victimPhase:   Agent -> VictimPhases

    dynamic monitored windowSufficient: Boolean

    dynamic controlled leaked:    Boolean
    dynamic controlled triggered: Boolean
    dynamic controlled done:      Boolean
    dynamic controlled trained:   Boolean

    static attacker: AttackerAgent
    static victim:   VictimAgent

definitions:

    // ===================== ATTACCANTE =====================
    rule r_Attacker =
        switch attackerPhase(self)

            case SETUP:
                attackerPhase(self) := POISON_BTB

            case POISON_BTB:
                par
                    choose $outcome in Outcomes with true do
                        if $outcome = SUCCESS then
                            trained := true
                        else
                            trained := false
                        endif

                    attackerPhase(self) := TRIGGER_CALL
                endpar

            case TRIGGER_CALL:
                par
                    attackerPhase(self) := RELOAD_PROBE
                    triggered := true
                    done := false
                endpar

            case RELOAD_PROBE:
                if done then
                    if leaked then
                        attackerPhase(self) := TERMINATED
                    else
                        attackerPhase(self) := SETUP
                    endif
                endif
        endswitch

    // ===================== VITTIMA =====================
    rule r_Victim =
        switch victimPhase(self)

            case IDLE:
                if triggered then
                    if trained then
                        par
                            done := false
                            victimPhase(self) := SPECULATIVE_EXECUTION
                        endpar
                    else
                        par
                            triggered := false
                            done := true
                        endpar
                    endif
                endif

            case SPECULATIVE_EXECUTION:
                if windowSufficient then
                    par
                        victimPhase(self) := RESOLVE_MISPREDICT
                        leaked := true
                    endpar
                else
                    victimPhase(self) := RESOLVE_MISPREDICT
                endif

            case RESOLVE_MISPREDICT:
                par
                    triggered := false
                    victimPhase(self) := IDLE
                    done := true
                endpar

        endswitch

    main rule r_Main =
        par
            program(attacker)
            program(victim)
        endpar

default init s0:
    function attackerPhase($a in Agent) = SETUP
    function victimPhase($a in Agent)   = IDLE

    function leaked    = false
    function triggered = false
    function done      = false
    function trained   = false

    agent AttackerAgent: r_Attacker[]
    agent VictimAgent:   r_Victim[]

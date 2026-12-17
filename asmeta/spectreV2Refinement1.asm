asm spectreV2Refinement1

import StandardLibrary

export *

signature:

    domain AttackerAgent subsetof Agent
    domain VictimAgent   subsetof Agent

    enum domain AttackerPhases = {SETUP, POISON_BTB, TRIGGER_CALL, RELOAD_PROBE, TERMINATED}
    enum domain VictimPhases   = {IDLE, SPECULATIVE_EXECUTION, RESOLVE_MISPREDICT}

    domain BranchSlot subsetof Integer

    dynamic controlled attackerPhase: Agent -> AttackerPhases
    dynamic controlled victimPhase:   Agent -> VictimPhases

    dynamic monitored windowSufficient: Boolean
    dynamic monitored interference:     Boolean

    dynamic controlled leaked:    Boolean
    dynamic controlled triggered: Boolean
    dynamic controlled done:      Boolean
    dynamic controlled trained:   Boolean

    dynamic controlled predictedTarget: BranchSlot -> Integer
    dynamic controlled poisonTarget:    Integer
    dynamic controlled trainCounter:    Integer
    dynamic controlled training_loops:  Integer
    dynamic controlled targetSlot:      BranchSlot

    static attacker: AttackerAgent
    static victim:   VictimAgent

definitions:

    domain BranchSlot = {0 : 1}

    // ===================== ATTACCANTE =====================
    rule r_Attacker_Refined =
        switch attackerPhase(self)

            case SETUP:
                par
                    trainCounter := 0
                    attackerPhase(self) := POISON_BTB
                endpar

            case POISON_BTB:
                if trainCounter < training_loops then
                    par
                        predictedTarget(targetSlot) := poisonTarget
                        trainCounter := trainCounter + 1
                    endpar
                else
                    par
                        trained := (predictedTarget(targetSlot) = poisonTarget) and not interference
                        attackerPhase(self) := TRIGGER_CALL
                    endpar
                endif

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

    function training_loops = 5
    function trainCounter   = 0
    function targetSlot     = 0
    function poisonTarget   = 1
    function predictedTarget($s in BranchSlot) = 0

    agent AttackerAgent: r_Attacker_Refined[]
    agent VictimAgent:   r_Victim[]

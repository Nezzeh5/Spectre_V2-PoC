asm spectreV2Refinement2

import StandardLibrary
import ./STDL/CTLLibrary

export *

signature:

    domain AttackerAgent subsetof Agent
    domain VictimAgent   subsetof Agent

    enum domain AttackerPhases = {SETUP, POISON_BTB, TRIGGER_CALL, RELOAD_PROBE, TERMINATED}
    enum domain VictimPhases   = {IDLE, SPECULATIVE_EXECUTION, RESOLVE_MISPREDICT}

    domain BranchSlot subsetof Integer
    domain CacheLine  subsetof Integer

    dynamic controlled attackerPhase: Agent -> AttackerPhases
    dynamic controlled victimPhase:   Agent -> VictimPhases

    dynamic monitored windowSufficient: Boolean
    dynamic monitored interference:     Boolean
    dynamic monitored measuredLatency:  Integer -> Integer

    dynamic controlled leaked:    Boolean
    dynamic controlled triggered: Boolean
    dynamic controlled done:      Boolean
    dynamic controlled trained:   Boolean

    dynamic controlled predictedTarget: BranchSlot -> Integer
    dynamic controlled poisonTarget:    Integer
    dynamic controlled trainCounter:    Integer
    dynamic controlled training_loops:  Integer
    dynamic controlled targetSlot:      BranchSlot

    dynamic controlled cacheState:     CacheLine -> Boolean
    dynamic controlled accessedLine:   CacheLine
    dynamic controlled probeIndex:     Integer
    dynamic controlled numLines:       Integer
    dynamic controlled cacheThreshold: Integer

    static attacker: AttackerAgent
    static victim:   VictimAgent

definitions:

    domain BranchSlot = {0 : 1}
    domain CacheLine  = {0 : 7}

    // ===================== VITTIMA =====================
    rule r_Victim_Refined =
        switch victimPhase(self)

            case IDLE:
                if triggered then
                    par
                        done := false
                        if trained then
                            victimPhase(self) := SPECULATIVE_EXECUTION
                        else
                            victimPhase(self) := RESOLVE_MISPREDICT
                        endif
                    endpar
                endif

            case SPECULATIVE_EXECUTION:
                if windowSufficient then
                    par
                        cacheState(accessedLine) := true
                        victimPhase(self) := RESOLVE_MISPREDICT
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

    // ===================== ATTACCANTE =====================
    rule r_Attacker_Refined2 =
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
                    forall $l in CacheLine do
                        cacheState($l) := false
                    attackerPhase(self) := RELOAD_PROBE
                    triggered := true
                    done := false
                    probeIndex := 0
                    leaked := false
                endpar

            case RELOAD_PROBE:
                if done then
                    if probeIndex < numLines then
                        par
                            if measuredLatency(probeIndex) < cacheThreshold then
                                leaked := true
                            endif
                            probeIndex := probeIndex + 1
                        endpar
                    else
                        if leaked then
                            attackerPhase(self) := TERMINATED
                        else
                            attackerPhase(self) := SETUP
                        endif
                    endif
                endif
        endswitch

    // la vittima speculativa implica che il poisoning sia riuscito (Safety)
    ctlspec ag(victimPhase(victim) = SPECULATIVE_EXECUTION implies trained)

    // raggiungibilita' (deve poter succedere)
    ctlspec ef(leaked)

    // l'attacco termina (Liveness, prima o poi succede)
    ctlspec af(attackerPhase(attacker) = TERMINATED)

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

    function numLines       = 8
    function accessedLine   = 3
    function cacheThreshold = 100
    function probeIndex     = 0
    function cacheState($l in CacheLine) = false

    agent AttackerAgent: r_Attacker_Refined2[]
    agent VictimAgent:   r_Victim_Refined[]

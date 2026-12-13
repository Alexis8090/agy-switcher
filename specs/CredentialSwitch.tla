----------------------- MODULE CredentialSwitch -----------------------
(***************************************************************************)
(* Formal TLA+ specification for AGY Switcher multi-target credential      *)
(* switch and atomic rollback protocol (Sources/AGYCore/ClientCredentials) *)
(***************************************************************************)

EXTENDS Naturals, Sequences, FiniteSets

CONSTANTS 
    Targets,        \* Set of targets: {KC, Desktop, CLI}
    KC,             \* The shared Keychain target
    Tokens,         \* Available credentials
    OldToken,       \* Starting credential
    NewToken,       \* Target credential to install
    Nil             \* Unreadable or unset

VARIABLES
    storage,        \* [Targets -> Tokens \cup {Nil}]
    pc,             \* "Init", "Read", "Writing", "Verifying", "RollingBack", "Done"
    previous,       \* [Targets -> Tokens \cup {Nil}]
    attempted,      \* Sequence of targets written
    currIdx,        \* Current step in write/rollback
    status,         \* "Pending", "Success", "RolledBack", "RecoveryFailed"
    interfered      \* Boolean: did a concurrent external process mutate storage?

vars == <<storage, pc, previous, attempted, currIdx, status, interfered>>

TargetSeq == <<KC, "Desktop", "CLI">>
TargetCount == Len(TargetSeq)

TypeOK ==
    /\ storage \in [Targets -> Tokens \cup {Nil}]
    /\ pc \in {"Init", "Read", "Writing", "Verifying", "RollingBack", "Done"}
    /\ previous \in [Targets -> Tokens \cup {Nil}]
    /\ attempted \in Seq(Targets)
    /\ currIdx \in 0..(TargetCount + 1)
    /\ status \in {"Pending", "Success", "RolledBack", "RecoveryFailed"}
    /\ interfered \in BOOLEAN

Init ==
    /\ storage = [t \in Targets |-> OldToken]
    /\ pc = "Read"
    /\ previous = [t \in Targets |-> Nil]
    /\ attempted = <<>>
    /\ currIdx = 1
    /\ status = "Pending"
    /\ interfered = FALSE

-----------------------------------------------------------------------------
(* Step 1: Read and snapshot existing values                             *)
-----------------------------------------------------------------------------
ReadSnapshot ==
    /\ pc = "Read"
    /\ previous' = storage
    /\ pc' = "Writing"
    /\ currIdx' = 1
    /\ UNCHANGED <<storage, attempted, status, interfered>>

-----------------------------------------------------------------------------
(* Step 2: Sequential write with CAS-like optimistic check               *)
-----------------------------------------------------------------------------
WriteTargetSuccess ==
    /\ pc = "Writing"
    /\ currIdx <= TargetCount
    /\ LET t == TargetSeq[currIdx] IN
       \* Keychain has no pre-check in code; non-keychain checks matches prior
       /\ (t = KC \/ storage[t] = previous[t])
       /\ storage' = [storage EXCEPT ![t] = NewToken]
       /\ attempted' = Append(attempted, t)
       /\ currIdx' = currIdx + 1
       /\ UNCHANGED <<pc, previous, status, interfered>>

WriteTargetConflict ==
    /\ pc = "Writing"
    /\ currIdx <= TargetCount
    /\ LET t == TargetSeq[currIdx] IN
       \* Pre-check fails due to concurrent external write
       /\ t /= KC
       /\ storage[t] /= previous[t]
       /\ pc' = "RollingBack"
       /\ currIdx' = Len(attempted)
       /\ UNCHANGED <<storage, previous, attempted, status, interfered>>

FinishWriting ==
    /\ pc = "Writing"
    /\ currIdx > TargetCount
    /\ pc' = "Verifying"
    /\ currIdx' = 1
    /\ UNCHANGED <<storage, previous, attempted, status, interfered>>

-----------------------------------------------------------------------------
(* Step 3: Verification phase                                            *)
-----------------------------------------------------------------------------
VerifyStep ==
    /\ pc = "Verifying"
    /\ IF \A t \in Targets \ {KC} : storage[t] = NewToken
       THEN /\ pc' = "Done"
            /\ status' = "Success"
            /\ UNCHANGED <<storage, previous, attempted, currIdx, interfered>>
       ELSE /\ pc' = "RollingBack"
            /\ currIdx' = Len(attempted)
            /\ UNCHANGED <<storage, previous, attempted, status, interfered>>

-----------------------------------------------------------------------------
(* Step 4: Reverse Rollback phase                                        *)
-----------------------------------------------------------------------------
RollbackNext ==
    /\ pc = "RollingBack"
    /\ currIdx > 0
    /\ LET t == attempted[currIdx]
           prior == previous[t]
       IN
       IF prior = Nil \/ storage[t] = prior
       THEN \* Nothing to restore or already restored
            /\ currIdx' = currIdx - 1
            /\ UNCHANGED <<storage, pc, previous, attempted, status, interfered>>
       ELSE IF storage[t] /= NewToken
            THEN \* External client modified it during switch; keep newer value
                 /\ status' = "RecoveryFailed"
                 /\ currIdx' = currIdx - 1
                 /\ UNCHANGED <<storage, pc, previous, attempted, interfered>>
            ELSE \* Restore prior value
                 /\ storage' = [storage EXCEPT ![t] = prior]
                 /\ currIdx' = currIdx - 1
                 /\ UNCHANGED <<pc, previous, attempted, status, interfered>>

RollbackDone ==
    /\ pc = "RollingBack"
    /\ currIdx = 0
    /\ pc' = "Done"
    /\ status' = IF status = "RecoveryFailed" THEN "RecoveryFailed" ELSE "RolledBack"
    /\ UNCHANGED <<storage, previous, attempted, currIdx, interfered>>

-----------------------------------------------------------------------------
(* Environment Action: Concurrent External Interference                  *)
-----------------------------------------------------------------------------
ExternalInterference(t) ==
    /\ pc \notin {"Done"}
    /\ ~interfered
    /\ storage' = [storage EXCEPT ![t] = "OtherToken"]
    /\ interfered' = TRUE
    /\ UNCHANGED <<pc, previous, attempted, currIdx, status>>

-----------------------------------------------------------------------------
(* Next-state relation                                                   *)
-----------------------------------------------------------------------------
Next ==
    \/ ReadSnapshot
    \/ WriteTargetSuccess
    \/ WriteTargetConflict
    \/ FinishWriting
    \/ VerifyStep
    \/ RollbackNext
    \/ RollbackDone
    \/ (\E t \in Targets : ExternalInterference(t))
    \/ (pc = "Done" /\ UNCHANGED vars)

Spec == Init /\ [][Next]_vars

-----------------------------------------------------------------------------
(* Safety and Consistency Invariants                                     *)
-----------------------------------------------------------------------------

\* Invariant 1: If terminated cleanly without external interference, all targets agree
ConsistentStateWhenNoInterference ==
    (pc = "Done" /\ ~interfered) =>
        \/ (\A t \in Targets : storage[t] = NewToken /\ status = "Success")
        \/ (\A t \in Targets : storage[t] = OldToken /\ status = "RolledBack")

\* Invariant 2: No partial switch claimed as Success
Soundness ==
    (pc = "Done" /\ status = "Success") => (\A t \in Targets : storage[t] = NewToken)

\* Invariant 3: If recovery failed, an external conflict must have occurred
RollbackAudit ==
    (pc = "Done" /\ status = "RecoveryFailed") => interfered

=============================================================================

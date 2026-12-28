val config : Config.t ref

open Import

(** The shared cache is a separate directory that contains historical build
    artifacts produced in different workspaces. To restore results from the
    shared cache, Dune copies or hardlinks them into the build directory. *)

(** A cache hit returns the restored targets and any coverage data collected
    by the action. A reproducibility check forces a miss. *)
val lookup
  :  can_go_in_shared_cache:bool
  -> rule_digest:Digest.t
  -> targets:Targets.Validated.t
  -> Action_result.t option Fiber.t

(** This function performs the following steps:

      - Check that action produced all expected targets;

      - Compute their digests;

      - Remove write permissions from the targets;

      - Store results in the shared cache if needed, keeping coverage in the
        rule metadata so it does not affect target digests. *)
val examine_targets_and_store
  :  can_go_in_shared_cache:bool
  -> loc:Loc.t
  -> rule_digest:Digest.t
  -> coverage:Action_result.coverage
  -> produced_targets:unit Targets.Produced.t
  -> Digest.t Targets.Produced.t Fiber.t

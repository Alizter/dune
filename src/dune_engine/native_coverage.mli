(** Binary line coverage from native processes in the current build. *)
open Import

(** Accumulate the processes of one action, independently of other actions. *)
type action

val create : unit -> action

(** Recognize coverage payloads before decoding ordinary action traces. *)
val collect : action option -> Path.t -> bool

val finish : action -> Dune_cache.Action_result.coverage

(** Describe the report action without executing the test aliases. *)
val preview : output:Path.Build.t -> Action.Full.t

(** Combine only the actions belonging to the selected test aliases. *)
val report
  :  Dune_cache.Action_result.coverage list
  -> output:Path.Build.t
  -> Action.Full.t Memo.t

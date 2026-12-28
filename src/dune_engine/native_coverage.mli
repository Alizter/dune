(** Binary line coverage from native processes in the current build. *)
open Import

val enabled : unit -> bool
val directory : unit -> Path.t option
val run : trace_root:Path.t -> (unit -> 'a) -> 'a

(** Accumulate the processes of one action, independently of other actions. *)
type action

val create : unit -> action

(** Recognize coverage payloads before decoding ordinary action traces. *)
val collect : action -> Path.t -> bool

val finish : action -> Dune_cache.Action_result.coverage

(** Include one action's output in the current invocation's report. *)
val merge : Dune_cache.Action_result.coverage -> unit

(** Only report the requested program for [dune exec]. *)
val reset : unit -> unit

(** Binary line coverage from native processes in the current build. *)
open Import

val enabled : unit -> bool
val directory : unit -> Path.t option
val run : trace_root:Path.t -> (unit -> 'a) -> 'a

(** Recognize coverage payloads before decoding ordinary action traces. *)
val collect : Path.t -> bool

(** Only report the requested program for [dune exec]. *)
val reset : unit -> unit

(** Actions executed by dune may produce trace events in a designated
    directory. These are collected by dune and inserted into its trace file. *)

open Import

type t

val root : unit -> Path.t
val add_to_env : t -> Env.t -> Env.t
val create : coverage:bool -> Dune_digest.t -> t

(** Collect trace events even on failure. A successful action also returns
    its own coverage, independent of any concurrent actions. *)
val run : t -> (unit -> 'a Fiber.t) -> ('a * Dune_cache.Action_result.coverage) Fiber.t

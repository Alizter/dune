open Import

(** Workspace-relative paths and packed line maps, sorted by path. Empty for
    ordinary actions. *)
type coverage = (string * string) list

type t =
  { produced_targets : Digest.t Targets.Produced.t
  ; coverage : coverage
  }

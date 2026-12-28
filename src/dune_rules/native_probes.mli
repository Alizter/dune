open Import

val flags
  :  ctx:Context.t
  -> Lib_mode.Cm_kind.t
  -> Command.Args.without_targets Command.Args.t

val instrument
  :  ctx:Context.t
  -> ocaml:Ocaml_toolchain.t
  -> obj:Path.Build.t option
  -> Action.Full.t
  -> Action.Full.t Action_builder.t

val gen_rules : ctx:Context_name.t -> dir:Path.Build.t -> unit Memo.t
val link_flags : Context.t -> Command.Args.any Command.Args.t

(** Declare a single pair of report targets for this subtree. *)
val report : ctx:Context_name.t -> dir:Path.Build.t -> Build_config.Gen_rules.t

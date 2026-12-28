open Import

val flags : Lib_mode.Cm_kind.t -> Command.Args.without_targets Command.Args.t

val instrument
  :  ctx:Context.t
  -> ocaml:Ocaml_toolchain.t
  -> obj:Path.Build.t option
  -> Action.Full.t
  -> Action.Full.t Action_builder.t

val link_flags : unit -> Command.Args.any Command.Args.t

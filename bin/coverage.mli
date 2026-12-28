open Import

val term : (Common.Builder.t * bool) Term.t
val reject_forwarding : bool -> unit
val run : bool -> (unit -> 'a) -> 'a

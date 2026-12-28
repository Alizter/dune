(** Write a standalone report from source paths and their mapped lines.
    Line numbers are one-based and [true] means the line was hit. *)
val render : (string * (int * bool) list) list -> string

open Import
open Fiber.O

include
  Dune_rpc.Client.Make
    (Private.Fiber)
    (struct
      include Csexp_rpc.Session

      let write t packets =
        write t packets
        >>| function
        | Ok () -> ()
        | Error `Closed ->
          (* [Dune_rpc.V1.Client.Make]'s [Chan.write] returns [unit fiber], so
             we cannot return [`Closed] without breaking the public V1 type.
             The session is already closed, so let the reader observe EOF and
             terminate pending requests with [Connection_dead] instead of
             raising here (which would terminate them with [`Exn]). *)
          ()
      ;;
    end)

module Connection = struct
  type t = Csexp_rpc.Session.t

  let connect_error (`Unix path as where) exn =
    let head = Pp.textf "failed to connect to RPC server %s" (Where.to_string where) in
    match exn with
    | Unix.Unix_error (Unix.ECONNREFUSED, _, _) ->
      User_error.make
        ~hints:
          [ Pp.textf "The RPC server listening on %s may have exited unexpectedly." path ]
        [ head; Pp.text "Connection refused." ]
    | Unix.Unix_error (error, syscall, arg) ->
      User_error.make
        [ head; Unix_error.Detailed.pp (Unix_error.Detailed.create error ~syscall ~arg) ]
    | User_error.E msg -> User_error.make [ head; Pp.text (User_message.to_string msg) ]
    | exn -> User_error.make [ head; Exn.pp exn ]
  ;;

  let of_fd fd =
    match Csexp_rpc.Session.of_fd fd with
    | fd -> fd
    | exception exn ->
      User_error.raise [ Pp.text "failed to use RPC file descriptor"; Exn.pp exn ]
  ;;

  let connect (`Unix path as where) =
    Csexp_rpc.Client.create path
    |> Csexp_rpc.Client.connect
    >>| function
    | Ok s -> Ok s
    | Error { Exn_with_backtrace.exn; backtrace = _ } -> Error (connect_error where exn)
  ;;
end

let client ?handler ~private_menu connection init ~f =
  connect_with_menu ?handler ~private_menu connection init ~f
;;

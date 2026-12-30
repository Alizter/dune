let () =
  match Dune_rpc.V1.Action_plugin.run_context () with
  | Under_dune { where = `Unix path; _ } -> print_endline path
  | _ -> failwith "Expected a Unix socket address"
;;

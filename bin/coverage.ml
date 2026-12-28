open Import

let term =
  let+ builder = Common.Builder.term
  and+ enabled =
    Arg.(
      value
      & flag
      & info
          [ "coverage" ]
          ~doc:
            (Some
               "Measure native OCaml line coverage on Linux x86-64. Write lcov.info in \
                the build directory (default: _build-coverage)."))
  in
  (if enabled then Common.Builder.for_coverage builder else builder), enabled
;;

let reject_forwarding enabled =
  if enabled
  then
    User_error.raise [ Pp.text "Cannot forward --coverage to a running Dune instance." ]
;;

let run enabled f =
  if enabled
  then Dune_engine.Native_coverage.run ~trace_root:(Dune_engine.Action_trace.root ()) f
  else f ()
;;

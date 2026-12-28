open Import

type line =
  | Unmapped
  | Missed
  | Hit

type t =
  { directory : Path.t
  ; mutable files : line array String.Map.t
  }

let active = ref None
let enabled () = Option.is_some !active
let directory () = Option.map !active ~f:(fun t -> t.directory)
let reset () = Option.iter !active ~f:(fun t -> t.files <- String.Map.empty)

(* Keep only locations that have a corresponding line in a workspace
   source. In particular the compiler can report generated paths. *)
let source t name =
  match String.Map.find t.files name with
  | Some lines -> Some lines
  | None ->
    if
      (not (Filename.is_relative name))
      || List.mem (String.split name ~on:'/') ".." ~equal:String.equal
    then None
    else (
      match Io.String_path.lines_of_file name with
      | Error _ -> None
      | Ok text ->
        let lines = Array.make (List.length text) Unmapped in
        t.files <- String.Map.set t.files name lines;
        Some lines)
;;

(* The linked table consists of SF:<path> headers and <line>,<hit>
   records. A hit in any process is enough to mark the source line. *)
let read t path =
  let invalid () =
    User_error.raise
      [ Pp.textf "Invalid native coverage data in %s" (Path.to_string path) ]
  in
  let current = ref None in
  Io.with_file_in_exn path ~f:(fun ic ->
    let rec loop () =
      match input_line ic with
      | exception End_of_file -> ()
      | row ->
        (match String.drop_prefix row ~prefix:"SF:" with
         | Some name -> current := source t name
         | None ->
           (match String.lsplit2 row ~on:',' with
            | Some (number, (("0" | "1") as bit)) ->
              (match Int.of_string number with
               | Some n when n > 0 ->
                 Option.iter !current ~f:(fun lines ->
                   if n <= Array.length lines && lines.(n - 1) <> Hit
                   then lines.(n - 1) <- (if bit = "1" then Hit else Missed))
               | _ -> invalid ())
            | _ -> invalid ()));
        loop ()
    in
    loop ())
;;

let collect path =
  match !active with
  | Some t
    when String.starts_with
           ~prefix:"dune-coverage-"
           (Path.basename path |> Filename.to_string) ->
    read t path;
    true
  | _ -> false
;;

let write t report =
  let files = String.Map.filter t.files ~f:(Array.exists ~f:(fun l -> l <> Unmapped)) in
  if String.Map.is_empty files
  then
    User_error.raise
      [ Pp.text
          "No native OCaml coverage collected. Run a target that executes workspace code."
      ];
  Io.with_file_out ~atomic:true report ~f:(fun oc ->
    String.Map.iteri files ~f:(fun path lines ->
      Printf.fprintf oc "SF:%s\n" path;
      Array.iteri lines ~f:(fun i line ->
        match line with
        | Unmapped -> ()
        | Hit | Missed ->
          Printf.fprintf oc "DA:%d,%d\n" (i + 1) (if line = Hit then 1 else 0));
      output_string oc "end_of_record\n"))
;;

let run ~trace_root f =
  let report = Path.build (Path.Build.relative Path.Build.root "lcov.info") in
  (match Fpath.unlink (Path.to_string report) with
   | Success | Does_not_exist -> ()
   | Is_a_directory | Error _ ->
     User_error.raise
       [ Pp.textf "Cannot remove previous report %s" (Path.to_string report) ]);
  let directory = Temp.temp_in_dir Dir ~dir:trace_root ~prefix:"coverage" ~suffix:"" in
  let t = { directory; files = String.Map.empty } in
  active := Some t;
  Exn.protect
    ~finally:(fun () ->
      active := None;
      Temp.destroy Dir directory)
    ~f:(fun () ->
      let result = f () in
      write t report;
      result)
;;

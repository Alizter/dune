open Import

(* Each line takes two bits: 00 unmapped, 01 missed, 11 hit. Both
   per-process and per-action results combine by bitwise union.

   Sparse blocks bound allocation even for very large debug line numbers.
   Each block starts with its byte offset in the line map, in little endian. *)
let header = 8
let block_bytes = 32
let block_size = header + block_bytes

type action = bytes Int.Map.t ref String.Map.t ref

type t =
  { directory : Path.t
  ; files : action
  }

let create () = ref String.Map.empty

let finish action =
  let files = !action in
  action := String.Map.empty;
  String.Map.to_list_map files ~f:(fun path blocks ->
    let data =
      Int.Map.to_list_map !blocks ~f:(fun _ block -> Bytes.unsafe_to_string block)
    in
    path, String.concat ~sep:"" data)
;;

let active = ref None
let enabled () = Option.is_some !active
let directory () = Option.map !active ~f:(fun t -> t.directory)
let reset () = Option.iter !active ~f:(fun t -> t.files := String.Map.empty)

let workspace_path name =
  Filename.is_relative name
  && not (List.mem (String.split name ~on:'/') ".." ~equal:String.equal)
;;

let action_source action name =
  match String.Map.find !action name with
  | Some blocks -> Some blocks
  | None ->
    if not (workspace_path name)
    then None
    else (
      let blocks = ref Int.Map.empty in
      action := String.Map.set !action name blocks;
      Some blocks)
;;

let add_byte lines i value =
  Bytes.set lines i (Char.chr (Char.code (Bytes.get lines i) lor value))
;;

let get_block blocks offset =
  match Int.Map.find !blocks offset with
  | Some block -> block
  | None ->
    let block = Bytes.make block_size '\000' in
    Bytes.set_int64_le block 0 (Int64.of_int offset);
    blocks := Int.Map.set !blocks offset block;
    block
;;

let record blocks i bits =
  let byte = i / 4 in
  let offset = byte - (byte mod block_bytes) in
  let block = get_block blocks offset in
  add_byte block (header + byte - offset) (bits lsl (2 * (i mod 4)))
;;

(* The linked table consists of SF:<path> headers and <line>,<hit>
   records. A hit in any process is enough to mark the source line. *)
let read action path =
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
         | Some name -> current := action_source action name
         | None ->
           (match String.lsplit2 row ~on:',' with
            | Some (number, (("0" | "1") as bit)) ->
              (match Int.of_string number with
               | Some n when n > 0 ->
                 Option.iter !current ~f:(fun blocks ->
                   record blocks (n - 1) (if bit = "1" then 3 else 1))
               | _ -> invalid ())
            | _ -> invalid ()));
        loop ()
    in
    loop ())
;;

let collect action path =
  match !active with
  | Some _
    when String.starts_with
           ~prefix:"dune-coverage-"
           (Path.basename path |> Filename.to_string) ->
    read action path;
    true
  | _ -> false
;;

let merge coverage =
  match coverage, !active with
  | [], _ | _, None -> ()
  | _, Some t ->
    List.iter coverage ~f:(fun (path, data) ->
      Option.iter (action_source t.files path) ~f:(fun blocks ->
        let invalid () =
          User_error.raise [ Pp.textf "Invalid cached coverage for %s" path ]
        in
        if String.length data mod block_size <> 0 then invalid ();
        for i = 0 to (String.length data / block_size) - 1 do
          let pos = i * block_size in
          let encoded = String.get_int64_le data pos in
          let offset = Int64.to_int encoded in
          if
            offset < 0
            || offset > max_int / 4
            || offset mod block_bytes <> 0
            || not (Int64.equal encoded (Int64.of_int offset))
          then invalid ();
          let block = get_block blocks offset in
          for j = header to block_size - 1 do
            add_byte block j (Char.code data.[pos + j])
          done
        done))
;;

(* The action can come from another workspace. Only the report depends
   on which sources are present here and how long they are. *)
let write_file oc path blocks =
  match Io.String_path.lines_of_file path with
  | Error _ -> false
  | Ok text ->
    let length = List.length text in
    let started = ref false in
    Int.Map.iteri !blocks ~f:(fun offset block ->
      let first = 4 * offset in
      for i = 0 to min (4 * block_bytes) (length - first) - 1 do
        let bits = Char.code (Bytes.get block (header + (i / 4))) lsr (2 * (i mod 4)) in
        if bits land 1 <> 0
        then (
          if not !started
          then (
            Printf.fprintf oc "SF:%s\n" path;
            started := true);
          Printf.fprintf oc "DA:%d,%d\n" (first + i + 1) ((bits lsr 1) land 1))
      done);
    if !started then output_string oc "end_of_record\n";
    !started
;;

let write t report =
  Io.with_file_out ~atomic:true report ~f:(fun oc ->
    let emitted = ref false in
    String.Map.iteri !(t.files) ~f:(fun path blocks ->
      if write_file oc path blocks then emitted := true);
    if not !emitted
    then
      User_error.raise
        [ Pp.text
            "No native OCaml coverage collected. Run a target that executes workspace \
             code."
        ])
;;

let run ~trace_root f =
  let report = Path.build (Path.Build.relative Path.Build.root "lcov.info") in
  (match Fpath.unlink (Path.to_string report) with
   | Success | Does_not_exist -> ()
   | Is_a_directory | Error _ ->
     User_error.raise
       [ Pp.textf "Cannot remove previous report %s" (Path.to_string report) ]);
  let directory = Temp.temp_in_dir Dir ~dir:trace_root ~prefix:"coverage" ~suffix:"" in
  let t = { directory; files = create () } in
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

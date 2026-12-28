open Import

(* Each line takes two bits: 00 unmapped, 01 missed, 11 hit. Both
   per-process and per-action results combine by bitwise union.

   Sparse blocks bound allocation even for very large debug line numbers.
   Each block starts with its byte offset in the line map, in little endian. *)
let header = 8
let block_bytes = 32
let block_size = header + block_bytes

type action = bytes Int.Map.t ref String.Map.t ref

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
  match action with
  | Some action
    when String.starts_with
           ~prefix:"dune-coverage-"
           (Path.basename path |> Filename.to_string) ->
    read action path;
    true
  | _ -> false
;;

let merge files coverage =
  List.iter coverage ~f:(fun (path, data) ->
    Option.iter (action_source files path) ~f:(fun blocks ->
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

(* Cached actions can originate in another checkout. Track local sources
   separately, including the absence of files described by generated code. *)
let mapped_lines (path, blocks) =
  let open Memo.O in
  let source =
    Path.Outside_build_dir.In_source_dir (Path.Source.relative Path.Source.root path)
  in
  let* exists = Fs_memo.file_exists source in
  if not exists
  then Memo.return None
  else
    let+ text = Fs_memo.file_contents source in
    let length = List.length (String.split_lines text) in
    let lines = ref [] in
    Int.Map.iteri !blocks ~f:(fun offset block ->
      let first = 4 * offset in
      for i = 0 to min (4 * block_bytes) (length - first) - 1 do
        let bits = Char.code (Bytes.get block (header + (i / 4))) lsr (2 * (i mod 4)) in
        if bits land 1 <> 0 then lines := (first + i + 1, bits land 2 <> 0) :: !lines
      done);
    match !lines with
    | [] -> None
    | lines -> Some (path, List.rev lines)
;;

let lcov files =
  let buf = Buffer.create 1024 in
  List.iter files ~f:(fun (path, lines) ->
    Printf.bprintf buf "SF:%s\n" path;
    List.iter lines ~f:(fun (line, hit) ->
      Printf.bprintf buf "DA:%d,%d\n" line (if hit then 1 else 0));
    Buffer.add_string buf "end_of_record\n");
  Buffer.contents buf
;;

module Report = Action_ext.Make (struct
    type ('path, 'target) t = 'target * (string * (int * bool) list) list

    let name = "native-coverage-report"
    let version = 1
    let is_useful_to_memoize = true
    let runs_process = false
    let can_run_in_action_runner = false
    let bimap (dir, lines) _ target = target dir, lines

    let encode (dir, lines) _ target : Sexp.t =
      match lines with
      | [] -> target dir
      | _ ->
        let repr = Repr.(list (pair string (list (pair int bool)))) in
        List [ target dir; Atom (Digest.to_string (Digest.repr repr lines)) ]
    ;;

    let action (dir, lines) ~ectx:_ ~eenv:_ =
      let write name data =
        Io.write_file_exn (Path.build (Path.Build.relative dir name)) data
      in
      Path.mkdir_p (Path.build dir);
      write "lcov.info" (lcov lines);
      write "index.html" (Native_coverage_html.render lines);
      Fiber.return ()
    ;;
  end)

let preview ~output = Action.Full.make (Report.action (output, []))

let report actions ~output =
  let open Memo.O in
  let files = create () in
  List.iter actions ~f:(merge files);
  let+ lines = Memo.List.filter_map (String.Map.to_list !files) ~f:mapped_lines in
  if List.is_empty lines
  then
    User_error.raise
      [ Pp.text "No native OCaml coverage collected from the selected tests." ];
  Action.Full.make (Report.action (output, lines))
;;

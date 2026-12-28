open Import

(* See [doc/dev/cache.md] for design and implementation notes. *)

module Store_result = struct
  type t =
    | Stored
    | Already_present
    | Error of exn
    | Will_not_store_due_to_non_determinism of Sexp.t

  let combine x y =
    match x, y with
    | Will_not_store_due_to_non_determinism details, _ ->
      Will_not_store_due_to_non_determinism details
    | _, Will_not_store_due_to_non_determinism details ->
      Will_not_store_due_to_non_determinism details
    | Error e, _ -> Error e
    | _, Error e -> Error e
    | Stored, _ -> Stored
    | _, Stored -> Stored
    | Already_present, Already_present -> Already_present
  ;;

  let empty = Already_present
end

module Restore_result = struct
  type 'data t =
    | Restored of 'data
    | Not_found_in_cache
    | Error of exn

  let bind t ~f =
    match t with
    | Restored data -> f data
    | (Not_found_in_cache | Error _) as res -> res
  ;;
end

let restore_file_content path : string Restore_result.t =
  match Io.read_file ~binary:true path with
  | Ok contents -> Restored contents
  | Error `Not_found -> Not_found_in_cache
  | Error `Is_a_dir -> Error (Failure "cache file is a directory")
  | Error (`Other e) -> Error e
;;

module Artifacts = struct
  module Metadata_entry = struct
    type t =
      { path : Path.Local.t
      ; digest : Digest.t option
      }

    let equal x y =
      Path.Local.equal x.path y.path && Option.equal Digest.equal x.digest y.digest
    ;;

    let digest_repr = Repr.view Repr.string ~to_:Digest.to_string

    let repr =
      Repr.record
        "cache-metadata-entry"
        [ Repr.field "path" Path.Local.repr ~get:(fun t -> t.path)
        ; Repr.field "digest" (Repr.option digest_repr) ~get:(fun t -> t.digest)
        ]
    ;;

    let digest_to_sexp = function
      | None -> Sexp.Atom "<dir>"
      | Some digest -> Sexp.Atom (Digest.to_string digest)
    ;;

    let to_sexp { path; digest } =
      Sexp.List [ Atom (Path.Local.to_string path); digest_to_sexp digest ]
    ;;

    let digest_of_sexp = function
      | "<dir>" -> Ok None
      | digest ->
        (match Digest.from_hex digest with
         | Some digest -> Ok (Some digest)
         | None ->
           Error
             (Failure
                (sprintf "Cannot parse file digest %S in cache metadata entry" digest)))
    ;;

    let path_of_sexp path =
      if not (Filename.is_relative path)
      then Error (Failure (sprintf "Cannot parse cache metadata path %S" path))
      else (
        match Path.Local.parse_string_result path with
        | Error `Outside_the_workspace ->
          Error (Failure (sprintf "Cannot parse cache metadata path %S" path))
        | Ok path when Path.Local.is_root path ->
          Error (Failure "Cannot parse empty cache metadata path")
        | Ok path -> Ok path)
    ;;

    let of_sexp = function
      | Sexp.List [ Atom path; Atom digest ] ->
        (match path_of_sexp path, digest_of_sexp digest with
         | Ok path, Ok digest -> Ok { path; digest }
         | (Error _ as e), _ | _, (Error _ as e) -> e)
      | _ -> Error (Failure "Cannot parse cache metadata entry")
    ;;
  end

  module Metadata_file = struct
    type t =
      { (* The entries are listed in the same order that they were provided when
           storing artifacts in the cache. We keep the order to avoid confusion
           even though sorting the entries is tempting. *)
        entries : Metadata_entry.t list
      ; coverage : Action_result.coverage
      }

    let repr =
      Repr.record
        "cache-metadata"
        [ Repr.field "files" (Repr.list Metadata_entry.repr) ~get:(fun t -> t.entries) ]
    ;;

    let to_sexp { entries; coverage } =
      let metadata =
        match coverage with
        | [] -> []
        | _ ->
          let files =
            List.map coverage ~f:(fun (path, lines) ->
              Sexp.List [ Atom path; Atom lines ])
          in
          [ Sexp.List (Atom "coverage" :: files) ]
      in
      Sexp.List
        [ List (Atom "metadata" :: metadata)
        ; List (Atom "files" :: List.map entries ~f:Metadata_entry.to_sexp)
        ]
    ;;

    let rec parse_coverage prev acc = function
      | [] -> Ok (List.rev acc)
      | Sexp.List [ Atom path; Atom lines ] :: rest when String.compare prev path = Lt ->
        let open Result.O in
        let* _ = Metadata_entry.path_of_sexp path in
        parse_coverage path ((path, lines) :: acc) rest
      | _ -> Error (Failure "Invalid coverage entry in cache metadata")
    ;;

    let rec parse_metadata coverage = function
      | [] -> Ok coverage
      | Sexp.List (Atom "coverage" :: (_ :: _ as files)) :: rest
        when List.is_empty coverage ->
        let open Result.O in
        let* coverage = parse_coverage "" [] files in
        parse_metadata coverage rest
      | (List (Atom "coverage" :: _) | Atom "coverage") :: _ ->
        Error (Failure "Invalid or duplicate coverage in cache metadata")
      | _ :: rest -> parse_metadata coverage rest
    ;;

    let of_sexp = function
      | Sexp.List [ List (Atom "metadata" :: metadata); List (Atom "files" :: entries) ]
        ->
        let open Result.O in
        let* coverage = parse_metadata [] metadata in
        let rec loop seen acc = function
          | [] -> Ok { entries = List.rev acc; coverage }
          | entry :: rest ->
            (match Metadata_entry.of_sexp entry with
             | Error _ as e -> e
             | Ok ({ path; _ } as entry) ->
               if Path.Local.Set.mem seen path
               then
                 Error
                   (Failure
                      (sprintf
                         "Duplicate path %S in cache metadata"
                         (Path.Local.to_string path)))
               else loop (Path.Local.Set.add seen path) (entry :: acc) rest)
        in
        loop Path.Local.Set.empty [] entries
      | _ -> Error (Failure "Cannot parse cache metadata")
    ;;

    let parse content =
      match Csexp.parse_string content with
      | Error (_offset, msg) -> Error (Failure msg)
      | Ok sexp -> of_sexp sexp
    ;;

    module Matches_existing_query = struct
      type t =
        | Match
        | Mismatch of Sexp.t
    end

    let matches_existing_entry t ~existing_content : Matches_existing_query.t =
      match parse existing_content with
      | Error _ -> Mismatch (Atom "Malformed value in cache")
      | Ok existing ->
        (match List.equal Metadata_entry.equal t.entries existing.entries with
         | true ->
           if
             List.equal
               (Tuple.T2.equal String.equal String.equal)
               t.coverage
               existing.coverage
           then Match
           else Mismatch (Atom "Coverage differs from the cached result")
         | false ->
           Mismatch
             (Sexp.record
                [ ( "in_cache"
                  , Sexp.List (List.map ~f:Metadata_entry.to_sexp existing.entries) )
                ; "computed", Sexp.List (List.map ~f:Metadata_entry.to_sexp t.entries)
                ]))
    ;;

    let load path : t Restore_result.t =
      restore_file_content path
      |> Restore_result.bind ~f:(fun content ->
        match parse content with
        | Ok content -> Restored content
        | Error e -> Error e)
    ;;

    let store metadata ~mode ~rule_digest : Store_result.t =
      let path_in_cache = Layout.metadata_path ~rule_or_action_digest:rule_digest in
      let content = Csexp.to_string (to_sexp metadata) in
      match Util.write_atomically ~mode ~content path_in_cache with
      | Ok -> Stored
      | Error e -> Error e
      | Already_present ->
        (match restore_file_content path_in_cache with
         | Not_found_in_cache ->
           (* This can actually happen, but we think it's an unlikely case. The
              [Already_present] branch should already be rarely visited (only if
              multiple build systems attempt to store the same entry), but also a
              trimmer must be running in parallel to delete this file. *)
           Error (Failure "Race in artifact metadata store")
         | Error e -> Error e
         | Restored existing_content ->
           if String.equal content existing_content
           then Already_present
           else (
             match matches_existing_entry metadata ~existing_content with
             | Mismatch details -> Will_not_store_due_to_non_determinism details
             | Match ->
               (* At this point we could in principle overwrite the existing metadata
                  file with the new [content] because it seems fresher. We choose not
                  to do that because in practice we end up here only due to racing. The
                  racing processes are not totally ordered, so neither content is
                  really fresher than the other. *)
               Already_present))
    ;;

    let restore ~rule_digest =
      Layout.metadata_path ~rule_or_action_digest:rule_digest |> load
    ;;
  end
end

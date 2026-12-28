open Import

let flags ~ctx cm_kind =
  match (cm_kind : Lib_mode.Cm_kind.t) with
  | Ocaml Cmx when Context_name.is_coverage (Context.name ctx) ->
    Command.Args.As [ "-g"; "-S" ]
  | _ -> Command.Args.empty
;;

(* Insert a single idempotent byte store at the first instruction of
   each nonempty OCaml debug location. The store preserves registers
   and flags. Each source line has one byte per compilation unit. *)
let rewrite file =
  let names = ref Int.Map.empty in
  let locations = ref String.Map.empty in
  let next = ref 0 in
  let pending = ref None in
  let label path line =
    let lines = Option.value (String.Map.find !locations path) ~default:Int.Map.empty in
    match Int.Map.find lines line with
    | Some id -> id
    | None ->
      incr next;
      locations := String.Map.set !locations path (Int.Map.set lines line !next);
      !next
  in
  let text = Io.lines_of_file_exn file in
  Io.with_file_out file ~f:(fun oc ->
    let put = output_string oc in
    List.iter text ~f:(fun s ->
      let token = String.trim s in
      if String.starts_with token ~prefix:".file"
      then (
        match Scanf.sscanf token ".file %d %S" (fun n name -> n, name) with
        | Ok (n, name) -> names := Int.Map.set !names n name
        | Error () -> ())
      else if
        String.starts_with token ~prefix:".loc "
        || String.starts_with token ~prefix:".loc\t"
      then
        pending
        := match Scanf.sscanf token ".loc %d %d" (fun n line -> n, line) with
           | Error () ->
             User_error.raise [ Pp.textf "Unsupported debug location: %s" token ]
           | Ok (n, line) ->
             (match Int.Map.find !names n with
              | Some name
                when line > 0
                     && (String.ends_with name ~suffix:".ml"
                         || String.ends_with name ~suffix:".mll") -> Some (name, line)
              | _ -> None)
      else if
        List.exists
          [ ".cfi_endproc"; ".data"; ".section"; ".text"; ".size" ]
          ~f:(fun prefix -> String.starts_with token ~prefix)
      then pending := None
      else if
        token <> ""
        && (match token.[0] with
            | 'a' .. 'z' | 'A' .. 'Z' -> true
            | _ -> false)
        && not (String.ends_with token ~suffix:":")
      then (
        Option.iter !pending ~f:(fun (name, line) ->
          Printf.fprintf oc "\tmovb $49, .Ldune_cov%d(%%rip)\n" (label name line));
        pending := None);
      put s;
      put "\n");
    put "\t.section dune_coverage,\"aw\",@progbits\n";
    String.Map.iteri !locations ~f:(fun name lines ->
      if
        String.exists name ~f:(function
          | '\n' | '\r' -> true
          | _ -> false)
      then User_error.raise [ Pp.text "Coverage requires single-line source paths." ];
      put "\t.byte 83,70,58";
      String.iter name ~f:(fun c -> Printf.fprintf oc ",%d" (Char.code c));
      put ",10\n";
      Int.Map.iteri lines ~f:(fun line id ->
        Printf.fprintf oc "\t.ascii \"%d,\"\n.Ldune_cov%d: .byte 48,10\n" line id)))
;;

module Assemble = Action_ext.Make (struct
    type ('path, 'target) t = 'path * string list * 'target

    let name = "native-coverage"
    let version = 1
    let bimap (prog, args, obj) f g = f prog, args, g obj
    let is_useful_to_memoize = true
    let runs_process = true
    let can_run_in_action_runner = false

    let encode (prog, args, obj) path target : Sexp.t =
      List [ path prog; List (List.map args ~f:(fun s -> Sexp.Atom s)); target obj ]
    ;;

    let action (prog, args, obj) ~(ectx : Action.context) ~(eenv : Action.env) =
      let obj = Path.build obj in
      let asm = Path.set_extension obj ~ext:(Filename.Extension.of_string_exn ".s") in
      let arg p = Path.reach p ~from:eenv.working_dir in
      Fiber.finalize_now
        (fun () ->
           rewrite asm;
           Process.run
             Strict
             prog
             (args @ [ "-o"; arg obj; arg asm ])
             ~display:!Clflags.display
             ~metadata:ectx.metadata
             ~stdout_to:eenv.stdout_to
             ~stderr_to:eenv.stderr_to
             ~stdin_from:eenv.stdin_from
             ~dir:eenv.working_dir
             ~env:eenv.env
             ?sandbox:ectx.sandbox)
        ~finally:(fun () -> Fpath.unlink_no_err (Path.to_string asm))
    ;;
  end)

let instrument ~ctx ~(ocaml : Ocaml_toolchain.t) ~obj action =
  match obj with
  | Some obj when Context_name.is_coverage (Context.name ctx) ->
    let config = ocaml.ocaml_config in
    let { Ocaml_config.Prog_and_args.prog; args } = Ocaml_config.asm config in
    let base = Filename.basename prog in
    if
      Ocaml_config.system config <> "linux"
      || Ocaml_config.architecture config <> "amd64"
      || (base <> "as" && not (String.ends_with base ~suffix:"-as"))
    then User_error.raise [ Pp.text "Native coverage requires Linux x86-64 and GNU as." ];
    let open Action_builder.O in
    let* prog =
      match Filename.analyze_program_name prog with
      | Absolute ->
        Action_builder.return (Some (Path.of_filename_relative_to_initial_cwd prog))
      | In_path ->
        Action_builder.of_memo (Context.which ctx (Filename.of_string_exn prog))
      | Relative_to_current_dir ->
        Action_builder.return
          (Some (Path.relative (Path.build (Context.build_dir ctx)) prog))
    in
    let prog =
      match prog with
      | Some p -> p
      | None -> User_error.raise [ Pp.text "Cannot find as for native coverage." ]
    in
    let+ () = Action_builder.path prog in
    Action.Full.map action ~f:(fun compile ->
      Action.progn
        [ compile
        ; Action.chdir (Context.build_dir ctx) (Assemble.action (prog, args, obj))
        ])
  | _ -> Action_builder.return action
;;

(* Only the coverage section is remapped. Page alignment at both ends
   keeps adjacent data and the OCaml runtime outside the mapping. *)
let layout =
  {|
SECTIONS {
  .dune_coverage ALIGN(4096) : {
    __dune_cov_start = .;
    KEEP(*(dune_coverage))
    __dune_cov_stop = .;
    . = ALIGN(4096);
  }
}
INSERT AFTER .data;
|}
;;

let runtime =
  {|
#define _GNU_SOURCE
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

extern char __dune_cov_start[], __dune_cov_stop[];

static void coverage_error(void) {
  perror("Dune native coverage");
  _exit(125);
}

/* Only coverage actions have a session directory between .action-trace
   and the action digest. Check the immediate parent, even in nested builds. */
static int coverage_action(const char *dir) {
  static const char prefix[] = "/.action-trace/coverage_";
  const char *session = dir;
  while ((session = strstr(session, prefix))) {
    session += sizeof(prefix) - 1;
    const char *slash = strchr(session, '/');
    if (slash && slash > session && slash[1] && !strchr(slash + 1, '/'))
      return 1;
  }
  return 0;
}

__attribute__((constructor)) static void dune_coverage_start(void) {
  int saved = errno;
  const char *dir = getenv("DUNE_ACTION_TRACE_DIR");
  size_t len = (uintptr_t)__dune_cov_stop - (uintptr_t)__dune_cov_start;
  if (!dir || !len || !coverage_action(dir)) return;
  if (mkdir(dir, 0700) && errno != EEXIST) coverage_error();
  char *name;
  if (asprintf(&name, "%s/dune-coverage-XXXXXX", dir) < 0)
    coverage_error();
  int fd = mkstemp(name);
  if (fd < 0) coverage_error();
  free(name);
  size_t pos = 0;
  while (pos < len) {
    ssize_t n = write(fd, __dune_cov_start + pos, len - pos);
    if (n < 0 && errno == EINTR) continue;
    if (n <= 0) coverage_error();
    pos += n;
  }
  if (mmap(__dune_cov_start, len, PROT_READ | PROT_WRITE,
           MAP_SHARED | MAP_FIXED, fd, 0) == MAP_FAILED)
    coverage_error();
  close(fd);
  errno = saved;
}
|}
;;

let runtime_file dir = Path.Build.relative dir "native-coverage.c"
let script_file dir = Path.Build.relative dir "native-coverage.ld"

(* Share tracked link inputs across all executables in a context. *)
let gen_rules ~ctx ~dir =
  if not (Context_name.is_coverage ctx)
  then Memo.return ()
  else
    Memo.parallel_iter
      [ runtime_file dir, runtime; script_file dir, layout ]
      ~f:(fun (path, contents) ->
        let { Action_builder.With_targets.build; targets } =
          Action_builder.write_file path contents
        in
        Rules.Produce.rule (Rule.make ~targets build))
;;

let link_flags ctx =
  let dir =
    Path.Build.relative_fname (Context.build_dir ctx) Filename.dune_dir_basename
  in
  let stub = Path.build (runtime_file dir) in
  let script = Path.build (script_file dir) in
  Command.Args.S
    [ A "-ccopt"; Dep stub; A "-ccopt"; Concat ("", [ A "-Wl,-T,"; Dep script ]) ]
;;

let report ~ctx ~dir =
  let source_dir = Path.Build.drop_build_context_exn (Path.Build.parent_exn dir) in
  let test_dir =
    Path.Build.append_source
      (Context_name.build_dir (Context_name.coverage ctx))
      source_dir
  in
  let output = Path.Build.relative dir "coverage" in
  let build =
    let open Action_builder.O in
    let* facts =
      Alias_rec.dep_on_alias_rec Alias0.runtest test_dir
      |> Action_builder.ignore
      |> Action_builder.facts
    in
    match facts with
    | None -> Action_builder.return (Dune_engine.Native_coverage.preview ~output)
    | Some facts ->
      let aliases =
        Dep.Map.to_list_filter_map facts ~f:(fun dep _ ->
          match dep with
          | Alias alias -> Some alias
          | _ -> None)
      in
      Action_builder.of_memo
        (let open Memo.O in
         let* actions = Memo.parallel_map aliases ~f:Build_system.alias_coverage in
         Dune_engine.Native_coverage.report (List.concat actions) ~output)
  in
  let targets =
    Targets.create ~files:Path.Build.Set.empty ~dirs:(Path.Build.Set.singleton output)
  in
  let rules =
    Rules.collect_unit (fun () ->
      let open Memo.O in
      let* () = Rules.Produce.rule (Rule.make ~targets build) in
      Rules.Produce.Alias.add_deps
        (Alias.make ~dir Alias0.coverage)
        (Action_builder.path (Path.build output)))
  in
  Build_config.Gen_rules.make
    ~directory_targets:(Path.Build.Map.singleton output Loc.none)
    rules
;;

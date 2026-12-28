open Import

let write_path oc path =
  String.iter path ~f:(function
    | '&' -> Buffer.add_string oc "&amp;"
    | '<' -> Buffer.add_string oc "&lt;"
    | '>' -> Buffer.add_string oc "&gt;"
    | '"' -> Buffer.add_string oc "&quot;"
    | '\'' -> Buffer.add_string oc "&#39;"
    | c -> Buffer.add_char oc c)
;;

let write_count oc (hits, total) =
  Printf.bprintf oc "%d/%d %s" hits total (if total = 1 then "line" else "lines");
  if total > 0
  then Printf.bprintf oc " (%.1f%%)" (100. *. float_of_int hits /. float_of_int total)
;;

let render files =
  let oc = Buffer.create 1024 in
  let total, files =
    List.fold_map files ~init:(0, 0) ~f:(fun (all_hits, all_lines) (path, lines) ->
      let hits =
        List.fold_left lines ~init:0 ~f:(fun count (_, hit) ->
          if hit then count + 1 else count)
      in
      let mapped = List.length lines in
      (all_hits + hits, all_lines + mapped), (path, lines, hits, mapped))
  in
  Buffer.add_string
    oc
    {|<!doctype html>
<html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Dune line coverage</title>
<style>
body{max-width:64rem;margin:2rem auto;padding:0 1rem;color:#17253b;
  font:1rem/1.6 system-ui,sans-serif;font-variant-numeric:tabular-nums}
h1{margin:0;font-size:1.5rem}
details{border-top:1px solid #d5dde5}
summary{padding:.6rem 0;cursor:pointer;overflow-wrap:anywhere}
summary:hover{background:#f0f5fb}
code{white-space:pre-wrap}
span{float:right;margin-left:1rem}
p{padding:.5rem 1rem;margin:0 0 .8rem}
.miss{background:#fff0eb;color:#972f12}
.hit{background:#e5f8f0;color:#126048}
</style>
<body><h1>Dune line coverage</h1>
<p>|};
  write_count oc total;
  Buffer.add_string oc "</p>\n";
  List.iter files ~f:(fun (path, lines, hits, mapped) ->
    Buffer.add_string oc "<details><summary><span>";
    write_count oc (hits, mapped);
    Buffer.add_string oc "</span><code>";
    write_path oc path;
    Buffer.add_string oc "</code></summary>\n";
    let write_lines ~hit =
      Buffer.add_string
        oc
        (if hit then "<p class=hit>Covered lines" else "<p class=miss>Missed lines");
      List.iter lines ~f:(fun (line, covered) ->
        if Bool.equal hit covered then Printf.bprintf oc " %d" line);
      Buffer.add_string oc "</p>\n"
    in
    if hits < mapped then write_lines ~hit:false;
    if hits > 0 then write_lines ~hit:true;
    Buffer.add_string oc "</details>\n");
  Buffer.add_string oc "</body></html>\n";
  Buffer.contents oc
;;

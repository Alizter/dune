#!/usr/bin/env python3
"""Build an offline line coverage browser from path, line, sites, hit_sites TSV."""

import argparse
import base64
import csv
import html
import json
from collections import defaultdict
from pathlib import Path
from string import Template


def load(root, tsv):
    rows = defaultdict(dict)
    with tsv.open(encoding="utf-8") as f:
        for i, row in enumerate(f, 1):
            try:
                path, line, sites, hits = row.rstrip("\n").split("\t")
                line, sites, hits = int(line), int(sites), int(hits)
                if not path or line < 1 or sites < 1 or not 0 <= hits <= sites:
                    raise ValueError
            except ValueError:
                raise SystemExit(f"{tsv}:{i}: invalid coverage row") from None
            file = rows[str(Path(path))]
            a, b = file.get(line, (0, 0))
            file[line] = (a + sites, b + hits)

    files, missing, skipped, skipped_sites = [], 0, 0, 0
    for path, entries in sorted(rows.items()):
        try:
            src = (root / path).resolve(strict=True)
            if not src.is_relative_to(root) or not src.is_file():
                raise ValueError
            lines = src.read_text(encoding="utf-8", errors="replace").split(
                "\n"
            )
            if lines[-1] == "":
                lines.pop()
        except (OSError, ValueError, RuntimeError):
            lines = []
            missing += 1
        points = []
        for line, (sites, hits) in sorted(entries.items()):
            if line > len(lines):
                skipped += 1
                skipped_sites += sites
            else:
                points.append([line, sites, hits])
        if points:
            files.append([path, lines, points])
    excluded = ""
    if skipped:
        excluded = (
            f"Excluded unmapped lines ({skipped:,}) and their sites ({skipped_sites:,}) "
            f"due to missing files ({missing:,}) or invalid source line numbers."
        )
    return files, excluded


def test_index(path, files):
    data = json.loads(path.read_text(encoding="utf-8"))
    names, sets, lines = data["names"], data["sets"], data["lines"]
    if not all(isinstance(n, str) for n in names) or len(names) != len(
        set(names)
    ):
        raise SystemExit(f"{path}: expected distinct test names")
    counts = []
    for i, mask in enumerate(sets):
        bits = int.from_bytes(base64.b64decode(mask, validate=True), "little")
        if bits.bit_length() > len(names):
            raise SystemExit(f"{path}: mask {i} references an unknown test")
        counts.append((bits).bit_count())
    mismatches = 0
    for name, _, points in files:
        ids = lines.get(name, {})
        for line, _, hit in points:
            i = ids.get(str(line))
            if i is not None and (type(i) is not int or not 0 <= i < len(sets)):
                raise SystemExit(
                    f"{path}: invalid mask index for {name}:{line}"
                )
            mismatches += bool(hit) != (i is not None and counts[i] > 0)
    data["counts"] = counts
    return data, mismatches


def audit_panel(path, names):
    with path.open(encoding="utf-8") as f:
        items = list(csv.DictReader(f, delimiter="\t"))
    groups = defaultdict(list)
    for item in items:
        groups[item["job"]].append(item)
    if set(names) != {r["test"] for r in items if r["coverage"] == "included"}:
        raise ValueError("test membership differs from audit")

    def table(headers, rows):
        return (
            '<div class="sheet"><table><thead><tr>'
            + "".join("<th>" + html.escape(h) + "</th>" for h in headers)
            + "</tr></thead><tbody>"
            + "".join(
                "<tr>"
                + "".join(
                    "<td>" + html.escape(str(val)) + "</td>" for val in row
                )
                + "</tr>"
                for row in rows
            )
            + "</tbody></table></div>"
        )

    totals = []
    gaps = []
    for job in sorted(groups, key=lambda j: (j == "extra", -len(groups[j]), j)):
        group = groups[job]
        totals.append(
            [
                job,
                len(group) if job != "extra" else "–",
                sum(
                    r["control"] not in ("absent", "not started")
                    and r["measured"] not in ("absent", "not started")
                    for r in group
                ),
                sum(r["control"] == "pass" for r in group),
                sum(r["measured"] == "pass" for r in group),
                sum(
                    r["control"] == r["measured"] == "pass"
                    and r["identical_output"] == "yes"
                    for r in group
                ),
                sum(r["coverage"] == "included" for r in group),
            ]
        )
        for row in group:
            if row["coverage"] != "included":
                gaps.append(
                    [
                        row["test"],
                        row["control"],
                        row["measured"],
                        row["identical_output"],
                        row["coverage"],
                    ]
                )
    return (
        '<details class="audit"><summary>Test results by shard and reasons for exclusions</summary>'
        "<p>Only reference cases that passed in both runs with identical command output and exit codes and an attributed Dune invocation contribute hits. "
        "The comparison uses Dune’s sanitized transcripts. A test can pass without calling Dune.</p>"
        + table(
            [
                "Shard",
                "Reference",
                "Ran in both",
                "Control pass",
                "Measured pass",
                "Matched pass",
                "Included",
            ],
            totals,
        )
        + "<details><summary>Inspect "
        + str(len(gaps))
        + " excluded or missing cases</summary>"
        "<p>A diff means the expected transcript did not match. Incomplete cases have no finished result. "
        "An action error means the runner failed after producing a transcript. The dash denotes unavailable comparisons.</p>"
        + table(["Case", "Control", "Measured", "Same output", "Reason"], gaps)
        + "</details></details>"
    )


PAGE = Template(r"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>$title</title>
<style>
*{box-sizing:border-box}
:root{--ink:#192e33;--soft:#54666d;--edge:#dce2e2;--full:#137960;--part:#a65b03;--miss:#b34232;--link:#145b83}
body{margin:0;background:#f7f8f7;color:var(--ink);font:15px/1.5 system-ui,sans-serif;font-variant-numeric:tabular-nums}
main{max-width:1260px;margin:auto;padding:36px 4% 64px}
h1,h2,p{margin:0}
h1{font-size:clamp(24px,4vw,34px);letter-spacing:-.035em;line-height:1.18}
h2{font-size:17px;overflow-wrap:anywhere}
.kicker{font-weight:700;color:var(--full);font-size:11px;letter-spacing:.14em;margin-bottom:10px}
.scope{color:#455a62;margin-top:12px;white-space:pre-wrap;overflow-wrap:anywhere}
#summary{display:grid;grid-template-columns:1.45fr repeat(3,1fr);gap:14px;margin:26px 0 14px}
#summary div{border-left:3px solid var(--edge);padding-left:14px}
#summary div:first-child{border-color:var(--ink)}
#summary div:nth-child(2){border-color:var(--full)}
#summary div:nth-child(3){border-color:var(--part)}
#summary div:last-child{border-color:var(--miss)}
strong{display:block;line-height:1.25;font-size:clamp(23px,3.5vw,32px);letter-spacing:-.025em}
small,.muted{font-size:13px;color:var(--soft)}
.explain{max-width:90ch;margin:16px 0 26px}
#excluded{color:var(--part);font-weight:600}
button,input{font:inherit;color:inherit;border-radius:7px;border:1px solid #bdcbcc;background:white;padding:7px 12px}
button,a,summary{cursor:pointer}
.audit{margin:0 0 20px;background:#fff;border:1px solid var(--edge);border-radius:9px;padding:11px 14px}
.audit summary{font-size:14px;font-weight:600;color:var(--link)}
.audit .sheet{max-height:420px}
.audit th{position:sticky;top:0}
.audit th:first-child,.audit td:first-child{width:auto}
.audit details td:first-child{white-space:normal;min-width:300px;font:13px/1.5 ui-monospace,monospace}
.audit p{font-size:14px;max-width:95ch;margin:12px 0}
.audit details{margin:12px 0 3px}
.audit td:nth-child(2){min-width:auto}
button:disabled{opacity:.45;cursor:default}
button:hover:enabled,a:hover{color:#0b5983;background:#edf4f6}
a{color:var(--link);text-decoration:none}
a:hover{text-decoration:underline}
button:focus-visible,a:focus-visible,input:focus-visible{outline:3px solid #1c719f;outline-offset:1px}
.tools{display:flex;align-items:center;flex-wrap:wrap;gap:10px;margin-bottom:12px}
.switch{display:flex}
.switch button:first-child{border-radius:7px 0 0 7px}
.switch button:last-child{border-radius:0 7px 7px 0;border-left:0}
button[aria-pressed=true]{color:white;background:var(--ink)}
#search{width:min(340px,100%);margin-left:auto}
.sheet{background:white;border:1px solid var(--edge);border-radius:10px;overflow:auto}
table{border-collapse:collapse;text-align:right;width:100%;white-space:nowrap;font-size:14px}
td,th{padding:9px 14px;border-bottom:1px solid #e7ecec}
th{color:var(--soft);background:#eff3f3;font-size:13px}
th button{padding:0;background:none;border:0;font-weight:600}
tr:last-child td{border-bottom:0}
tr:hover td{background:#f7fafb}
th:first-child,td:first-child{text-align:left;width:44%;white-space:normal;overflow-wrap:anywhere;min-width:200px}
td:first-child a{font:13px/1.55 ui-monospace,monospace}
td:nth-child(2){min-width:155px}
.bar{display:inline-flex;vertical-align:middle;height:8px;width:clamp(65px,8vw,125px);margin-left:12px;border-radius:3px;overflow:hidden;background:#d8dedf}
.bar i:first-child{background:#30937a}
.bar i:nth-child(2){background:#eba341}
.bar i:last-child{background:#d76d60}
.missed{color:var(--miss)}
.partial{color:var(--part)}
#drill{margin-bottom:14px}
#drill button{margin-right:12px}
#source .tools{position:sticky;top:0;background:#f7f8f7;padding:10px 0;border-bottom:1px solid var(--edge);z-index:2}
#detail{flex:1 1 300px;min-width:0}
#code{font:13px/1.65 ui-monospace,SFMono-Regular,Consolas,monospace;tab-size:4}
#listing{min-width:100%;width:max-content}
.line{display:flex;white-space:pre;border-left:4px solid transparent;scroll-margin-top:25vh}
.line a,.line span{display:inline-block;text-align:right;font-size:12px;padding-right:12px;color:#60767e;width:65px;user-select:none}
.line span{width:88px;margin-right:14px;border-right:1px solid #d6dfe0}
.indexed .line span:first-of-type{margin-right:0}
.line span.tests{width:65px;padding:0;text-align:center}
.tests button{width:100%;padding:0;border:0;color:var(--link);text-decoration:underline;text-underline-offset:2px;background:none}
.tests button:hover{background:#d6e8ec}
.tests button:focus-visible{outline-offset:-2px}
#lookup{width:min(800px,95vw);max-height:85vh;border:none;border-radius:12px;color:inherit;padding:20px}
#lookup[open]{display:flex;flex-direction:column;gap:12px}
#lookup::backdrop{background:#0c263773}
#lookup header{display:flex;align-items:center;justify-content:space-between;gap:8px}
#lookup input{min-height:40px;min-width:0;font-size:16px}
#testPaths{list-style:none;margin:0;padding:0;overflow-y:auto;overscroll-behavior:contain}
#testPaths li{border-top:1px solid var(--edge);padding:9px 0;font:13px/1.5 ui-monospace,monospace;overflow-wrap:anywhere}
.line.full{background:#edf8f3;border-left-color:var(--full)}
.line.partial{background:#fff2d9;border-left-color:#d48d26;color:var(--ink)}
.line.missed{background:#ffe8e4;border-left-color:var(--miss);color:var(--ink)}
.line.current{outline:2px solid #156d9e;outline-offset:-2px}
.line:hover{box-shadow:inset 0 0 0 1px #9cb2b8}
@media(max-width:750px){
 main{padding:22px 14px 40px}
 #summary{grid-template-columns:1fr 1fr}
 #search{width:100%}
 td,th{padding:9px}
 th:first-child,td:first-child{min-width:155px}
 .line a{width:44px}.line span{width:64px;margin-right:7px}
 .indexed .line{line-height:28px}
 .line span.tests{width:49px}
 #lookup{padding:14px}
 .tools,button,input{font-size:14px}
}
</style>
</head>
<body>
<main>
<section id="overview">
<p class="kicker">NATIVE DEBUG LOCATION COVERAGE</p>
<h1>$title</h1>
<p class="scope">$note</p>
<div id="summary">$summary</div>
<div class="muted explain">
A line counts as hit if any of its recorded native sites ran. Partial lines are included in hits.
Unmarked lines have no mapped site and are outside the denominator. The executable reached
$seen of $sites mapped sites. Each site records only whether it ran.
Directory totals include direct files only. The scope is mapped OCaml source under bin, src and otherlibs. C stubs, dependencies and test helpers are excluded. $instructions
<p id="excluded">$excluded</p>
</div>
<noscript>Enable JavaScript to browse this offline report.</noscript>
$audit
<div class="tools">
<div class="switch">
<button id="dirs">Directories</button><button id="files">Files</button>
</div>
<small id="shown" aria-live="polite"></small>
<input id="search" type="search" aria-label="Filter source paths" placeholder="Filter by source path">
</div>
<div id="drill" hidden><button id="clear">All directories</button><b id="folder"></b></div>
<div class="sheet">
<table><thead><tr id="columns"></tr></thead><tbody id="body"></tbody></table>
</div>
</section>
<section id="source" hidden>
<div class="tools">
<a id="back" href="#">← Overview</a>
<div id="detail"><h2 id="path"></h2><small id="stats"></small></div>
<button id="prev">↑ Previous miss</button><button id="next">↓ Next miss</button>
</div>
<div id="code" class="sheet"><div id="listing"></div></div>
</section>
<details style="margin-top:2rem"><summary>Source licences</summary><pre style="white-space:pre-wrap">$license</pre></details>
</main>
<dialog id="lookup" aria-labelledby="testTitle">
<header><h2 id="testTitle"></h2><button id="closeTests">Close</button></header>
<input id="testSearch" type="search" placeholder="Filter by test path" aria-label="Filter by test path">
<small id="testCount" aria-live="polite"></small>
<ul id="testPaths"></ul>
</dialog>
<script type="application/json" id="data">$data</script>
<script type="application/json" id="index">$index</script>
<script>
"use strict";
const el = id => document.getElementById(id);
const esc = s => s.replaceAll("&","&amp;").replaceAll("<","&lt;").replaceAll(">","&gt;");
const fmt = n => n.toLocaleString("en-US");
const pct = n => (100*n).toFixed(2) + "%";
const fresh = name => ({name,total:0,hits:0,partial:0,missed:0,sites:0,seen:0,ratio:0});
const sum = (out,f) => {
  for(const k of ["total","hits","partial","missed","sites","seen"]) out[k] += f[k];
  out.ratio = out.total ? out.hits/out.total : 0;
  return out;
};
const files = JSON.parse(el("data").textContent).map(([path,lines,points],i) => {
  const f = fresh(path);
  f.i=i; f.lines=lines; f.points=points; f.dir=path.slice(0,path.lastIndexOf("/")+1)||"./";
  for(const [,n,h] of points){
    f.total++; f.sites+=n; f.seen+=h;
    if(h){ f.hits++; if(h<n) f.partial++; } else f.missed++;
  }
  f.ratio=f.hits/f.total;
  return f;
});
let mode="dirs", dir="", sort="missed", order=-1;
const count=(n,one,many)=>fmt(n)+" "+(n===1?one:many);
const tests=JSON.parse(el("index").textContent);
el("listing").classList.toggle("indexed",!!tests);
function gutter(file,n){
  if(!tests)return "";
  const hits=tests.counts[tests.lines[file]?.[n]];
  const label="Show "+count(hits||0,"test","tests")+" for line "+n;
  const button=hits?'<button data-line="'+n+'" aria-label="'+label+'" title="'+label+'">'+fmt(hits)+'</button>':"";
  return '<span class="tests">'+button+'</span>';
}
function showTests(line){
  const mask=atob(tests.sets[tests.lines[current.name][line]]);
  const paths=tests.names.filter((_,i)=>mask.charCodeAt(i>>3)&(1<<(i&7)));
  el("testTitle").textContent=current.name+" · Line "+line;
  const input=el("testSearch"), list=el("testPaths");
  input.value="";
  input.oninput=()=>{
    const query=input.value.toLowerCase();
    const found=paths.filter(path=>path.toLowerCase().includes(query));
    el("testCount").textContent=fmt(found.length)+" of "+count(paths.length,"test","tests")+" covering this line";
    list.innerHTML=found.map(path=>"<li>"+esc(path)+"</li>").join("")||"<li>No matching test paths.</li>";
    list.scrollTop=0;
  };
  input.oninput();
  el("lookup").showModal();
}
el("listing").onclick=e=>{if(e.target.dataset.line)showTests(e.target.dataset.line);};
el("closeTests").onclick=()=>el("lookup").close();
const cols=[["name","Path"],["ratio","Coverage"],["hits","Hit"],["total","Mapped"],["partial","Partial"],["missed","Missed"],["seen","Sites hit / total"]];
const bar = f => '<span class="bar" aria-hidden="true">'+[f.hits-f.partial,f.partial,f.missed]
  .map(n=>'<i style="width:'+100*n/f.total+'%"></i>').join("")+'</span>';
function draw(){
  const dirs=mode==="dirs", q=el("search").value.toLowerCase();
  for(const m of ["dirs","files"]) el(m).setAttribute("aria-pressed",mode===m);
  el("drill").hidden=!dir; el("folder").textContent=dir;
  let rows=files.filter(f=>(!dir || f.dir===dir) && f.name.toLowerCase().includes(q));
  const n=rows.length;
  if(dirs){
    const groups=new Map();
    for(const f of rows) groups.set(f.dir,sum(groups.get(f.dir)||fresh(f.dir),f));
    rows=Array.from(groups.values());
  }
  el("shown").textContent=(dirs?count(rows.length,"directory","directories")+" · ":"")+count(n,"file","files");
  rows.sort((a,b)=> order*(sort==="name"?a.name.localeCompare(b.name):a[sort]-b[sort]) || a.name.localeCompare(b.name));
  el("columns").innerHTML=cols.map(([k,name])=>'<th'+(k===sort?' aria-sort="'+(order>0?'ascending':'descending')+'"':'')+
    '><button data-key="'+k+'">'+name+(k===sort?(order>0?" ↑":" ↓"):"")+'</button></th>').join("");
  el("body").innerHTML=rows.map((f,i)=>'<tr><td><a href="'+(dirs?'#dir/'+encodeURIComponent(f.name):'#file/'+f.i)+
    '">'+esc(f.name)+'</a></td><td>'+pct(f.ratio)+bar(f)+'</td><td>'+fmt(f.hits)+'</td><td>'+fmt(f.total)+
    '</td><td class="partial">'+fmt(f.partial)+'</td><td class="missed">'+fmt(f.missed)+
    '</td><td>'+fmt(f.seen)+' / '+fmt(f.sites)+'</td></tr>').join("") || '<tr><td colspan="7">No matching paths.</td></tr>';
}
el("columns").onclick=e=>{
  const key=e.target.dataset.key;
  if(!key)return;
  order=sort===key?-order:(key==="name"?1:-1);sort=key;draw();
};
el("search").oninput=draw;
function switchView(m){
  mode=m;dir="";
  if(location.hash)location.hash=""; else draw();
}
el("dirs").onclick=el("clear").onclick=()=>switchView("dirs");
el("files").onclick=()=>switchView("files");
let current=null, selected=null, misses=[], returnTo="", scrollY0=0;
function source(f){
  el("path").textContent=f.name;
  el("stats").textContent=pct(f.ratio)+" · "+fmt(f.hits)+" / "+fmt(f.total)+" lines hit · "+fmt(f.partial)+
    " partial · "+fmt(f.missed)+" missed · gutter shows sites hit / total"+(tests?" and clickable test counts":"");
  const coverage=new Map(f.points.map(p=>[p[0],p]));
  misses=f.points.filter(p=>!p[2]).map(p=>p[0]);
  el("prev").disabled=el("next").disabled=!misses.length;
  el("listing").innerHTML=f.lines.map((s,i)=>{
    const n=i+1, p=coverage.get(n);
    const kind=!p?"":!p[2]?"missed":p[2]<p[1]?"partial":"full";
    return '<div id="L'+n+'" class="line '+kind+'"><a href="#file/'+f.i+'/'+n+'">'+n+
      '</a><span>'+(p?p[2]+"/"+p[1]:"")+'</span>'+gutter(f.name,n)+esc(s)+'</div>';
  }).join("");
  el("code").scrollLeft=0;
}
function navigate(){
  if(el("lookup").open)el("lookup").close();
  const hash=location.hash.slice(1), match=/^file\/(\d+)(?:\/(\d+))?$$/.exec(hash);
  const f=match && files[Number(match[1])];
  if(f && !current)scrollY0=window.scrollY;
  el("overview").hidden=!!f;el("source").hidden=!f;
  if(!f){
    dir=hash.startsWith("dir/")?decodeURIComponent(hash.slice(4)):"";
    if(dir)mode="files";
    returnTo=location.hash||"#";draw();
    if(current)window.scrollTo(0,scrollY0);
    current=null;return;
  }
  el("back").href=returnTo||"#";
  if(current!==f){source(f);current=f;}
  if(selected)selected.classList.remove("current");
  selected=el("L"+match[2]);
  if(selected){selected.classList.add("current");selected.scrollIntoView({block:"center"});}
  else window.scrollTo(0,0);
}
function jump(forward){
  const top=el("listing").getBoundingClientRect().top, lineHeight=el("L1").getBoundingClientRect().height;
  const y=selected && selected.getBoundingClientRect().top;
  const at=selected && y>0 && y<innerHeight ? Number(selected.id.slice(1)) : Math.max(0,Math.floor(-top/lineHeight)+1);
  const n=forward?(misses.find(line=>line>at)||misses[0]):([...misses].reverse().find(line=>line<at)||misses.at(-1));
  const hash="#file/"+current.i+"/"+n;
  if(location.hash===hash)navigate();else location.hash=hash;
}
el("prev").onclick=()=>jump(false);el("next").onclick=()=>jump(true);
window.addEventListener("hashchange",navigate);
navigate();
</script>
</body>
</html>
""")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("tsv", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--title", default="Dune cram coverage")
    parser.add_argument("--note", default="")
    parser.add_argument("--tests", type=Path, help="per-line test index JSON")
    parser.add_argument(
        "--audit", type=Path, help="test outcomes TSV from merge.py"
    )
    args = parser.parse_args()
    if args.audit and not args.tests:
        parser.error("--audit needs --tests")
    files, excluded = load(args.root.resolve(strict=True), args.tsv)
    if not files:
        raise SystemExit("No coverage points mapped to source. " + excluded)
    points = [p for _, _, entries in files for p in entries]
    total = len(points)
    hits = sum(h > 0 for _, _, h in points)
    partial = sum(0 < h < n for _, n, h in points)
    stats = [
        (f"{hits / total:.2%}", f"{total:,} mapped lines"),
        (f"{hits:,}", "Lines hit"),
        (f"{partial:,}", "Of those, partial"),
        (f"{total - hits:,}", "Lines missed"),
    ]
    summary = "".join(
        f"<div><strong>{n}</strong><small>{label}</small></div>"
        for n, label in stats
    )
    index, instructions = None, ""
    if args.tests:
        index, mismatches = test_index(args.tests, files)
        instructions = "Select a test count beside a line to see which cram tests reached it."
        if mismatches:
            raise SystemExit(
                f"Test index disagrees with hit flags on {mismatches:,} lines"
            )

    def embedded(value):
        return json.dumps(
            value, separators=(",", ":"), ensure_ascii=False
        ).replace("<", r"\u003c")

    license_text = []
    for fn in [
        "LICENSE.md",
        "otherlibs/stdune/src/LICENSE.md",
        "src/dune_lang/opam/LICENSE",
        "src/dune_pkg/COPYING",
        "src/dune_pkg/opam/LICENSE",
        "src/lev/src/LICENSE.md",
        "src/sat/COPYING",
    ]:
        if (args.root / fn).is_file():
            license_text.append(
                fn + "\n\n" + (args.root / fn).read_text(errors="replace")
            )
    report = PAGE.substitute(
        license=html.escape("\n\n".join(license_text)),
        title=html.escape(args.title),
        note=html.escape(args.note),
        summary=summary,
        audit=audit_panel(args.audit, index["names"]) if args.audit else "",
        seen=f"{sum(h for _, _, h in points):,}",
        sites=f"{sum(n for _, n, _ in points):,}",
        excluded=excluded,
        instructions=instructions,
        data=embedded(files),
        index=embedded(index),
    )
    args.output.write_text(report, encoding="utf-8")
    print(
        f"{len(files):,} files, {hits:,}/{total:,} lines hit ({hits / total:.2%}), "
        f"{partial:,} partial. {excluded}"
    )


if __name__ == "__main__":
    main()

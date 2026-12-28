"""Exercise both branches, shared updates, SIGKILL and exec without using Dune."""

import os
import signal
import subprocess as sp
import tempfile
import zlib
from pathlib import Path

from collect import bind
from sites import sites

kit = Path(__file__).resolve().parent
source = """let () =
  (match Sys.argv.(1) with
  | "one" -> print_endline "left"
  | _ -> print_endline "right");
  match Sys.argv.(2) with
  | "kill" -> Unix.kill (Unix.getpid ()) Sys.sigkill
  | "exec" -> Unix.execv "/bin/true" [|"true"|]
  | _ -> ()
"""
with tempfile.TemporaryDirectory() as p:
    d = Path(p)
    (d / "src").mkdir()
    (d / "src/demo.ml").write_text(source)
    cmd = ["ocamlopt", "-I", "+unix", "-g", "unix.cmxa", "src/demo.ml"]
    sp.run(cmd + ["-o", "normal"], cwd=d, check=True)
    sp.run(["cc", "-fPIC", "-O2", "-c", kit / "attach.c"], cwd=d, check=True)
    sp.run(
        cmd
        + ["attach.o", "-cclib", "-Wl,-T," + str(kit / "map.ld"), "-o", "demo"],
        env={
            **os.environ,
            "PATH": str(kit / "shim") + ":" + os.environ["PATH"],
        },
        cwd=d,
        check=True,
    )
    points = sites(d / "demo")
    with bind(d / "demo", d) as measured:
        tasks = []
        for key, arg, how in [("a", "one", "kill"), ("b", "two", "exec")] + [
            ("c", arg, "normal") for arg in ["one", "two"] * 8
        ]:
            cwd = d / ".sandbox" / (key * 32) / "default"
            cwd.mkdir(parents=True, exist_ok=True)
            env = {
                "PATH": "/usr/bin:/bin",
                "BUILD_PATH_PREFIX_MAP": f"/workspace_root={cwd}",
            }
            procs = [
                sp.Popen(
                    [exe, arg, how],
                    cwd=cwd,
                    stdout=sp.PIPE,
                    stderr=sp.PIPE,
                    env=env,
                )
                for exe in [d / "normal", measured]
            ]
            tasks.append((cwd, how, procs))
        for cwd, how, procs in tasks:
            results = [(proc.communicate(), proc.returncode) for proc in procs]
            assert results[0] == results[1] and not list(cwd.iterdir()), results
            assert results[0][1] == (-signal.SIGKILL if how == "kill" else 0)
    for key, yes, no in [
        ("a", {3, 6}, {4, 7}),
        ("b", {4, 7}, {3, 6}),
        ("c", {3, 4}, {6, 7}),
    ]:
        mask = zlib.decompress((d / "hits" / (key * 32 + ".z")).read_bytes())
        ran = {
            line
            for (name, line, col), hit in zip(points, mask, strict=True)
            if hit
        }
        assert yes <= ran and not no & ran, (ran, yes, no)
    assert (d / "errors").read_text() == "0"
    print(
        "OK. Ordinary and measured outputs, exits, SIGKILL, exec, concurrent hits, empty directories."
    )

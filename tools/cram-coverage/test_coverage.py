"""Exercise the inventory and merger without running Dune or the compiler."""

import base64
import io
import json
import tempfile
import unittest
import zlib
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from unittest.mock import patch

import collect
import inventory
import merge
import run
from source_manifest import digest


class CoverageTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)

    def test_output_must_be_outside_checkout(self):
        source = self.root / "dune"
        collect.validate_output(source, self.root / "dune-coverage")
        with self.assertRaises(ValueError):
            collect.validate_output(source, source / "out")

    def test_explicit_selection_handles_directory_tests(self):
        (self.root / "dir.t").mkdir()
        (self.root / "dir.t/run.t").touch()
        (self.root / "file.t").touch()
        with patch.object(run, "SOURCE", self.root):
            paths = ["file.t", "dir.t/run.t", "dir.t"]
            self.assertEqual(run.selected_tests(paths), ["dir.t", "file.t"])

    def test_inventory_uses_only_outer_cram_completions(self):
        (self.root / "dir.t").mkdir()
        (self.root / "dir.t/run.t").touch()
        trace = self.root / "trace.csexp"
        trace.write_bytes(
            b"(4:cram4:cram0:(4:test26:_build/default/dir.t/run.t))"
            b"(4:cram4:cram0:(4:test7:inner.t)(6:digest1:x))"
        )
        jobs = [("core", trace)]
        result = inventory.inventory(self.root, jobs)
        self.assertEqual(result, [("core", "dir.t")])
        with self.assertRaises(ValueError):
            inventory.inventory(self.root, jobs + [("other", trace)])

    def combine(self, *, changed=False, missing=False, failed=False):
        # Both tests execute one shared site on line 1. Only b reaches line 2.
        points = [("src/a.ml", 1, 0), ("src/a.ml", 1, 4), ("src/a.ml", 2, 0)]
        (self.root / "src").mkdir()
        (self.root / "src/a.ml").write_text("one\ntwo\n")
        exe = self.root / "measured.exe"
        exe.touch()
        ref = self.root / "reference.tsv"
        tail = "core\tc.t\n" if missing else ""
        ref.write_text("core\ta.t\nother\tb.t\n" + tail)
        self.output = self.root / "output"
        pairs, rows, traces = [], {}, {}
        for name, hits in [("a", [1, 1, 0]), ("b", [0, 1, 1])]:
            test = name + ".t"
            key = name * 32
            (self.root / test).touch()
            plain = self.root / (name + "-plain")
            measured = self.root / name / "measured"
            pairs.append((plain, measured))
            for arm in plain, measured:
                (arm / "work").mkdir(parents=True)
                (arm / "work" / test).touch()
                (arm / "suite.status").write_text("0")
                traces[arm] = ({key: test}, {test: 1})
                rows[arm] = {
                    test: {"key": key, "status": "pass", "output": "ok"}
                }
            if failed and name == "a":
                (measured / "suite.status").write_text("1")
            (measured / "suite.log").touch()
            (measured / "errors").write_text("0")
            (measured / "starts.tsv").write_text(f"{key}\t1\n")
            (measured / "hits").mkdir()
            segment = measured / "hits" / (key + ".z")
            segment.write_bytes(zlib.compress(bytes(hits)))
            if changed and test == "b.t":
                rows[measured][test]["output"] = "different"
        with (
            patch.object(merge.preparation, "check"),
            patch.object(merge, "sites", return_value=points),
            patch.object(merge, "subject", return_value=digest(exe)),
            patch.object(merge, "verify_source", return_value={"src/a.ml"}),
            patch.object(merge, "census", side_effect=rows.__getitem__),
            patch.object(merge, "trace", side_effect=traces.__getitem__),
            redirect_stdout(io.StringIO()),
            redirect_stderr(io.StringIO()),
        ):
            return merge.merge(self.root, exe, self.output, ref, pairs)

    def test_union_and_per_line_test_membership(self):
        self.assertEqual(self.combine(), 0)
        self.assertEqual(
            (self.output / "lines.tsv").read_text(),
            "src/a.ml\t1\t2\t2\nsrc/a.ml\t2\t1\t1\n",
        )
        index = json.loads((self.output / "index.json").read_text())
        self.assertEqual(index["names"], ["a.t", "b.t"])
        masks = [base64.b64decode(bits) for bits in index["sets"]]
        lines = index["lines"]["src/a.ml"]
        self.assertEqual(masks[lines["1"]], b"\x03")
        self.assertEqual(masks[lines["2"]], b"\x02")

    def test_changed_transcript_cannot_contribute_hits(self):
        self.assertEqual(self.combine(changed=True), 2)
        summary = json.loads((self.output / "summary.json").read_text())
        self.assertEqual(summary["hit_lines"], 1)
        self.assertEqual(summary["coverage"]["changed output"], 1)

    def test_identical_directory_names_keep_both_exit_statuses(self):
        self.assertEqual(self.combine(failed=True), 2)
        summary = json.loads((self.output / "summary.json").read_text())
        self.assertEqual(len(summary["runs"]), 2)

    def test_missing_reference_case_is_partial(self):
        self.assertEqual(self.combine(missing=True), 2)
        summary = json.loads((self.output / "summary.json").read_text())
        self.assertEqual(summary["unselected"], 1)


if __name__ == "__main__":
    unittest.main()

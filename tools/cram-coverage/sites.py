import collections
import struct
import subprocess
import tempfile
from pathlib import Path

from collect import symbols


def sites(exe):
    sy = symbols(exe)
    with tempfile.TemporaryDirectory() as d:
        path = Path(d) / "sites"
        subprocess.run(
            [
                "objcopy",
                "--dump-section",
                "dc_sites=" + str(path),
                str(exe),
                str(path) + ".elf",
            ],
            check=True,
        )
        data = path.read_bytes()
    result = [None] * (sy["dc_last"] - sy["dc_first"])
    i = 0
    while i < len(data):
        index = struct.unpack_from("<Q", data, i)[0] - sy["dc_first"]
        i += 8
        end = data.index(b"\0", i)
        name, line, column = data[i:end].decode().split()
        assert 0 <= index < len(result) and result[index] is None
        result[index] = (name, int(line), int(column))
        i = end + 1
    assert None not in result
    return result


def mapped(source, points):
    lengths = {}
    errors = collections.Counter()
    valid = []
    for name, line, col in points:
        if name not in lengths:
            path = source / name
            lengths[name] = (
                len(path.read_bytes().splitlines()) if path.is_file() else 0
            )
        if 0 < line <= lengths[name]:
            valid.append((name, line, col))
        else:
            errors[name] += 1
            valid.append(None)
    return valid, errors


def summarize(points, hits):
    assert len(points) == len(hits)
    lines = collections.defaultdict(lambda: [0, 0])
    for loc, hit in zip(points, hits):
        if loc is not None:
            counts = lines[loc[:2]]
            counts[0] += 1
            counts[1] += hit
    return lines


def write_tsv(lines, path):
    with path.open("w") as f:
        for (name, line), (total, hits) in sorted(lines.items()):
            f.write(f"{name}\t{line}\t{total}\t{hits}\n")

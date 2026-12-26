"""Positive and negative controls for the offline three-archive checker."""
from io import BytesIO
import json
import unittest
from zipfile import ZipFile

from check_packages import audit, digest


def bundle(files, manifest=False):
    out = BytesIO()
    with ZipFile(out, "w") as z:
        for name, data in files.items():
            z.writestr(name, data)
        if manifest:
            z.writestr("SHA256SUMS.txt", "".join(
                f"{digest(data)}  {name}\n" for name, data in sorted(files.items())))
    return out.getvalue()


class PackageTests(unittest.TestCase):
    def setUp(self):
        common = {"verification/acceptance.json": b'{"tool_version":"0.0.1"}',
                  "LICENSE": b"MIT", "THIRD_PARTY.md": b"data", "README.md": b"demo"}
        cli = b"example"
        self.runtime = bundle(dict(common, **{"dist/review.html": b"html", "dist/tzschedule.js": cli}), True)
        self.module = {**common, "moon.mod": b'name = "HhWw96/tzschedulecheck"\nversion = "0.0.1"\n'}
        self.source = bundle({**self.module, ".gitignore": b"dist"}, True)
        prefix = "verification/releases/v0.0.1/"
        self.module[prefix + "acceptance.json"] = common["verification/acceptance.json"]
        self.module[prefix + "delivery.json"] = json.dumps({
            "tool_version": "0.0.1", "cli_sha256": digest(cli),
            "runtime": {"sha256": digest(self.runtime)}, "source": {"sha256": digest(self.source)}
        }).encode()

    def test_consistent(self):
        result = audit(self.runtime, self.source, bundle(self.module))
        self.assertEqual(result["version"], "0.0.1")
        self.assertEqual(result["moon_files"], len(self.module))

    def test_missing_or_changed(self):
        for replacement in [dict(self.module, LICENSE=b"modified"),
                            {k: v for k, v in self.module.items() if k != "README.md"}]:
            with self.assertRaisesRegex(ValueError, "Module differs|missing module"):
                audit(self.runtime, self.source, bundle(replacement))

    def test_changed_zip(self):
        # The contents can still be unpacked, but the exact archive no longer matches.
        with self.assertRaisesRegex(ValueError, "Runtime digest mismatch"):
            audit(self.runtime + b"changed", self.source, bundle(self.module))


if __name__ == "__main__":
    unittest.main()

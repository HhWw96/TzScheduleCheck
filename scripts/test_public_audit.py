"""Offline parser checks on invented HTML without publishing campus records."""
import unittest
from public_audit import parse

DOC = b"""
<div class="field--name-field-event-date">2026-02-12T09:15:00</div>
<div class="field--name-field-event-end-date">2026-02-12T10:30:00</div>
<div class="field--name-field-events-location">
  <div class="field__label">Venue</div><div class="field__item">Room &amp; Lab</div>
</div>"""


class SourceTest(unittest.TestCase):
    def test_fields(self):
        start, end, room = parse(DOC)
        self.assertEqual((end - start).total_seconds(), 4500)
        self.assertEqual(room, "Room & Lab")

    def test_reject_ambiguous_or_unusable_fields(self):
        for bad in (DOC + DOC, DOC.replace(b"Room &amp; Lab", b"  "),
                    DOC.replace(b"09:15:00", b"09:15:00+04:00"),
                    DOC.replace(b"10:30:00", b"08:00:00"), b""):
            with self.subTest(length=len(bad)), self.assertRaises(ValueError):
                parse(bad)


if __name__ == "__main__":
    unittest.main()

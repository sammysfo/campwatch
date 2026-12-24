import os
import tempfile
import unittest
from datetime import date, timedelta
from pathlib import Path
from unittest import mock

import check_reserveca as cw

START = date.today() + timedelta(days=30)


def response(count, start=START, place_id=685):
    return {
        "StartDate": start.isoformat(),
        "SelectedPlace": {
            "PlaceId": place_id,
            "Name": "New Brighton SB",
            "Facilities": {"598": {"Name": "North", "UnitTypes": {
                "4303": {"Name": "Campsite", "AvailableCount": count},
                "4322": {"Name": "Hook Up", "AvailableCount": 0},
            }}},
        },
    }


class ParseTest(unittest.TestCase):
    def test_lists_only_available_unit_types(self):
        self.assertEqual(
            cw.parse_place(response(3), 685, START),
            ("New Brighton SB", ["North | Campsite | 3 available"]),
        )

    def test_rejects_answer_for_another_date_or_park(self):
        with self.assertRaises(ValueError):
            cw.parse_place(response(3, start=date.today()), 685, START)
        with self.assertRaises(ValueError):
            cw.parse_place(response(3, place_id=1), 685, START)


class MainTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        env = {"CW_PLACE_ID": "685", "CW_NIGHTS": "1", "CW_START_DATE": START.isoformat()}
        for p in (
            mock.patch.object(cw, "LOG_PATH", Path(tmp.name) / "log"),
            mock.patch.object(cw, "STATE_PATH", Path(tmp.name) / "state"),
            mock.patch.dict(os.environ, env),
            mock.patch("sys.argv", ["check_reserveca.py"]),
        ):
            p.start()
            self.addCleanup(p.stop)
        self.fetch = mock.patch.object(cw, "fetch_place").start()
        self.send = mock.patch.object(cw, "send_email").start()
        self.addCleanup(mock.patch.stopall)

    def run_with(self, count):
        self.fetch.return_value = response(count)
        return cw.main()

    def test_emails_once_per_opening(self):
        for count, emails in [(0, 0), (2, 1), (1, 1), (0, 1), (5, 2)]:
            self.run_with(count)
            self.assertEqual(self.send.call_count, emails)

    def test_retries_after_failed_email(self):
        self.send.side_effect = OSError("smtp down")
        self.assertEqual(self.run_with(2), 1)
        self.send.side_effect = None
        self.assertEqual(self.run_with(2), 0)
        self.assertEqual(self.send.call_count, 2)

    def test_past_date_is_not_queried(self):
        with mock.patch.dict(os.environ, {"CW_START_DATE": "2020-01-01"}):
            self.assertEqual(cw.main(), 0)
        self.fetch.assert_not_called()


if __name__ == "__main__":
    unittest.main()

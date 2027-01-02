"""Exercise the private handoff without launching Xcode or starting a browser."""
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from uuid import uuid4

import simulator
from jobs import PAGES


class SimulatorLaunch(unittest.TestCase):
    def test_private_handoff(self):
        for resume in (False, True):
            with self.subTest(resume=resume), tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                (root / "tmp").mkdir()
                handoff = root / "tmp/browser-grant.json"
                key = str(uuid4())
                url = PAGES[0]
                if resume:
                    folder = root / ".blot-jobs" / key
                    folder.mkdir(parents=True)
                    (folder / "source.json").write_text(json.dumps({"url": url, "id": key}))
                flags = ["--resume", key] if resume else ["--page", url]
                launches = []

                def run(args, **kwargs):
                    if args[0] == "docker":
                        self.assertFalse(resume)
                        return
                    launches.append(args)
                    grant = json.loads(handoff.read_bytes())
                    self.assertEqual(handoff.stat().st_mode & 0o777, 0o600)
                    self.assertNotIn(grant["secret"], str(args))
                    self.assertEqual(grant["canStart"], not resume)
                    self.assertEqual(grant["url"], url)
                    if resume:
                        self.assertEqual(grant["id"], key)
                    self.assertEqual(args, ["simctl", "launch", "phone", "org.example.custom",
                                            "--verify-local-browser"])
                    raise KeyboardInterrupt()

                def install(name):
                    self.assertEqual(name, "Blot Browser")
                    return ["simctl"], "phone", "org.example.custom"

                with (patch.object(simulator.sys, "argv", ["simulator.py", *flags]),
                      patch.object(simulator.sys, "platform", "darwin"),
                      patch.dict(simulator.os.environ, CI=""),
                      patch.object(Path, "home", return_value=root),
                      patch.object(simulator.runpy, "run_path", return_value={"install": install}),
                      patch.object(simulator.subprocess, "check_output", return_value=tmp),
                      patch.object(simulator.subprocess, "run", side_effect=run),
                      patch("builtins.print"),
                      self.assertRaises(KeyboardInterrupt)):
                    simulator.main()
                self.assertEqual(len(launches), 1)
                self.assertFalse(handoff.exists())


if __name__ == "__main__":
    unittest.main()

"""Offline checks for the local owner and the browser evidence boundary."""
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch
from uuid import uuid4

import jobs
from test_bounded_jobs import BoundedJobs


class Jobs(unittest.TestCase):
    def setUp(self):
        data = tempfile.TemporaryDirectory()
        self.addCleanup(data.cleanup)
        self.root = Path(data.name)
        self.key = str(uuid4())
        self.folder = self.root / self.key
        self.page = jobs.PAGES[0]
        self.info = {"Id": "worker", "Config": {"Labels": {jobs.LABEL: self.key}},
                     "State": {"Status": "running", "Running": True}}
        self.result = {"title": "Title", "text": "Public evidence", "truncated": False}

    @patch("jobs.time.sleep")
    @patch("jobs.docker")
    @patch("jobs.fetch", return_value=b"fixture")
    def test_collect_after_disconnect(self, fetch, docker, sleep):
        jobs.submit(self.root, self.key, self.page)
        exited = dict(self.info, State={"Status": "exited", "Running": False,
                                        "ExitCode": 0, "FinishedAt": "time"})
        docker.side_effect = [OSError("offline"), json.dumps([self.info]),
                              json.dumps([exited]), json.dumps(self.result)]
        jobs.collect_read(self.root, self.key)
        self.assertEqual(sleep.call_count, 2)
        self.assertEqual(json.loads((self.folder / "evidence.json").read_text())["untrustedPage"],
                         self.result)
        docker.reset_mock()
        self.assertEqual(jobs.reconcile(self.root, self.key, "stop")["status"], "finished")
        docker.assert_not_called()
        fetch.assert_called_once()

    @patch("jobs.time.sleep")
    @patch("jobs.time.monotonic", side_effect=[0, 121])
    @patch("jobs.reconcile", return_value={"status": "running"})
    def test_collection_timeout_leaves_job_alone(self, status, clock, sleep):
        jobs.collect_read(self.root, self.key)
        status.assert_called_once_with(self.root, self.key)
        sleep.assert_not_called()
        self.assertFalse(self.folder.exists())

    @patch("jobs.docker")
    @patch("jobs.fetch", return_value=b"fixture")
    def test_collection_rejects_invalid_output(self, fetch, docker):
        jobs.submit(self.root, self.key, self.page)
        exited = dict(self.info, State={"Status": "exited", "Running": False,
                                        "ExitCode": 0, "FinishedAt": "time"})
        docker.side_effect = [json.dumps([exited]), json.dumps(dict(self.result, text=""))]
        with self.assertRaises(ValueError):
            jobs.collect_read(self.root, self.key)
        self.assertFalse((self.folder / "evidence.json").exists())
        fetch.assert_called_once()

    @patch("jobs.docker")
    @patch("jobs.fetch", return_value=b"fixture")
    def test_retire_only_archived_original(self, fetch, docker):
        container = "a" * 64
        plan = {"id": self.key, "url": self.page, "scheduledFor": 100,
                "status": "scheduled", "independent": True}
        self.folder.mkdir()
        jobs.persist(self.folder / "schedule.json", plan)
        jobs.persist(self.folder / "claimed.json", plan)
        docker.return_value = container
        jobs.launch(self.folder, self.page)
        exited = dict(self.info, Id=container, State={"Status": "exited", "Running": False,
                                                     "ExitCode": 0, "FinishedAt": "time"})
        docker.side_effect = [json.dumps([exited]), json.dumps(self.result)]
        receipt = jobs.collect_read(self.root, self.key)
        document = self.folder / "document.html"
        docker.reset_mock()
        with self.assertRaises(ValueError):
            jobs.release_completed(self.folder, plan, dict(receipt, url=jobs.PAGES[1]))
        jobs.persist(self.folder / "evidence.json", dict(receipt, status="interrupted"))
        with self.assertRaises(ValueError):
            jobs.release_completed(self.folder, plan, receipt)
        docker.assert_not_called()
        jobs.persist(self.folder / "evidence.json", receipt)
        for other in (dict(exited, Id="b" * 64), dict(self.info, Id=container),
                      dict(exited, State=dict(exited["State"], ExitCode=1))):
            docker.side_effect = [json.dumps([other])]
            with self.assertRaises(ValueError):
                jobs.release_completed(self.folder, plan, receipt)
        self.assertTrue(document.exists())
        docker.side_effect = [json.dumps([exited]), OSError("lost removal reply")]
        with self.assertRaises(OSError):
            jobs.release_completed(self.folder, plan, receipt)
        self.assertTrue(document.exists())
        self.assertEqual(jobs.reconcile(self.root, self.key), receipt)
        docker.assert_called_with("rm", container)
        self.assertEqual(sum(call.args[0] == "rm" for call in docker.call_args_list), 1)
        fetch.assert_called_once()

    def test_restore_waiter(self):
        due = int(jobs.time.time()) + 120
        children = []
        def capture(root, record):
            children.append(start(root, record))

        start = jobs.start_waiter
        with patch("jobs.start_waiter", side_effect=capture):
            plan = jobs.schedule(self.root, self.key, self.page, due, independent=True)
        child = children[0]
        try:
            with self.assertRaises(ValueError):
                jobs.restore_waiter(self.root, self.key, self.page, due)
            self.assertIsNone(child.poll())
            self.assertEqual(jobs.reconcile(self.root, self.key), plan)
        finally:
            child.kill()
            child.wait(timeout=5)
        self.assertEqual(jobs.reconcile(self.root, self.key)["status"], "waiter-stopped")
        with patch("jobs.start_waiter") as launch:
            for url, when in [(jobs.PAGES[1], due), (self.page, due + 1)]:
                with self.assertRaises(ValueError):
                    jobs.restore_waiter(self.root, self.key, url, when)
            with patch("jobs.time.time", return_value=due):
                with self.assertRaises(ValueError):
                    jobs.restore_waiter(self.root, self.key, self.page, due)
            launch.assert_not_called()
        child = jobs.restore_waiter(self.root, self.key, self.page, due)
        self.assertEqual(jobs.reconcile(self.root, self.key), plan)
        self.assertEqual(jobs.reconcile(self.root, self.key, "stop")["status"], "interrupted")
        self.assertEqual(child.wait(timeout=6), 0)
        with self.assertRaises(ValueError):
            jobs.restore_waiter(self.root, self.key, self.page, due)
        self.assertFalse((self.folder / "claimed.json").exists())

    @patch("jobs.start_waiter")
    def test_restore_refuses_unapproved_or_claimed(self, start):
        due = int(jobs.time.time()) + 120
        jobs.schedule(self.root, self.key, self.page, due)
        with self.assertRaises(ValueError):
            jobs.restore_waiter(self.root, self.key, self.page, due)
        start.assert_not_called()
        key = str(uuid4())
        plan = jobs.schedule(self.root, key, self.page, due, independent=True)
        jobs.persist(self.root / key / "claimed.json", plan)
        with self.assertRaises(ValueError):
            jobs.restore_waiter(self.root, key, self.page, due)
        start.assert_called_once()

    @patch("jobs.start_waiter", side_effect=OSError("Worker unavailable"))
    @patch("jobs.launch")
    def test_independent_start_failure(self, launch, start):
        with self.assertRaises(OSError):
            jobs.schedule(self.root, self.key, self.page, int(jobs.time.time()) + 90, independent=True)
        start.assert_called_once()
        self.assertEqual(jobs.reconcile(self.root, self.key)["status"], "interrupted")
        with self.assertRaises(FileExistsError):
            jobs.schedule(self.root, self.key, self.page, int(jobs.time.time()) + 90, independent=True)
        launch.assert_not_called()

    @patch("jobs.docker")
    def test_screen_limits(self, docker):
        for control in ("0:click", "0:down\n", "61:finish", "-1:up", "01:up", "status:down"):
            with self.assertRaises(ValueError):
                jobs.inspection_command("worker", control)
        docker.assert_not_called()
        receipt = dict(excerpt="body", revision=0, down=True, expires=1, viewport={})
        for change in ({"revision": True}, {"revision": 61}, {"down": 1}, {"excerpt": "x" * 481},
                       {"expires": "1"}, {"url": self.page}, {}):
            docker.return_value = json.dumps({**receipt, **change})
            with self.assertRaises(ValueError):
                jobs.paused_screen("worker", {})

    @patch("jobs.time.sleep")
    @patch("jobs.docker")
    @patch("jobs.fetch", return_value=b"fixture")
    def test_inspection_exit_during_status(self, fetch, docker, sleep):
        jobs.submit(self.root, self.key, self.page, inspection=True)
        running = json.dumps([self.info])
        exited = json.dumps([dict(self.info, State={
            "Status": "exited", "Running": False, "ExitCode": 0, "FinishedAt": "time"})])
        docker.side_effect = [running, "", running, running, running]
        with self.assertRaises(json.JSONDecodeError):
            jobs.reconcile(self.root, self.key)
        docker.side_effect = [running, subprocess.CalledProcessError(1, "exec"), running, exited,
                              json.dumps(self.result)]
        self.assertEqual(jobs.reconcile(self.root, self.key)["untrustedPage"], self.result)
        self.assertEqual([call.args[-1] for call in docker.call_args_list if call.args[0] == "exec"],
                         ["status", "status"])
        fetch.assert_called_once()

    @patch("jobs.time.time", return_value=100)
    @patch("jobs.launch")
    def test_scheduled(self, launch, clock):
        for due in (False, 100, 99, 101.5, 86501):
            with self.assertRaises(ValueError):
                jobs.schedule(self.root, self.key, self.page, due)
        plan = jobs.schedule(self.root, self.key, self.page, 120)
        with self.assertRaises(FileExistsError):
            jobs.schedule(self.root, self.key, self.page, 121)
        self.assertEqual(jobs.scheduled(self.root, self.key, "dispatch", plan), plan)
        self.assertEqual(jobs.reconcile(self.root, self.key), plan)
        launch.assert_not_called()
        clock.return_value = 120
        with self.assertRaises(ValueError):
            jobs.scheduled(self.root, self.key, "dispatch", dict(plan, url=jobs.PAGES[1]))
        launch.side_effect = OSError("Connection lost")
        with self.assertRaises(OSError):
            jobs.scheduled(self.root, self.key, "dispatch", plan)
        self.assertIsNone(jobs.scheduled(self.root, self.key, "dispatch", plan))
        launch.assert_called_once_with(self.folder, self.page)

    @patch("jobs.time.time", return_value=100)
    @patch("jobs.launch")
    def test_no_late_or_cancelled_read(self, launch, clock):
        for action, status in [("stop", "interrupted"), ("status", "missed")]:
            key = str(uuid4())
            clock.return_value = 100
            plan = jobs.schedule(self.root, key, self.page, 120)
            clock.return_value = 181 if status == "missed" else 109
            receipt = jobs.reconcile(self.root, key, action)
            self.assertEqual(receipt["status"], status)
            clock.return_value = 125
            self.assertEqual(jobs.scheduled(self.root, key, "dispatch", plan), receipt)
            self.assertEqual(jobs.reconcile(self.root, key, "stop"), receipt)
        launch.assert_not_called()

    @patch("jobs.docker")
    def test_cancel_missing_needs_both_checks(self, docker):
        with self.assertRaises(ValueError):
            jobs.cancel_missing(self.root, self.key, "https://example.org/")
        docker.assert_not_called()
        for statuses in [["renamed"], ["", "unlabelled"], [OSError("offline")]]:
            docker.side_effect = statuses
            with self.assertRaises((ValueError, OSError)):
                jobs.cancel_missing(self.root, self.key, self.page)
            self.assertFalse(self.folder.exists())
        def race(*args):
            if args[-1].startswith("name="):
                self.folder.mkdir()
                jobs.persist(self.folder / "source.json", {"id": self.key, "url": self.page})
            return ""
        docker.side_effect = race
        with self.assertRaises(FileExistsError):
            jobs.cancel_missing(self.root, self.key, self.page)
        with self.assertRaises(ValueError):
            jobs.cancel_missing(self.root, self.key, self.page)
        self.assertFalse((self.folder / "evidence.json").exists())

    def test_titles(self):
        for title in ("Design_thinking", "Mercury_(planet)", "3D_printing", "A" * 160):
            self.assertTrue(jobs.supported(jobs.WIKIPEDIA + title))
        for title in ("", "User:Name", "X#notes", "X?query", "A/b", "A%2Fb",
                      "../wiki", "Test\n", "A" * 161):
            self.assertFalse(jobs.supported(jobs.WIKIPEDIA + title))

    def test_sources(self):
        for url in ("http://example.org/", "https://example.org@other.com/", "https://127.0.0.1/",
                    self.page + "?token=private", self.page + "other"):
            with self.assertRaises(ValueError):
                jobs.submit(self.root, self.key, url)
        self.assertFalse(self.folder.exists())
        self.assertIsNone(jobs.NoRedirect().redirect_request(None))

    @patch("jobs.docker")
    @patch("jobs.fetch", side_effect=OSError())
    def test_missing_source_is_not_empty_evidence(self, fetch, docker):
        with self.assertRaises(OSError):
            jobs.submit(self.root, self.key, self.page)
        result = jobs.reconcile(self.root, self.key)
        self.assertEqual(result["status"], "source-unavailable")
        self.assertNotIn("untrustedPage", result)
        docker.assert_not_called()

    def test_artifacts(self):
        for raw in ([], {}, dict(self.result, url="other"), dict(self.result, text=""),
                    dict(self.result, truncated=0), dict(self.result, text="a" * 8001)):
            with self.assertRaises(ValueError):
                jobs.evidence(json.dumps(raw))

    def test_viewport(self):
        date = "2026-12-31T13:52:18.278130+00:00"
        for frame in (None, {}, {"captured": date, "png": "YWJj"},
                      {"captured": date, "png": "!"}, {"captured": date, "png": "a" * 174765},
                      {"captured": "yesterday", "png": "abc"}, {"captured": date, "other": True}):
            with self.assertRaises(ValueError):
                jobs.evidence(json.dumps(dict(self.result, viewport=frame)))

    @patch("jobs.docker")
    @patch("jobs.fetch", return_value=b"<main>Private fixture</main>")
    def test_detach_and_collect(self, fetch, docker):
        self.assertEqual(jobs.submit(self.root, self.key, self.page), self.key)
        fetch.assert_called_once_with(self.page)
        docker.assert_called_once()
        args = docker.call_args.args
        for option in ("--network=none", "--read-only", "--cap-drop=ALL", "--detach", "--restart=no"):
            self.assertIn(option, args)
        with self.assertRaises(ValueError):
            jobs.submit(self.root, self.key, jobs.PAGES[1])
        docker.return_value = json.dumps([self.info])
        self.assertEqual(jobs.submit(self.root, self.key, self.page), self.key)
        docker.assert_called_with("container", "inspect", "blot-" + self.key)
        fetch.assert_called_once()
        self.assertEqual(jobs.reconcile(self.root, self.key)["status"], "running")
        self.info["State"] = {"Status": "exited", "Running": False, "ExitCode": 0, "FinishedAt": "time"}
        docker.side_effect = [json.dumps([self.info]), json.dumps(self.result)]
        result = jobs.reconcile(self.root, self.key)
        self.assertEqual(result["untrustedPage"], self.result)
        self.assertEqual(result["url"], self.page)
        docker.reset_mock()
        self.assertEqual(jobs.reconcile(self.root, self.key), result)
        self.assertEqual(jobs.reconcile(self.root, self.key, "stop"), result)
        docker.assert_not_called()

    @patch("jobs.docker")
    @patch("jobs.fetch", return_value=b"fixture")
    def test_stop_and_wrong_owner(self, fetch, docker):
        jobs.submit(self.root, self.key, self.page)
        docker.return_value = json.dumps([dict(self.info, Config={"Labels": {}})])
        with self.assertRaises(ValueError):
            jobs.reconcile(self.root, self.key, "stop")
        docker.side_effect = [json.dumps([self.info]), "", json.dumps([dict(
            self.info, State={"Status": "exited", "ExitCode": 137, "Running": False})])]
        result = jobs.reconcile(self.root, self.key, "stop")
        docker.assert_any_call("stop", "--time=3", "worker")
        self.assertEqual(result["status"], "interrupted")
        self.assertEqual(jobs.reconcile(self.root, self.key), result)

    @patch("jobs.docker", side_effect=subprocess.TimeoutExpired("docker", 30))
    @patch("jobs.fetch", return_value=b"fixture")
    def test_uncertain_start_never_replays(self, fetch, docker):
        with self.assertRaises(subprocess.TimeoutExpired):
            jobs.submit(self.root, self.key, self.page)
        with self.assertRaises(subprocess.TimeoutExpired):
            jobs.submit(self.root, self.key, self.page)
        self.assertEqual(docker.call_count, 2)
        docker.assert_called_with("container", "inspect", "blot-" + self.key)
        fetch.assert_called_once()


if __name__ == "__main__":
    unittest.main()

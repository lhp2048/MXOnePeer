import io
import json
import os
import tempfile
import unittest
import zipfile

from mxonepeer.product import ProductError, apply_package, handle, list_services, run_action


def _zip(install_dir, version, script="service.sh", extra=()):
    manifest = {
        "manifestVersion": 1,
        "id": "camera",
        "title": "Camera",
        "subtitle": "门口",
        "version": version,
        "port": 18099,
        "defaultInstallDir": install_dir,
        "healthPath": "/health",
        "validateFiles": ["product.json", "service.sh"],
        "platforms": {
            "linux": {"serviceScript": "service.sh"},
            "darwin": {"serviceScript": "service.sh"},
            "windows": {"serviceScript": "service.bat"},
        },
    }
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as archive:
        archive.writestr("product.json", json.dumps(manifest))
        if script:
            archive.writestr(script, "echo ok")
        for name in extra:
            archive.writestr(name, "x")
    return buf.getvalue()


class ProductTests(unittest.TestCase):
    def setUp(self):
        self._services = tempfile.TemporaryDirectory()
        self._old_services = os.environ.get("MXONEPEER_SERVICES_DIR")
        os.environ["MXONEPEER_SERVICES_DIR"] = self._services.name

    def tearDown(self):
        if self._old_services is None:
            os.environ.pop("MXONEPEER_SERVICES_DIR", None)
        else:
            os.environ["MXONEPEER_SERVICES_DIR"] = self._old_services
        self._services.cleanup()

    def test_install_and_reject_second(self):
        with tempfile.TemporaryDirectory() as state, tempfile.TemporaryDirectory() as home:
            install = os.path.join(home, "camera")
            record = apply_package(state, _zip(install, "1"), "camera.zip", "install", "linux", lambda *_: "")
            self.assertEqual(record["productId"], "camera")
            self.assertTrue(os.path.isfile(os.path.join(install, "product.json")))
            with self.assertRaises(ProductError) as caught:
                apply_package(state, _zip(install, "2"), "camera.zip", "install", "linux", lambda *_: "")
            self.assertEqual(str(caught.exception), "已经安装")

    def test_install_emits_stage_and_log(self):
        events = []
        with tempfile.TemporaryDirectory() as state, tempfile.TemporaryDirectory() as home:
            install = os.path.join(home, "camera")
            def remember(kind, text):
                events.append((kind, text))

            apply_package(state, _zip(install, "1"), "camera.zip", "install", "linux", lambda *_: "hello", remember)
        self.assertIn(("stage", "正在安装"), events)
        self.assertIn(("log", "hello"), events)

    def test_upgrade_restores_when_restart_fails(self):
        with tempfile.TemporaryDirectory() as state, tempfile.TemporaryDirectory() as home:
            install = os.path.join(home, "camera")

            def run(_directory, _script, args):
                if args == ["restart"]:
                    raise ProductError("down")
                return ""

            apply_package(state, _zip(install, "1"), "a.zip", "install", "linux", lambda *_: "")
            with self.assertRaises(ProductError) as caught:
                apply_package(state, _zip(install, "2"), "b.zip", "upgrade", "linux", run)
            self.assertEqual(str(caught.exception), "down")
            self.assertEqual(list_services(state)[0]["version"], "1")
            with open(os.path.join(install, "product.json"), "r", encoding="utf-8") as handle_file:
                self.assertIn('"version": "1"', handle_file.read())

    def test_upgrade_leaves_runtime_data_to_the_script(self):
        with tempfile.TemporaryDirectory() as state, tempfile.TemporaryDirectory() as home:
            install = os.path.join(home, "camera")
            apply_package(state, _zip(install, "1"), "a.zip", "install", "linux", lambda *_: "")
            data_file = os.path.join(install, "data", "keep.db")
            os.makedirs(os.path.dirname(data_file))
            with open(data_file, "w", encoding="utf-8") as handle_file:
                handle_file.write("secret")
            saw_previous = []

            def run(directory, _script, args):
                if args == ["install"]:
                    previous = os.path.join(directory + ".previous", "data", "keep.db")
                    if os.path.isfile(previous) and not os.path.exists(data_file):
                        with open(previous, "r", encoding="utf-8") as handle_file:
                            saw_previous.append(handle_file.read())
                return ""

            apply_package(state, _zip(install, "2"), "b.zip", "upgrade", "linux", run)
            self.assertEqual(saw_previous, ["secret"])
            self.assertFalse(os.path.exists(data_file))
            self.assertFalse(os.path.exists(install + ".previous"))

    def test_status_and_uninstall(self):
        with tempfile.TemporaryDirectory() as state, tempfile.TemporaryDirectory() as home:
            install = os.path.join(home, "camera")
            apply_package(state, _zip(install, "1"), "a.zip", "install", "linux", lambda *_: "")

            def run(_directory, _script, args):
                if args == ["status"]:
                    return "running"
                return ""

            self.assertEqual(run_action(state, "camera", "status", "linux", run), "running")
            run_action(state, "camera", "uninstall", "linux", run)
            self.assertEqual(list_services(state), [])

    def test_http_lists_services(self):
        with tempfile.TemporaryDirectory() as state, tempfile.TemporaryDirectory() as home:
            install = os.path.join(home, "camera")
            apply_package(state, _zip(install, "1"), "a.zip", "install", "linux", lambda *_: "")
            status, body, content = handle("GET", "/services", {}, b"", state)
            self.assertEqual(status, 200)
            self.assertEqual(content, "application/json")
            self.assertEqual(json.loads(body)["services"][0]["title"], "Camera")

    def test_global_record_is_merged_and_can_run(self):
        with tempfile.TemporaryDirectory() as state, tempfile.TemporaryDirectory() as home:
            install = os.path.join(home, "manual")
            os.makedirs(install)
            with open(os.path.join(install, "product.json"), "w", encoding="utf-8") as handle:
                json.dump({
                    "manifestVersion": 1,
                    "id": "manual",
                    "title": "Manual",
                    "version": "2",
                    "platforms": {"linux": {"serviceScript": "service.sh"}},
                }, handle)
            with open(os.path.join(install, "service.sh"), "w", encoding="utf-8") as handle:
                handle.write("echo ok\n")
            with open(os.path.join(self._services.name, "manual.json"), "w", encoding="utf-8") as handle:
                json.dump({
                    "productId": "manual",
                    "title": "Manual",
                    "version": "2",
                    "installDir": install,
                    "port": 9,
                    "healthPath": "/health",
                }, handle)
            services = list_services(state)
            self.assertEqual([item["productId"] for item in services], ["manual"])
            self.assertEqual(run_action(state, "manual", "status", "linux", lambda *_: "running"), "running")
            run_action(state, "manual", "uninstall", "linux", lambda *_: "")
            self.assertEqual(list_services(state), [])
            self.assertFalse(os.path.exists(os.path.join(self._services.name, "manual.json")))


if __name__ == "__main__":
    unittest.main()

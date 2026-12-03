import io
import json
import os
import queue
import shutil
import stat
import subprocess
import threading
import zipfile
from datetime import datetime, timezone

MAX_BYTES = 512 * 1024 * 1024
MANIFEST_FILE = "product.json"
_BAD = "包的内容不正确"


class ProductError(Exception):
    pass


def list_services(state_dir):
    return _merge(_load(state_dir), _load_global())


def apply_package(state_dir, data, zip_name, action, system=None, runner=None, emit=None):
    if action not in ("install", "upgrade"):
        raise ProductError("动作不正确")
    if not _begin(state_dir):
        raise ProductError("正在维护")
    try:
        return _apply_package(state_dir, data, zip_name, action, system, runner, emit)
    finally:
        _end(state_dir)


def _apply_package(state_dir, data, zip_name, action, system, runner, emit):
    system = system or _system()
    _emit(emit, "stage", "正在检查安装包")
    parsed = inspect(data, system)
    records = _load(state_dir)
    existing = _find(_merge(records, _load_global()), parsed["id"])
    if action == "install" and existing is not None:
        raise ProductError("已经安装")
    if action == "upgrade" and existing is None:
        raise ProductError("还没有安装")
    install_dir = _expand(parsed["defaultInstallDir"], parsed["id"])
    _emit(emit, "stage", "正在解压")
    staging = os.path.join(state_dir, "staging", parsed["id"])
    shutil.rmtree(staging, ignore_errors=True)
    try:
        extract(data, parsed["prefix"], staging)
        _missing(staging, parsed["validateFiles"])
        restore = _swap(staging, install_dir)
        try:
            _emit(emit, "stage", "正在更新" if action == "upgrade" else "正在安装")
            _invoke(runner, install_dir, parsed["script"], ["install"], "安装失败", emit)
            if action == "upgrade":
                _emit(emit, "stage", "正在重启")
                _invoke(runner, install_dir, parsed["script"], ["restart"], "执行失败", emit)
        except ProductError:
            restore()
            raise
    except ProductError:
        shutil.rmtree(staging, ignore_errors=True)
        raise
    except OSError:
        shutil.rmtree(staging, ignore_errors=True)
        raise ProductError("写不进去")
    now = datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")
    installed = now
    if existing and existing.get("installedAt"):
        installed = existing["installedAt"]
    record = {
        "productId": parsed["id"],
        "title": parsed["title"],
        "subtitle": parsed["subtitle"],
        "version": parsed["version"],
        "installDir": install_dir,
        "port": parsed["port"],
        "healthPath": parsed["healthPath"],
        "validateFiles": list(parsed["validateFiles"]),
        "lastZipName": zip_name,
        "installedAt": installed,
        "updatedAt": now,
    }
    if not record["port"]:
        record.pop("port")
    records = [item for item in records if item.get("productId") != parsed["id"]]
    records.append(record)
    try:
        _save(state_dir, records)
    except OSError:
        restore()
        raise ProductError("写不进去")
    shutil.rmtree(install_dir + ".previous", ignore_errors=True)
    return record


def run_action(state_dir, product_id, action, system=None, runner=None, emit=None):
    if action not in ("start", "stop", "restart", "status", "uninstall"):
        raise ProductError("动作不正确")
    if not _begin(state_dir):
        raise ProductError("正在维护")
    try:
        return _run_action(state_dir, product_id, action, system, runner, emit)
    finally:
        _end(state_dir)


def _run_action(state_dir, product_id, action, system, runner, emit):
    if action == "uninstall":
        _emit(emit, "stage", "正在检查安装包")
    records = _load(state_dir)
    existing = _find(_merge(records, _load_global()), product_id)
    if existing is None:
        raise ProductError("还没有安装")
    system = system or _system()
    path = os.path.join(existing["installDir"], MANIFEST_FILE)
    try:
        with open(path, "r", encoding="utf-8") as handle:
            raw = handle.read()
    except OSError:
        raise ProductError("校验文件缺失")
    names = set()
    for name in os.listdir(existing["installDir"]):
        path = os.path.join(existing["installDir"], name)
        if os.path.isfile(path):
            names.add(name)
    parsed = _parse(json.loads(raw), system, names)
    if action == "uninstall":
        _emit(emit, "stage", "正在卸载")
    output = _invoke(runner, existing["installDir"], parsed["script"], [action], "执行失败", emit)
    if action == "uninstall":
        _save(state_dir, [item for item in records if item.get("productId") != product_id])
        _remove_global(product_id)
    return output


def handle(method, path, headers, body, state_dir, system=None, runner=None):
    headers = {key.lower(): value for key, value in (headers or {}).items()}
    if path == "/services" and method == "GET":
        return 200, json.dumps({"services": list_services(state_dir)}, ensure_ascii=False).encode("utf-8"), "application/json"
    if path == "/services" and method == "POST":
        action = headers.get("x-mx-action", "")
        filename = headers.get("x-mx-filename") or "package.zip"
        try:
            record = apply_package(state_dir, body or b"", filename, action, system, runner)
        except ProductError as exc:
            return 400, (str(exc) + "\n").encode("utf-8"), "text/plain"
        return 200, json.dumps({"record": record}, ensure_ascii=False).encode("utf-8"), "application/json"
    if path == "/services/action" and method == "POST":
        try:
            req = json.loads((body or b"").decode("utf-8"))
            output = run_action(state_dir, str(req.get("id") or "").strip(), str(req.get("action") or "").strip(), system, runner)
        except (ProductError, ValueError, json.JSONDecodeError) as exc:
            text = str(exc) if isinstance(exc, ProductError) else "动作不正确"
            return 400, (text + "\n").encode("utf-8"), "text/plain"
        return 200, json.dumps({"output": output}, ensure_ascii=False).encode("utf-8"), "application/json"
    if path in ("/services", "/services/action"):
        return 405, b"method not allowed\n", "text/plain"
    return 0, b"", ""


def inspect(data, system):
    if not data or len(data) > MAX_BYTES:
        raise ProductError(_BAD)
    try:
        archive = zipfile.ZipFile(io.BytesIO(data))
    except zipfile.BadZipFile:
        raise ProductError(_BAD)
    with archive:
        total = 0
        chosen = None
        raw = None
        for info in archive.infolist():
            _safe(info.filename)
            if (info.external_attr >> 16) & 0o170000 == 0o120000:
                raise ProductError(_BAD)
            total += info.file_size
            if total > MAX_BYTES:
                raise ProductError(_BAD)
            base = info.filename.rsplit("/", 1)[-1]
            if base != MANIFEST_FILE or info.filename.endswith("/"):
                continue
            if chosen is None or info.filename.count("/") < chosen.count("/"):
                chosen = info.filename
                raw = archive.read(info)
        if chosen is None:
            raise ProductError("压缩包内未找到 " + MANIFEST_FILE)
        prefix = chosen.rsplit("/", 1)[0] + "/" if "/" in chosen else ""
        names = set()
        for info in archive.infolist():
            if not info.filename.startswith(prefix) or info.filename.endswith("/"):
                continue
            rel = info.filename[len(prefix):]
            if rel:
                names.add(rel)
    parsed = _parse(json.loads(raw.decode("utf-8")), system, names)
    parsed["prefix"] = prefix
    return parsed


def extract(data, prefix, dest):
    os.makedirs(dest, mode=0o755, exist_ok=True)
    root = os.path.realpath(dest)
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        for info in archive.infolist():
            if not info.filename.startswith(prefix) or info.filename.endswith("/"):
                continue
            rel = info.filename[len(prefix):]
            if not rel:
                continue
            target = os.path.realpath(os.path.join(dest, *rel.split("/")))
            if target != root and not target.startswith(root + os.sep):
                raise ProductError(_BAD)
            parent = os.path.dirname(target)
            if parent:
                os.makedirs(parent, exist_ok=True)
            with archive.open(info) as source, open(target, "wb") as output:
                shutil.copyfileobj(source, output)


def _parse(data, system, names):
    if not isinstance(data, dict):
        raise ProductError(_BAD)
    version = data.get("manifestVersion", 1)
    if version != 1:
        raise ProductError("不支持的 manifestVersion")
    product_id = str(data.get("id") or "").strip()
    title = str(data.get("title") or "").strip()
    missing = []
    if not product_id:
        missing.append("id")
    if not title:
        missing.append("title")
    if missing:
        raise ProductError(MANIFEST_FILE + " 缺少字段: " + ", ".join(missing))
    if "/" in product_id or "\\" in product_id or ".." in product_id:
        raise ProductError(_BAD)
    files = data.get("validateFiles") or ["index.html"]
    if not isinstance(files, list) or not files:
        files = ["index.html"]
    script = _script(data.get("platforms"), system)
    if not script or script not in names:
        raise ProductError("没有这个系统的维护脚本")
    _safe(script)
    health = str(data.get("healthPath") or "").strip() or "/"
    port = data.get("port") or 0
    try:
        port = int(port)
    except (TypeError, ValueError):
        port = 0
    if port < 0 or port > 65535:
        port = 0
    return {
        "id": product_id,
        "title": title,
        "subtitle": str(data.get("subtitle") or ""),
        "version": str(data.get("version") or ""),
        "port": port,
        "defaultInstallDir": str(data.get("defaultInstallDir") or ""),
        "healthPath": health,
        "validateFiles": [str(item) for item in files],
        "script": script,
    }


def _script(platforms, system):
    entry = {}
    if isinstance(platforms, dict) and isinstance(platforms.get(system), dict):
        entry = platforms[system]
    name = str(entry.get("serviceScript") or "").strip()
    if name:
        return name
    if system == "windows":
        return "service.bat"
    if system in ("linux", "darwin"):
        return "service.sh"
    return ""


def _safe(name):
    if not name or "\\" in name or name.startswith("/") or ":" in name or ".." in name.split("/"):
        raise ProductError(_BAD)


def _missing(directory, names):
    for name in names:
        path = os.path.join(directory, *name.split("/"))
        if not os.path.isfile(path):
            raise ProductError("校验文件缺失")


def _invoke(runner, directory, script, args, fallback, emit=None):
    try:
        if runner is None:
            output = _run(directory, script, args, emit)
        else:
            output = runner(directory, script, args)
            for line in (output or "").splitlines():
                _emit(emit, "log", line.strip())
    except ProductError:
        raise
    except Exception as exc:
        output = str(exc)
        text = (output or "").strip() or fallback
        raise ProductError(text[:500])
    return output or ""


def _run(directory, script, args, emit=None):
    if script.lower().endswith(".bat") or script.lower().endswith(".cmd"):
        command = ["cmd", "/c", " ".join([script] + list(args))]
    else:
        command = ["sh", script] + list(args)
    try:
        proc = subprocess.Popen(
            command,
            cwd=directory,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
        )
    except OSError as exc:
        raise ProductError(str(exc) or "执行失败")
    lines = []
    size = 0
    timeout = 600 if args == ["install"] else 60
    try:
        for raw in proc.stdout:
            line = raw.decode("utf-8", "replace").rstrip("\r\n")
            size += len(line) + 1
            if size <= 64 * 1024:
                lines.append(line)
                _emit(emit, "log", line)
        code = proc.wait(timeout=timeout)
    except subprocess.TimeoutExpired as exc:
        proc.kill()
        raise ProductError(str(exc) or "执行失败")
    text = "\n".join(lines)
    if code != 0:
        raise ProductError((text.strip() or "执行失败")[:500])
    return text


def open_stream(method, path, headers, body, state_dir, system=None, runner=None):
    headers = {key.lower(): value for key, value in (headers or {}).items()}
    if path == "/services" and method == "POST":
        action = headers.get("x-mx-action", "")
        filename = headers.get("x-mx-filename") or "package.zip"

        def work(emit):
            apply_package(state_dir, body or b"", filename, action, system, runner, emit)

        return _stream(work)
    if path == "/services/action" and method == "POST":
        try:
            req = json.loads((body or b"").decode("utf-8"))
            action = str(req.get("action") or "").strip()
            product_id = str(req.get("id") or "").strip()
        except (ValueError, json.JSONDecodeError):
            action = ""
            product_id = ""
        if action != "uninstall":
            return None

        def work(emit):
            if not product_id and action != "uninstall":
                raise ProductError("动作不正确")
            run_action(state_dir, product_id, action or "uninstall", system, runner, emit)

        return _stream(work)
    return None


def _stream(work):
    events = queue.Queue()

    def emit(kind, text):
        events.put(json.dumps({kind: text}, ensure_ascii=False) + "\n")

    def run():
        try:
            work(emit)
            events.put(json.dumps({"ok": True}, ensure_ascii=False) + "\n")
        except ProductError as exc:
            events.put(json.dumps({"error": str(exc)}, ensure_ascii=False) + "\n")
        finally:
            events.put(None)

    threading.Thread(target=run, daemon=True).start()
    return events


_busy_guard = threading.Lock()
_busy = {}


def _begin(state_dir):
    with _busy_guard:
        lock = _busy.get(state_dir)
        if lock is None:
            lock = threading.Lock()
            _busy[state_dir] = lock
    return lock.acquire(False)


def _end(state_dir):
    with _busy_guard:
        lock = _busy[state_dir]
    lock.release()


def _emit(emit, kind, text):
    if emit is not None and text:
        emit(kind, text)


def _swap(staging, dest):
    previous = dest + ".previous"
    shutil.rmtree(previous, ignore_errors=True)
    had = os.path.isdir(dest)
    if had:
        os.rename(dest, previous)
    parent = os.path.dirname(dest)
    if parent:
        os.makedirs(parent, exist_ok=True)

    def restore():
        shutil.rmtree(dest, ignore_errors=True)
        if had and os.path.isdir(previous):
            os.rename(previous, dest)

    try:
        os.rename(staging, dest)
    except OSError:
        shutil.copytree(staging, dest)
        shutil.rmtree(staging, ignore_errors=True)
    return restore


def _expand(directory, product_id):
    directory = (directory or "").strip()
    home = os.path.expanduser("~")
    if directory in ("", "~"):
        return home if directory == "~" else os.path.join(home, product_id)
    if directory.startswith("~/") or directory.startswith("~\\"):
        return os.path.join(home, directory[2:])
    return directory


def _system():
    import platform

    names = {"Linux": "linux", "Darwin": "darwin", "Windows": "windows"}
    return names.get(platform.system(), platform.system().lower())


def _records_path(state_dir):
    return os.path.join(state_dir, "data", "install-records.json")


def _load(state_dir):
    path = _records_path(state_dir)
    try:
        with open(path, "r", encoding="utf-8") as handle:
            data = json.load(handle)
    except (OSError, json.JSONDecodeError):
        return []
    records = data.get("records") if isinstance(data, dict) else None
    return records if isinstance(records, list) else []


def _save(state_dir, records):
    path = _records_path(state_dir)
    os.makedirs(os.path.dirname(path), mode=0o750, exist_ok=True)
    records = sorted(records, key=lambda item: item.get("title") or item.get("productId") or "")
    body = json.dumps({"records": records}, ensure_ascii=False, indent=2) + "\n"
    descriptor = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
        handle.write(body)
    os.chmod(path, stat.S_IRUSR | stat.S_IWUSR)


def _services_dir():
    root = os.environ.get("MXONEPEER_SERVICES_DIR")
    if root:
        return root
    return os.path.join(os.path.expanduser("~"), ".mxonepeer", "services")


def _load_global():
    directory = _services_dir()
    try:
        names = os.listdir(directory)
    except OSError:
        return []
    records = []
    for name in names:
        if not name.endswith(".json"):
            continue
        product_id = name[:-5]
        if not _valid_id(product_id):
            continue
        path = os.path.join(directory, name)
        try:
            with open(path, "r", encoding="utf-8") as handle:
                record = json.load(handle)
        except (OSError, json.JSONDecodeError):
            continue
        if not isinstance(record, dict) or record.get("productId") != product_id:
            continue
        records.append(record)
    return records


def _remove_global(product_id):
    if not _valid_id(product_id):
        return
    try:
        os.remove(os.path.join(_services_dir(), product_id + ".json"))
    except OSError:
        pass


def _merge(node_records, global_records):
    merged = []
    index = {}
    for record in node_records:
        product_id = record.get("productId")
        if not _valid_id(product_id):
            continue
        index[product_id] = len(merged)
        merged.append(dict(record))
    for record in global_records:
        product_id = record.get("productId")
        if not _valid_id(product_id):
            continue
        if product_id not in index:
            index[product_id] = len(merged)
            merged.append(dict(record))
            continue
        merged[index[product_id]] = _fill(dict(record), merged[index[product_id]])
    return merged


def _fill(primary, fallback):
    for key, value in fallback.items():
        current = primary.get(key)
        if current in (None, "", [], 0):
            primary[key] = value
    return primary


def _valid_id(product_id):
    if not product_id or not isinstance(product_id, str):
        return False
    for char in product_id:
        if not (char.isalnum() or char in "_-"):
            return False
    return True


def _find(records, product_id):
    for item in records:
        if item.get("productId") == product_id:
            return item
    return None

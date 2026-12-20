"""Launch packaged builds against disposable SQLite storage and a loopback metrics server."""
import contextlib
import http.server
import json
import os
from pathlib import Path
import plistlib
import sqlite3
import subprocess
import sys
import tempfile
import threading
import time
import uuid

from release_version import release_version

project = Path(__file__).resolve().parents[1]
candidate = project / "dist/QuotaBar.app"
previous = Path(sys.argv[1]).resolve() if len(sys.argv) == 2 else candidate
profile = str(uuid.uuid4()).upper()


def require(ok, message):
    if not ok:
        raise SystemExit(message)


if previous.resolve() != candidate.resolve():
    old = plistlib.loads((previous / "Contents/Info.plist").read_bytes())
    new = plistlib.loads((candidate / "Contents/Info.plist").read_bytes())
    require(int(new["CFBundleVersion"]) > int(old["CFBundleVersion"]),
            "Upgrade rehearsal requires a higher candidate build number")


class Metrics(http.server.BaseHTTPRequestHandler):
    output = 11
    requests = 0
    last_request = 0.0

    def do_GET(self):
        Metrics.last_request = time.time()
        Metrics.requests += 1
        if self.path != "/metrics" or self.output is None:
            self.send_response(503)
            self.send_header("Retry-After", "65")
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        body = f"llamacpp:tokens_predicted_total {self.output}\nllamacpp:prompt_tokens_total 8\n".encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


@contextlib.contextmanager
def launch(app, crash=False, live=False):
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    require(info["CFBundleIdentifier"] == "local.quotabar.desktop" and not info.get("SUFeedURL"),
            "Use a standalone QuotaBar build")
    print("Launching", release_version(info), flush=True)
    env = dict(PATH="/usr/bin:/bin:/usr/sbin:/sbin", HOME=str(home), CFFIXED_USER_HOME=str(home),
               TMPDIR=str(home) + "/", NO_PROXY="127.0.0.1")
    with (home / "launch.log").open("ab") as log:
        child = subprocess.Popen([app / "Contents/MacOS/QuotaBar", "-mini", "YES",
                                  "-detectLogins", "NO", "-rapidLocal", "YES" if live else "NO",
                                  "-continuousLive", "YES" if live else "NO"], env=env, stdout=log, stderr=log)
        try:
            yield child
        finally:
            if child.poll() is None:
                child.kill() if crash else child.terminate()
                try:
                    child.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    child.kill()
                    child.wait()


@contextlib.contextmanager
def connection():
    with contextlib.closing(sqlite3.connect(db.as_uri() + "?mode=rw", uri=True, timeout=1)) as conn:
        with conn:
            yield conn


def wait(child, query, timeout=25):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        require(child.poll() is None, "App exited unexpectedly")
        if db.is_file():
            try:
                with connection() as conn:
                    if conn.execute(query).fetchone()[0]:
                        return
            except sqlite3.OperationalError:
                pass
        time.sleep(0.2)
    raise SystemExit("Timed out waiting for " + query)


def observe(app, output, count, crash=False, failures=0):
    Metrics.output = output
    with connection() as conn:
        conn.execute("UPDATE sync_state SET due=0, blocked=NULL")
    with launch(app, crash) as child:
        if failures:
            wait(child, f"SELECT count(*) FROM sync_state WHERE failures={failures} AND error IS NOT NULL")
        else:
            wait(child, f"SELECT (SELECT count(*) FROM reading)={count} AND EXISTS "
                        "(SELECT 1 FROM sync_state WHERE failures=0 AND error IS NULL AND success IS NOT NULL)")
    with connection() as conn:
        require(conn.execute("PRAGMA integrity_check").fetchone() == ("ok",), "Database damage")
        require(not conn.execute("PRAGMA foreign_key_check").fetchall(), "Broken references")
        require(conn.execute("SELECT count(*) FROM reading").fetchone()[0] == count, "History changed")
        rows = [json.loads(r[0]) for r in conn.execute(
            "SELECT r.data FROM series_head h JOIN reading r ON h.reading=r.id")]
        require(len(rows) == 2 and all(r["account"] == profile for r in rows), "Wrong snapshot")
        require({r["metric"]: r["used"] for r in rows} ==
                {"Input tokens": 8, "Output tokens": 11 if failures else output}, "Incorrect current usage")
        require(json.loads(conn.execute("SELECT data FROM account").fetchone()[0]) == account,
                "Account settings changed")


with tempfile.TemporaryDirectory() as directory, http.server.HTTPServer(("127.0.0.1", 0), Metrics) as server:
    home = Path(directory).resolve()
    db = home / "Library/Application Support/QuotaBar/usage.sqlite"
    account = dict(id=profile, product="OpenAI compatible", name="Beta fixture", email="", identity="",
                   group="", color="Indigo", tier="", endpoint=f"http://127.0.0.1:{server.server_port}",
                   interval=15, automatic=True, pinned=True, enabled=True, alerts=False, thresholds="90")
    threading.Thread(target=server.serve_forever, daemon=True).start()
    with launch(previous) as child:
        wait(child, "SELECT count(*) FROM grdb_migrations WHERE identifier='seriesHeads'")
    with connection() as conn:
        conn.execute("INSERT INTO account VALUES(?,0,NULL,?)", (profile, json.dumps(account).encode()))
    observe(previous, 11, 2, crash=True)
    observe(candidate, None, 2, failures=1)
    # A relaunch during backoff must leave the saved error and the last readings intact.
    with connection() as conn:
        deadline = conn.execute("SELECT max(due, blocked) FROM sync_state").fetchone()[0]
        require(deadline > time.time(), "Missing retry deadline")
    before = Metrics.requests
    with launch(candidate) as child:
        for _ in range(60):
            require(child.poll() is None, "App quit during retry check")
            if subprocess.run(["/usr/sbin/lsof", "-a", "-p", str(child.pid), str(db)],
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0:
                break
            time.sleep(0.2)
        else:
            raise SystemExit("App did not open isolated storage")
        time.sleep(2)
        require(child.poll() is None and Metrics.requests == before, "Retry deadline ignored")
        with connection() as conn:
            require(conn.execute("SELECT max(due, blocked),failures FROM sync_state").fetchone() == (deadline, 1),
                    "Retry state changed during restart")
    # HTTP 200 with unusable counters must preserve both previous series.
    observe(candidate, "12.5", 2, failures=2)
    observe(candidate, "16\nllamacpp:tokens_predicted_total 16", 2, failures=3)
    observe(candidate, 23, 4)
    observe(candidate, 0, 6)
    if os.getenv("QB_LIVE_RECOVERY") == "1":
        # Only the first poll is forced. Subsequent polls use the production scheduler.
        Metrics.output = 31
        with connection() as conn:
            conn.execute("UPDATE sync_state SET due=0")
        with launch(candidate, live=True) as child:
            wait(child, "SELECT count(*)=8 FROM reading")
            with connection() as conn:
                first = conn.execute("SELECT success FROM sync_state").fetchone()[0]
            wait(child, f"SELECT success>{first} FROM sync_state")
            with connection() as conn:
                require(conn.execute("SELECT count(*) FROM reading").fetchone() == (8,),
                        "Unchanged live metrics duplicated history")
            Metrics.output = None
            wait(child, "SELECT failures=1 AND error IS NOT NULL FROM sync_state")
            before = Metrics.requests
            with connection() as conn:
                deadline = conn.execute("SELECT max(due, blocked) FROM sync_state").fetchone()[0]
                require(deadline - time.time() > 45, "Missing live backoff")
            Metrics.output = 47
            wait(child, "SELECT failures=0 AND error IS NULL "
                        "AND (SELECT count(*) FROM reading)=10 FROM sync_state", timeout=100)
            with connection() as conn:
                success = conn.execute("SELECT success FROM sync_state").fetchone()[0]
                require(success >= deadline and Metrics.last_request >= deadline and Metrics.requests == before + 1,
                        "Live retry ran early or made duplicate requests")
                heads = [json.loads(row[0]) for row in conn.execute(
                    "SELECT r.data FROM series_head h JOIN reading r ON h.reading=r.id")]
                require(len(heads) == 2 and all(r["account"] == profile for r in heads)
                        and {r["metric"]: r["used"] for r in heads} ==
                        {"Input tokens": 8, "Output tokens": 47}, "Live retry saved wrong usage")
            print("Live polling, deduplication and automatic recovery after backoff verified.")
    server.shutdown()
    print("History, account identity, pins, crash recovery, outage, retry deadline, malformed and duplicate responses, fresh readings and counter reset verified.")

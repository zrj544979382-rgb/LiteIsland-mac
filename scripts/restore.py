"""Recover a stopped workspace or daily snapshot into a NEW directory only."""
import argparse
import fcntl
import json
import os
from pathlib import Path
import sqlite3

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("source", type=Path)
parser.add_argument("destination", type=Path)
args = parser.parse_args()
src = args.source.resolve(strict=True)
root = src.parent.parent if src.parent.name == "daily" else src.parent
os.umask(0o077)
with (root / "instance.lock").open("a") as lock:
    fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    with sqlite3.connect(src.as_uri()+"?mode=ro", uri=True) as old:
        if (old.execute("PRAGMA quick_check").fetchall() != [("ok",)] or
                old.execute("PRAGMA user_version").fetchone() != (1,) or
                old.execute("SELECT count(*) FROM workspace WHERE slot=1").fetchone() != (1,)):
            raise SystemExit("备份无效")
        args.destination.mkdir(mode=0o700)
        target = args.destination / "workspace.sqlite"
        with sqlite3.connect(target) as new:
            old.backup(new)
            if new.execute("SELECT 1 FROM sqlite_master WHERE name='sync_session'").fetchone():
                new.execute("DELETE FROM sync_session")
                new.execute("DELETE FROM outbox")
            payload = json.loads(new.execute("SELECT payload FROM workspace WHERE slot=1").fetchone()[0])
            island = payload.get("island")
            if island:
                island.pop("ideaSync", None)
                island.pop("awardSync", None)
                island.pop("tagsProvider", None)
                daily = island.get("daily") or {}
                daily.pop("provider", None)
                daily.pop("recognizer", None)
                new.execute("UPDATE workspace SET payload=? WHERE slot=1", (json.dumps(payload,ensure_ascii=False,separators=(",",":")),))
            if new.execute("PRAGMA quick_check").fetchall() != [("ok",)]:
                raise SystemExit("恢复校验失败")
            print("restored tasks",new.execute("SELECT count(*) FROM tasks").fetchone()[0])
        (args.destination / "sqlite.active").touch()

"""Isolated black-box tests of CLI and a real running app. Never use production state."""
import datetime
import fcntl
import json, sqlite3
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import uuid
from contextlib import contextmanager

base = Path(__file__).resolve().parents[1]
cli = base / "scripts/tasks.py"
exe = base / ".build/LiteIsland.app/Contents/MacOS/NotchTodo"
assert cli.is_file(), "missing local task CLI"
checks = 0

def check(value, label):
    global checks
    if not value:
        raise AssertionError(label)
    checks += 1
    print("PASS", label)

@contextmanager
def running():
    app = subprocess.Popen([exe], env=env)
    try:
        time.sleep(1.1)
        assert app.poll() is None
        yield
    finally:
        if app.poll() is None:
            app.terminate()
        app.wait(timeout=5)

def call(action, expected=True, **kwargs):
    proc = subprocess.run([sys.executable, cli], input=json.dumps(dict(action=action, **kwargs)),
                          capture_output=True, text=True, env=env, timeout=9)
    result = json.loads(proc.stdout)
    assert (proc.returncode == 0) == expected == result["ok"], (action, result)
    return result

with tempfile.TemporaryDirectory(prefix="007-bridge-") as root:
    env = dict(os.environ, NOTCHTODO_DATA_DIR=root)
    state = Path(root) / "workspace.sqlite"
    def data():
        with sqlite3.connect(state) as db:
            result=json.loads(db.execute("SELECT payload FROM workspace").fetchone()[0])
            result["items"]=[json.loads(x[0]) for x in db.execute("SELECT payload FROM tasks ORDER BY pos")]
            return result
    def seed(saved):
        with sqlite3.connect(state) as db:
            db.execute("UPDATE workspace SET payload=?", (json.dumps(dict(saved,items=[])),))
            db.execute("UPDATE tasks SET payload=?", (json.dumps(saved["items"][0]),))
    uid = str(uuid.uuid4())
    task = dict(title="确认演示范围", id=uid, priority="P0", context="隔离背景")
    stale = {"nonce":str(uuid.uuid4()),"issued":time.time()-10,
             "command":dict(action="add",**task)}
    claimed = Path(root)/"processing.json"
    claimed.write_text(json.dumps(stale))
    with running():
        check(not claimed.exists(), "no stale replay after crash")
        (Path(root)/"request.json").write_text(json.dumps(stale))
        time.sleep(.65)
        check(not json.loads((Path(root)/"result.json").read_text())["ok"] and not data()["items"],
              "expired request rejected")
        with (Path(root)/"command.lock").open("a+b") as lock:
            fcntl.flock(lock,fcntl.LOCK_EX)
            check("正在执行" in call("list",False)["error"],"exclusive client")
        check(call("list")["items"] == [], "starts empty")
        call("add", **task)
        first = call("list")["items"][0]
        check(first["id"].lower() == uid and "context" not in first and first["priority"]=="P0"
              and first["due"]==datetime.date.today().isoformat(), "live add, redaction, default day")
        call("add", **task)
        original = state.read_bytes()
        for invalid in [dict(title="不同"),dict(status="done"),dict(priority="P3"),
                        dict(kind="foo"),dict(due="2026-02-30"),dict(title="  "),dict(title="a"*201),
                        dict(title=None),dict(title=123),dict(sourceNoteID=uid)]:
            call("add", False, **{**task, **invalid})
        check(len(data()["items"]) == 1 and state.read_bytes()==original,"retries, collision, invalid fields preserve bytes")
        call("edit", id=uid, version=first["version"], title="改标题", kind="reply", due="none")
        item = data()["items"][0]
        check(item["title"]=="改标题" and item["priority"]==0 and item["context"]=="隔离背景"
              and item.get("dueDay") is None and item["kind"]=="reply","patch preserves unrelated fields")
        now = call("list")["items"][0]["version"]
        original = state.read_bytes()
        call("edit",False,id=uid,version=first["version"],priority="P2")
        call("edit",False,id=uid,version=now)
        call("edit",False,id=uid,version=now,status="done")
        call("delete",False,id=uid)
        check(state.read_bytes()==original,"stale, empty, status and delete refused")
        state.rename(state.with_suffix(".hold"))
        state.mkdir()
        try:
            call("edit",False,id=uid,version=now,title="不能落盘")
            check(call("list")["items"][0]["title"]=="改标题","disk failure not published")
        finally:
            state.rmdir()
            state.with_suffix(".hold").rename(state)
    call("add",False,id=str(uuid.uuid4()),title="离线不排队")
    check(not (Path(root)/"request.json").exists(),"offline no queued request")
    saved=data()
    saved["draft"]["title"]="新建草稿"
    saved["edit"]={"id":uid,"fields":dict(saved["draft"],open=True,title="本人修改中")}
    seed(saved)
    with running():
        check(len(call("list")["items"])==1, "cold persisted")
        call("edit",False,id=uid,version=now,title="不能覆盖")
        check(data()==saved, "edit protection")
    del saved["edit"]
    saved["items"][0]["status"]="done"
    seed(saved)
    with running():
        call("edit",False,id=uid,version=now,title="已处理")
        check(not call("list")["items"] and data()==saved,"completed cannot be changed")
print("BRIDGE_RESULT executed=%d failed=0"%checks)

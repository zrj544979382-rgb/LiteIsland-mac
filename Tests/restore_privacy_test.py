import json, sqlite3, subprocess, sys, tempfile
from pathlib import Path

with tempfile.TemporaryDirectory() as folder:
    root = Path(folder)
    src = root / "workspace.sqlite"
    island = {"ideas":["keep"], "draft":"keep","ideaSync":{"pending":["private"]},"awardSync":{"pending":["private"]},
              "tagsProvider":{}, "daily":{"groups":["keep"],"provider":{},"recognizer":{}}}
    with sqlite3.connect(src) as db:
        db.executescript("PRAGMA user_version=1; CREATE TABLE workspace(slot INTEGER,payload TEXT); CREATE TABLE tasks(id TEXT);")
        db.execute("INSERT INTO workspace VALUES(1,?)",(json.dumps({"island":island}),))
    subprocess.run([sys.executable,Path(__file__).resolve().parents[1]/"scripts/restore.py",src,root/"new"],check=True)
    with sqlite3.connect(root/"new/workspace.sqlite") as db:
        result=json.loads(db.execute("SELECT payload FROM workspace").fetchone()[0])
        assert result=={"island":{"ideas":["keep"],"draft":"keep","daily":{"groups":["keep"]}}}
    print("PASS restored content without automation permissions")

#!/usr/bin/env python3
"""One local JSON transaction on stdin. Only the running app writes its workspace."""
import fcntl
import json
import os
from pathlib import Path
import sys
import time
import uuid

ROOT = Path(os.environ.get("NOTCHTODO_DATA_DIR") or
            Path.home() / "Library/Application Support/LiteIsland")

def send(command):
    if not isinstance(command, dict) or command.get("action") not in ("list", "add", "edit", "award.list", "award.add", "award.advance"):
        raise ValueError("仅支持 list、add、edit、award.list、award.add、award.advance")
    if any(not isinstance(value, str) for value in command.values()):
        raise ValueError("所有字段须为字符串")
    if not ROOT.is_dir() or ROOT.is_symlink():
        raise ValueError("请先打开日常版待我处理")
    with (ROOT / "instance.lock").open("rb") as instance, (ROOT / "command.lock").open("a+b") as client:
        try:
            fcntl.flock(client, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise ValueError("另一条任务请求正在执行，请稍后重试")
        try:
            fcntl.flock(instance, fcntl.LOCK_SH | fcntl.LOCK_NB)
        except BlockingIOError:
            pass
        else:
            raise ValueError("日常版未运行，没有排队")
        nonce = str(uuid.uuid4())
        request = ROOT / "request.json"
        result = ROOT / "result.json"
        temp = ROOT / ("command-" + nonce + ".tmp")
        raw = json.dumps(dict(nonce=nonce, issued=time.time(), command=command),
                         ensure_ascii=False).encode("utf-8")
        if len(raw) > 65536:
            raise ValueError("请求超过 64 KiB")
        result.unlink(missing_ok=True)
        try:
            with temp.open("xb") as out:
                out.write(raw)
            os.replace(temp, request)
            deadline = time.monotonic() + 6
            while time.monotonic() < deadline:
                time.sleep(.05)
                if result.is_file() and not result.is_symlink():
                    reply = json.loads(result.read_bytes())
                    if reply.pop("nonce", None) == nonce:
                        result.unlink(missing_ok=True)
                        return reply
            raise ValueError("请求超时，结果不确定，请先 list 核对 ID")
        finally:
            temp.unlink(missing_ok=True)
            request.unlink(missing_ok=True)

def main():
    os.umask(0o077)
    try:
        raw = sys.stdin.buffer.read(65537)
        if len(raw)>65536:
            raise ValueError("输入超过 64 KiB")
        reply = send(json.loads(raw))
    except (OSError, ValueError, RecursionError) as error:
        reply = dict(ok=False,error=str(error))
    print(json.dumps(reply, ensure_ascii=False))
    return 0 if reply.get("ok") is True else 1

if __name__=="__main__":
    sys.exit(main())

"""Canonical command/completion/context smoke, using one disposable synthetic session."""
from collections import deque
import json
from pathlib import Path
import queue
import subprocess
import threading
import time
import uuid


def main():
    root = Path(__file__).resolve().parents[1]
    command = json.loads(subprocess.check_output([
        str(Path.home() / ".local/bin/hermes"), "--print-runtime-command", "--module", "types", "--",
        str(root / "Hermac/Resources/hermac_bridge.py")]))
    command[command.index("-c") + 1] += ";runpy.run_path(sys.argv[1], run_name='__main__')"
    child = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                             stderr=subprocess.DEVNULL, text=True)
    frames, events = queue.Queue(), deque()

    def pump():
        for line in child.stdout:
            frames.put(json.loads(line))
        frames.put(None)
    threading.Thread(target=pump, daemon=True).start()
    sequence = 0

    def read():
        frame = frames.get(timeout=120)
        if frame is None:
            raise RuntimeError("Bridge exited")
        return frame

    def rpc(method, **params):
        nonlocal sequence
        sequence += 1
        request_id = sequence
        child.stdin.write(json.dumps({"jsonrpc": "2.0", "id": request_id,
                                      "method": method, "params": params}) + "\n")
        child.stdin.flush()
        while True:
            frame = read()
            if frame.get("id") == request_id:
                if "error" in frame:
                    raise RuntimeError(str(frame["error"]))
                return frame["result"]
            if frame.get("method") == "event":
                events.append(frame["params"])

    sid = None
    try:
        while read().get("params", {}).get("type") != "bridge.ready":
            pass
        catalog = rpc("commands.catalog")
        assert any(pair[0] == "/resume" for pair in catalog["pairs"])
        completion = rpc("complete.slash", text="/res")
        assert completion["replace_from"] == 1
        assert any(item["display"] == "/resume" for item in completion["items"])
        print("Native catalog and /res completion: PASS", flush=True)

        snapshot = rpc("session.create", source="gui", title="Hermac 命令测试 " + uuid.uuid4().hex[:8],
                       reasoning="none", toolsets=[], max_turns=1, accept_hooks=False,
                       request_id=str(uuid.uuid4()))
        sid = snapshot["session_id"]
        for name in ("status", "context", "usage", "help", "version"):
            result = rpc("slash.exec", session_id=sid, command="/" + name)
            assert result["type"] == "exec" and result.get("output")
        print("Native status/context/usage/help/version execution: PASS", flush=True)
        rpc("slash.exec", session_id=sid, command="/reasoning low")
        assert rpc("session.resume", session_id=sid, omit_messages=True)["info"]["reasoning_effort"] == "low"
        rpc("slash.exec", session_id=sid, command="/reasoning none")
        print("Native reasoning command persistence: PASS", flush=True)

        visible, api_text = "命令：/hermac-synthetic-command", "Reply with only the word OK."
        rpc("prompt.submit", session_id=sid, input_id=str(uuid.uuid4()), text=visible, api_text=api_text)
        deadline = time.monotonic() + 120
        while time.monotonic() < deadline:
            event = events.popleft() if events else read().get("params", {})
            if event.get("session_id") == sid and event.get("type") == "message.complete":
                assert event.get("payload", {}).get("status") != "error"
                break
        else:
            raise RuntimeError("Synthetic prompt timed out")
        snapshot = rpc("session.resume", session_id=sid, display_projection=True)
        users = [row for row in snapshot["display_messages"] if row["role"] == "user"]
        assert len(users) == 1
        assert (users[0].get("display_content") or users[0].get("text") or users[0].get("content")) == visible
        assert api_text not in json.dumps(snapshot["display_messages"])
        rows = rpc("hermac.conversations", limit=200)["sessions"]
        assert next(row for row in rows if row["session_id"] == sid)["turn_count"] == 1
        stats = rpc("session.stats", session_id=sid)
        assert stats["context_tokens"] > 0 and stats["context_length"] > 0
        print("Visible/API prompt separation, logical turn count and context stats: PASS", flush=True)
    finally:
        if sid:
            snapshot = rpc("session.resume", session_id=sid, omit_messages=True)
            if snapshot.get("running"):
                rpc("session.interrupt", session_id=sid, execution_generation=snapshot["execution_generation"])
                deadline = time.monotonic() + 30
                while snapshot.get("running") and time.monotonic() < deadline:
                    time.sleep(.2)
                    snapshot = rpc("session.resume", session_id=sid, omit_messages=True)
                assert not snapshot.get("running"), "Own test run still stopping"
            rpc("session.mutate", session_id=sid, operation="delete", payload={}, request_id=str(uuid.uuid4()),
                expected_revision=snapshot["revision"], expected_generation=snapshot["execution_generation"])
            print("Own synthetic session deleted: PASS", flush=True)
        child.stdin.close()
        try:
            child.wait(timeout=5)
        except subprocess.TimeoutExpired:
            child.terminate()
            child.wait(timeout=5)


if __name__ == "__main__":
    main()

"""Transport contract tests; no Hermes imports, credentials or personal state."""
import asyncio
import importlib.util
import json
from pathlib import Path
import unittest


SPEC = importlib.util.spec_from_file_location(
    "hermac_bridge", Path(__file__).parents[1] / "Hermac/Resources/hermac_bridge.py")
bridge = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(bridge)


class FakeSocket:
    def __init__(self):
        self.frames = []

    async def send(self, raw):
        self.frames.append(json.loads(raw))


class FakeClient:
    def __init__(self):
        self.websocket = FakeSocket()
        self.calls = []

    async def rpc(self, method, **params):
        self.calls.append((method, params))
        return {"sessions": [{"session_id": "sample", "title": "测试"}]}


class BridgeTests(unittest.IsolatedAsyncioTestCase):
    async def test_combined_conversation_list_counts_each_local_session_once(self):
        class ListingClient(FakeClient):
            async def rpc(self, method, **params):
                self.calls.append((method, params))
                if params["scope"] == "stored":
                    return {"sessions": [
                        {"id": "alpha", "source": "gui", "message_count": 88, "started_at": 10},
                        {"session_id": "qq", "source": "qq", "message_count": 30},
                        {"session_id": "tool", "source": "tool", "hidden": True},
                        {"session_id": "hidden", "source": "gui", "hidden": True}]}
                return {"sessions": [
                    {"session_id": "alpha", "source": "gui", "message_count": 90, "started_at": 10, "running": True},
                    {"session_id": "beta", "source": "cli", "message_count": 2, "started_at": 20}]}

        requests = []
        def count_reader(rows):
            requests.append([row["session_id"] for row in rows])
            return {"alpha": 4, "beta": 1}

        client = ListingClient()
        result = await bridge.list_conversations(client, count_reader=count_reader)
        self.assertEqual(requests, [["beta", "alpha"]])
        self.assertEqual([row["turn_count"] for row in result["sessions"]], [1, 4])
        self.assertTrue(result["sessions"][1]["running"])
        self.assertEqual(len(client.calls), 2)

    async def test_unavailable_turn_count_never_reuses_raw_message_count(self):
        class ListingClient(FakeClient):
            async def rpc(self, method, **params):
                return {"sessions": [{"session_id": "alpha", "source": "gui", "message_count": 90}]}

        def unavailable(_):
            raise OSError("unavailable")

        result = await bridge.list_conversations(ListingClient(), count_reader=unavailable)
        self.assertEqual(len(result["sessions"]), 1)
        self.assertNotIn("turn_count", result["sessions"][0])

    async def test_preserves_request_identity_and_unicode_payload(self):
        client, output = FakeClient(), []
        await bridge.forward_request(client, {
            "jsonrpc": "2.0", "id": 42, "method": "session.list",
            "params": {"scope": "stored"}}, output.append)
        self.assertEqual(client.calls, [("session.list", {"_timeout": 120, "scope": "stored"})])
        self.assertEqual(output[0]["id"], 42)
        self.assertEqual(output[0]["result"]["sessions"][0]["title"], "测试")

    async def test_server_request_response_is_forwarded_without_agent_call(self):
        client, output = FakeClient(), []
        frame = {"jsonrpc": "2.0", "id": "srq-9", "result": {"choice": "deny"}}
        await bridge.forward_request(client, frame, output.append)
        self.assertEqual(client.websocket.frames, [frame])
        self.assertEqual(client.calls, [])
        self.assertEqual(output, [])

    async def test_rpc_refusal_keeps_code_data_and_request_identity(self):
        class Refusal(ValueError):
            code = 4001
            data = {"reason": "stale_revision"}

        class RefusingClient(FakeClient):
            async def rpc(self, method, **params):
                raise Refusal("stale_revision")

        output = []
        await bridge.forward_request(RefusingClient(), {
            "id": 7, "method": "session.mutate", "params": {}}, output.append)
        self.assertEqual(output, [{"jsonrpc": "2.0", "id": 7, "error": {
            "code": 4001, "message": "stale_revision", "data": {"reason": "stale_revision"}}}])


if __name__ == "__main__":
    unittest.main()

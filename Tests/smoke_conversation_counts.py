"""Real Hermes prompt-index counts in disposable stores; no personal state or model calls."""
import importlib.util
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

SPEC = importlib.util.spec_from_file_location(
    "hermac_bridge_counts", Path(__file__).parents[1] / "Hermac/Resources/hermac_bridge.py")
bridge = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(bridge)


class ConversationCountSmokeTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="hermac-counts-")
        self.addCleanup(self.temp.cleanup)
        self.home = Path(self.temp.name)
        self.environment = patch.dict(os.environ, {"HERMES_HOME": str(self.home)})
        self.environment.start()
        self.addCleanup(self.environment.stop)
        # This standalone store test borrows the already installed dependencies;
        # importing a library must not provision another runtime for its temp home.
        self.launch = patch("hermes_cli.venv_sync.prepare_launch", return_value=None)
        self.launch.start()
        self.addCleanup(self.launch.stop)
        import hermes_state
        self.path = patch.object(hermes_state, "DEFAULT_DB_PATH", self.home / "state.db")
        self.path.start()
        self.addCleanup(self.path.stop)
        self.db = hermes_state.SessionDB(db_path=self.home / "state.db")
        self.addCleanup(self.db.close)
        self.db.create_session("rounds", source="gui")

    def test_multiple_thinking_tool_and_answer_rows_count_as_one_question(self):
        self.db.append_messages_batch("rounds", [
            {"role": "user", "content": "First question", "timestamp": 10},
            {"role": "assistant", "content": "Checking", "reasoning": "Thought"},
            {"role": "tool", "content": "Tool output", "tool_call_id": "call-1"},
            {"role": "assistant", "content": "More checking"},
            {"role": "assistant", "content": "Final answer"},
            {"role": "user", "content": "Second question", "timestamp": 20},
            {"role": "assistant", "content": "Second answer"}])
        self.assertEqual(bridge.read_turn_counts([{"session_id": "rounds"}]), {"rounds": 2})

    def test_compacted_copies_hidden_rows_and_handoffs_are_not_extra_rounds(self):
        from agent.context_compressor import COMPRESSION_CONTINUATION_USER_CONTENT, SUMMARY_PREFIX
        self.db.append_messages_batch("rounds", [
            {"role": "user", "content": "Old question", "timestamp": 10},
            {"role": "assistant", "content": "Old answer", "timestamp": 11},
            {"role": "user", "content": "Retained question", "timestamp": 12},
            {"role": "assistant", "content": "Retained answer", "timestamp": 13}])
        retained = self.db.get_messages("rounds")[2:]
        self.db.archive_and_compact("rounds", [
            {"role": "user", "content": SUMMARY_PREFIX + "summary", "_compressed_summary": True}, *retained])
        self.db.append_messages_batch("rounds", [
            {"role": "user", "content": "Invisible", "display_kind": "hidden"},
            {"role": "user", "content": COMPRESSION_CONTINUATION_USER_CONTENT},
            {"role": "user", "content": "[ASYNC DELEGATION BATCH COMPLETE] completed"},
            {"role": "user", "content": "Current question", "timestamp": 20},
            {"role": "assistant", "content": "Current answer"}])
        self.assertEqual(bridge.read_turn_counts([{"session_id": "rounds"}]), {"rounds": 3})


if __name__ == "__main__":
    unittest.main()

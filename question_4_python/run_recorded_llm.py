"""
Run the ClinicalTrialDataAgent with recorded replies from a real LLM.

No paid OpenAI key was available, so Claude (Anthropic) acted as the LLM: it
was shown the agent's exact system prompt and wrote one JSON reply per
question (llm_recordings/claude_responses.json). This script replays those
replies through the agent's own chain:

    prompt -> ReplayChatModel -> PydanticOutputParser -> check + Pandas filter

Only the network call is replaced. The recording stores a SHA-256 of the
system prompt, and the script stops if the agent's prompt has changed since
the replies were written. For each question it also shows what the offline
rule-based mock answers.

Usage (from question_4_python/):
    python run_recorded_llm.py
"""

import hashlib
import json
import sys
from pathlib import Path
from typing import Any

import pandas as pd
from langchain_core.language_models.chat_models import BaseChatModel
from langchain_core.messages import AIMessage, BaseMessage
from langchain_core.outputs import ChatGeneration, ChatResult

from clinical_agent import ClinicalTrialDataAgent, MockSchemaLLM

HERE = Path(__file__).parent
RECORDING = HERE / "llm_recordings" / "claude_responses.json"


class ReplayChatModel(BaseChatModel):
    """Chat model that returns a recorded reply for each known question."""

    responses: dict[str, str]

    @property
    def _llm_type(self) -> str:
        return "replay"

    def _generate(
        self, messages: list[BaseMessage], stop=None, run_manager=None, **kwargs: Any
    ) -> ChatResult:
        question = str(messages[-1].content)
        if question not in self.responses:
            raise KeyError(f"No recorded reply for question: {question!r}")
        reply = AIMessage(content=self.responses[question])
        return ChatResult(generations=[ChatGeneration(message=reply)])


def summary(result) -> str:
    if not result.mapped:
        return f"could not map ({result.message})"
    return f"{result.n_subjects} subjects"


def main() -> int:
    recording = json.loads(RECORDING.read_text())
    ae = pd.read_csv(HERE / "adae.csv")

    agent = ClinicalTrialDataAgent(ae, llm=ReplayChatModel(responses=recording["responses"]))
    mock_agent = ClinicalTrialDataAgent(ae, llm=MockSchemaLLM())

    prompt = agent.chain.first.invoke({"question": "x"}).to_messages()[0].content
    sha = hashlib.sha256(prompt.encode()).hexdigest()
    if sha != recording["system_prompt_sha256"]:
        print("The agent's system prompt changed after the replies were recorded;")
        print("record new replies before replaying.")
        return 1

    print(f"LLM      : {recording['llm']}")
    print(f"Recorded : {recording['recorded_on']}  (system prompt sha256 {sha[:12]}..., matches)")
    print(f"Questions: {len(recording['responses'])}\n")

    for question in recording["responses"]:
        result = agent.ask(question)
        print(result)
        print(f"   Mock LLM : {summary(mock_agent.ask(question))}")
        print()
    return 0


if __name__ == "__main__":
    sys.exit(main())

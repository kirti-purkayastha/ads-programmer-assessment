"""
Test script for the ClinicalTrialDataAgent (Question 4).

Runs example free-text questions through the full Prompt -> LLM -> Parse ->
Execute flow and prints the results. The first three are the required example
queries; the rest show other columns, synonyms and multi-condition questions.
The unit tests are in tests/test_clinical_agent.py (run with pytest).

Usage (from question_4_python/):
    python test_agent.py                         # offline: mock LLM
    OPENAI_API_KEY=sk-... python test_agent.py   # OpenAI model via LangChain
"""

from pathlib import Path

import pandas as pd

from clinical_agent import ClinicalTrialDataAgent, MockSchemaLLM

HERE = Path(__file__).parent

EXAMPLE_QUESTIONS = [
    # Required: three example queries (the first is from the brief)
    "Give me the subjects who had Adverse events of Moderate severity.",
    "Which patients reported Headache?",
    "Show me subjects with cardiac adverse events.",
    # More examples: other columns, synonyms, plurals, two conditions, OR/AND
    "Who had a serious adverse event?",
    "Show drug-related adverse events.",
    "Subjects with headaches",
    "Patients who had moderate vomiting",
    "Subjects with headache or nausea",  # either term
    "Subjects with headache and nausea",  # same subject had both
    # Questions the filters cannot answer are reported as "could not map",
    # never answered with a 0 or a broader/opposite filter:
    "Which subjects had diarrhea?",  # US spelling; the data uses DIARRHOEA
    "Which subjects did not have headache?",  # negation
    "Subjects who had a heart attack",  # would otherwise be all cardiac AEs
]


def main() -> None:
    ae = pd.read_csv(HERE / "adae.csv")
    agent = ClinicalTrialDataAgent(ae)
    backend = (
        "MockSchemaLLM (no OPENAI_API_KEY set)"
        if isinstance(agent.llm, MockSchemaLLM)
        else type(agent.llm).__name__
    )
    print(f"AE dataset: {len(ae)} records, {ae['USUBJID'].nunique()} subjects")
    print(f"LLM backend: {backend}\n")

    for question in EXAMPLE_QUESTIONS:
        print(agent.ask(question))
        print()


if __name__ == "__main__":
    main()

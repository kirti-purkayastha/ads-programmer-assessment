"""Unit tests for the ClinicalTrialDataAgent (run: python -m pytest, from question_4_python/)."""

import json
import sys
from pathlib import Path

import pandas as pd
import pytest
from langchain_core.language_models.fake_chat_models import FakeListChatModel

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from clinical_agent import (  # noqa: E402
    AE_SCHEMA,
    ClinicalTrialDataAgent,
    FilterSpec,
    MockSchemaLLM,
    UnmappedQueryError,
    apply_filters,
)

DATA = Path(__file__).resolve().parents[1] / "adae.csv"


@pytest.fixture(scope="module")
def ae() -> pd.DataFrame:
    return pd.read_csv(DATA)


@pytest.fixture(scope="module")
def agent(ae) -> ClinicalTrialDataAgent:
    return ClinicalTrialDataAgent(ae, llm=MockSchemaLLM())


def subjects(ae: pd.DataFrame, mask: pd.Series) -> list[str]:
    """Reference answer: a direct Pandas filter."""
    return sorted(ae.loc[mask, "USUBJID"].unique())


# --- Routing: question -> column and value ----------------------------------
@pytest.mark.parametrize(
    "question, expected",
    [
        (
            "Give me the subjects who had Adverse events of Moderate severity.",
            [("AESEV", ["MODERATE"])],
        ),
        ("Which patients reported Headache?", [("AETERM", ["HEADACHE"])]),
        ("Subjects with headaches", [("AETERM", ["HEADACHE"])]),
        ("Show me subjects with cardiac adverse events.", [("AESOC", ["CARDIAC"])]),
        ("Any nervous system disorders?", [("AESOC", ["NERVOUS SYSTEM DISORDERS"])]),
        ("Who experienced Application site pruritus?", [("AETERM", ["APPLICATION SITE PRURITUS"])]),
        ("Which patients reported pruritus?", [("AETERM", ["PRURITUS"])]),
        ("Who had a serious adverse event?", [("AESER", ["Y"])]),
        ("Show drug-related adverse events", [("AEREL", ["POSSIBLE", "PROBABLE"])]),
        ("Which patients had a fatal outcome?", [("AEOUT", ["FATAL"])]),
        ("Patients who had moderate vomiting", [("AETERM", ["VOMITING"]), ("AESEV", ["MODERATE"])]),
    ],
)
def test_routing(agent, question, expected):
    spec = agent.parse_question(question)
    got = [(f.target_column, f.values()) for f in spec.all_filters()]
    assert got == expected


# --- Execution: agent answer equals a direct Pandas filter ------------------
def test_counts_match_pandas(agent, ae):
    cases = {
        "Give me the subjects who had Adverse events of Moderate severity.": ae["AESEV"]
        == "MODERATE",
        "Which patients reported Headache?": ae["AETERM"] == "HEADACHE",
        "Show me subjects with cardiac adverse events.": ae["AESOC"].str.contains("CARDIAC"),
        "Show drug-related adverse events": ae["AEREL"].isin(["POSSIBLE", "PROBABLE"]),
        "Patients who had moderate vomiting": (ae["AETERM"] == "VOMITING")
        & (ae["AESEV"] == "MODERATE"),
    }
    for question, mask in cases.items():
        result = agent.ask(question)
        assert result.subject_ids == subjects(ae, mask), question
        assert result.n_subjects == len(result.subject_ids)


def test_exact_term_does_not_match_longer_terms(ae):
    # PRURITUS must not also return APPLICATION SITE PRURITUS
    spec = FilterSpec(target_column="AETERM", filter_value="pruritus")
    _, ids = apply_filters(ae, spec)
    assert ids == subjects(ae, ae["AETERM"] == "PRURITUS")


def test_unknown_column_is_rejected(ae):
    with pytest.raises(ValueError):
        apply_filters(ae, FilterSpec(target_column="AEFOO", filter_value="X"))


# --- Real-LLM path: same chain, LLM replaced by a scripted chat model -------
def test_chain_parses_llm_json_reply(ae):
    """A real LLM's reply (JSON, here inside a code fence) is parsed and executed."""
    reply = (
        "```json\n"
        + json.dumps({"target_column": "aesev", "filter_value": "Severe", "additional_filters": []})
        + "\n```"
    )
    agent = ClinicalTrialDataAgent(ae, llm=FakeListChatModel(responses=[reply]))
    result = agent.ask("Who had severe events?")
    assert result.spec.target_column == "AESEV"
    assert result.subject_ids == subjects(ae, ae["AESEV"] == "SEVERE")


def test_prompt_contains_schema_and_values(ae):
    agent = ClinicalTrialDataAgent(ae, llm=MockSchemaLLM())
    messages = agent.chain.first.invoke({"question": "x"}).to_messages()
    system = messages[0].content
    for col in AE_SCHEMA:
        assert f"- {col} (" in system
    assert "MODERATE" in system and "CARDIAC DISORDERS" in system


def test_default_llm_selection(monkeypatch):
    monkeypatch.delenv("OPENAI_API_KEY", raising=False)
    assert isinstance(ClinicalTrialDataAgent.default_llm(), MockSchemaLLM)
    pytest.importorskip("langchain_openai")
    monkeypatch.setenv("OPENAI_API_KEY", "sk-test-not-used")
    from langchain_openai import ChatOpenAI

    assert isinstance(ClinicalTrialDataAgent.default_llm(), ChatOpenAI)


# --- OR within a column, and questions that cannot be mapped ---------------
@pytest.mark.parametrize(
    "question, column, values",
    [
        ("Subjects with headache or nausea", "AETERM", ["HEADACHE", "NAUSEA"]),
        ("Who had mild or moderate events?", "AESEV", ["MILD", "MODERATE"]),
    ],
)
def test_or_means_any_value(agent, ae, question, column, values):
    result = agent.ask(question)
    flt = result.spec.all_filters()
    assert [(f.target_column, f.values(), f.require_all) for f in flt] == [(column, values, False)]
    assert result.subject_ids == subjects(ae, ae[column].isin(values))


def test_and_means_same_subject_had_all_values(agent, ae):
    result = agent.ask("Subjects with headache and nausea")
    assert result.spec.require_all is True
    both = set(ae.USUBJID[ae.AETERM == "HEADACHE"]) & set(ae.USUBJID[ae.AETERM == "NAUSEA"])
    assert result.subject_ids == sorted(both)
    assert result.n_subjects == 2


def test_require_all_combines_with_other_filters(ae):
    # severity applies to every listed term: moderate headache AND moderate nausea
    spec = FilterSpec(
        target_column="AETERM",
        filter_value=["HEADACHE", "NAUSEA"],
        require_all=True,
        additional_filters=[{"target_column": "AESEV", "filter_value": "MODERATE"}],
    )
    sev = ae.AESEV == "MODERATE"
    expected = set(ae.USUBJID[(ae.AETERM == "HEADACHE") & sev]) & set(
        ae.USUBJID[(ae.AETERM == "NAUSEA") & sev]
    )
    assert apply_filters(ae, spec)[1] == sorted(expected)


@pytest.mark.parametrize(
    "question, reason",
    [
        ("Which subjects had diarrhea?", "not matched"),  # data says DIARRHOEA
        ("Any wibble events?", "not matched"),
        ("Which subjects did not have headache?", "negation"),
        ("Subjects without headache", "negation"),
        ("Which subjects had stomach ache?", "not matched"),  # not all of GI
        ("Subjects who had a heart attack", "not matched"),  # not all cardiac
        ("Patients with nervous breakdown", "not matched"),  # not all nervous system
    ],
)
def test_unanswerable_question_is_reported_not_guessed(agent, question, reason):
    result = agent.ask(question)
    assert result.mapped is False
    assert result.n_subjects is None
    assert reason in result.message
    assert "COULD NOT MAP" in str(result)


def test_question_phrasing_is_not_treated_as_unmatched(agent):
    result = agent.ask("List subjects whose AEs affected the skin.")
    assert result.mapped is True
    assert [(f.target_column, f.values()) for f in result.spec.all_filters()] == [
        ("AESOC", ["SKIN"])
    ]


def test_llm_marking_question_unsupported_is_respected(ae):
    reply = json.dumps(
        {
            "target_column": "AETERM",
            "filter_value": "HEADACHE",
            "unsupported": "asks for subjects who did NOT have headache",
        }
    )
    agent = ClinicalTrialDataAgent(ae, llm=FakeListChatModel(responses=[reply]))
    result = agent.ask("Which subjects did not have headache?")
    assert result.mapped is False and "did NOT" in result.message


def test_invented_value_from_llm_is_reported(ae):
    """A real LLM that invents a value gets 'could not map', not 0 subjects."""
    reply = json.dumps({"target_column": "AESEV", "filter_value": "LIFE THREATENING"})
    agent = ClinicalTrialDataAgent(ae, llm=FakeListChatModel(responses=[reply]))
    result = agent.ask("Who had life-threatening events?")
    assert result.mapped is False
    with pytest.raises(UnmappedQueryError):
        apply_filters(ae, result.spec)


# --- Synonyms that expand to several values, and values containing "not" -----
@pytest.mark.parametrize(
    "question, mask_fn",
    [
        # "related" -> POSSIBLE/PROBABLE is one named term: any of them (OR),
        # even when "and" joins it to another column's condition
        (
            "Show drug-related and serious events",
            lambda ae: ae.AEREL.isin(["POSSIBLE", "PROBABLE"]) & (ae.AESER == "Y"),
        ),
        (
            "Which subjects had related events and headache?",
            lambda ae: ae.AEREL.isin(["POSSIBLE", "PROBABLE"]) & (ae.AETERM == "HEADACHE"),
        ),
        (
            "Show drug-related adverse events and their severity",
            lambda ae: ae.AEREL.isin(["POSSIBLE", "PROBABLE"]),
        ),
        # "not" inside a stored value is part of the value, not a negation
        (
            "Subjects whose outcome was not recovered/not resolved",
            lambda ae: ae.AEOUT == "NOT RECOVERED/NOT RESOLVED",
        ),
    ],
)
def test_expanded_synonyms_and_values_with_not(agent, ae, question, mask_fn):
    result = agent.ask(question)
    assert result.mapped is True
    assert all(not f.require_all for f in result.spec.all_filters())
    assert result.subject_ids == subjects(ae, mask_fn(ae))


def test_drug_related_and_serious_is_two_subjects(agent):
    assert agent.ask("Show drug-related and serious events").n_subjects == 2


# --- Recorded replies from a real LLM (see run_recorded_llm.py) ---------------
def test_recorded_llm_replies_replay_correctly(ae):
    import hashlib

    from run_recorded_llm import RECORDING, ReplayChatModel

    recording = json.loads(RECORDING.read_text())
    agent = ClinicalTrialDataAgent(ae, llm=ReplayChatModel(responses=recording["responses"]))

    # the replies were written for exactly this prompt
    prompt = agent.chain.first.invoke({"question": "x"}).to_messages()[0].content
    assert hashlib.sha256(prompt.encode()).hexdigest() == recording["system_prompt_sha256"]

    rel = ae.AEREL.isin(["POSSIBLE", "PROBABLE"])
    expected = {
        "Which subjects had diarrhea?": ae.AETERM == "DIARRHOEA",
        "Subjects who had a heart attack": ae.AETERM == "MYOCARDIAL INFARCTION",
        "Did any subject die?": ae.AEOUT == "FATAL",
        "Which subjects had trouble sleeping?": ae.AETERM == "INSOMNIA",
        "Show drug-related adverse events.": rel,
        "Which subjects had a serious skin problem?": ae.AESOC.str.contains("SKIN")
        & (ae.AESER == "Y"),
    }
    for question, mask in expected.items():
        assert agent.ask(question).subject_ids == subjects(ae, mask), question

    for question in ["Which subjects did not have headache?", "Who had a stroke?"]:
        assert agent.ask(question).mapped is False, question

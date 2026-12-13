"""
GenAI Clinical Data Assistant (Question 4).

Turns a free-text safety question, e.g. "Which subjects had severe AEs?", into
a structured Pandas filter on the SDTM AE dataset and returns the matching
subjects.

Flow:  Prompt -> LLM -> Parse (structured JSON) -> Execute (Pandas)

* Schema: ``AE_SCHEMA`` describes each relevant AE column in plain language:
  what it means, how its values should be matched, and value synonyms (e.g.
  "related" means POSSIBLE or PROBABLE). At start-up the agent adds the
  column's actual values from the data, so the LLM sees which values exist.
  The schema is the only place column meaning is defined. There are no
  per-question routing rules.
* LLM: with ``OPENAI_API_KEY`` set, an OpenAI chat model is used through
  LangChain. Without a key, ``MockSchemaLLM`` stands in. It is a LangChain
  chat model that reads the same prompt and answers with the same JSON
  contract, so the rest of the chain is identical either way.
* Parse: the reply is validated against the ``FilterSpec`` Pydantic model:
  ``target_column`` and ``filter_value``, plus optional
  ``additional_filters`` for questions with more than one condition.
* Execute: ``apply_filters`` filters the AE dataframe and returns the number
  of unique USUBJIDs and the IDs. Values of one filter are combined with OR
  ("headache or nausea"), or all of them per subject ("headache and
  nausea"); different filters are combined with AND. Questions the format
  cannot express (negation, words matching nothing) are reported as
  "could not map" rather than answered with a broader or opposite filter. Every column and value
  is first checked against the data; if something does not exist (an
  uninterpretable question, or a value an LLM invented), the agent reports
  "could not map" instead of a misleading 0.
"""

from __future__ import annotations

import json
import os
import re
from dataclasses import dataclass, field
from typing import Any

import pandas as pd
from langchain_core.language_models.chat_models import BaseChatModel
from langchain_core.messages import AIMessage, BaseMessage
from langchain_core.output_parsers import PydanticOutputParser
from langchain_core.outputs import ChatGeneration, ChatResult
from langchain_core.prompts import ChatPromptTemplate
from pydantic import BaseModel, Field, field_validator

# ---------------------------------------------------------------------------
# 1. Schema definition
# ---------------------------------------------------------------------------
# match: "exact"    -> the value must equal a stored value (case-insensitive)
#        "contains" -> the value may be part of a stored value
#                      (e.g. CARDIAC -> CARDIAC DISORDERS)
# synonyms: reviewer wording -> stored value(s)
AE_SCHEMA: dict[str, dict[str, Any]] = {
    "AESEV": {
        "label": "Severity/Intensity",
        "description": ("Severity or intensity of the adverse event: how bad or strong it was."),
        "match": "exact",
        "synonyms": {},
    },
    "AETERM": {
        "label": "Reported Term for the Adverse Event",
        "description": (
            "Name of a specific adverse event, symptom or condition, e.g. "
            "HEADACHE, NAUSEA, RASH. Use when the user names a condition."
        ),
        "match": "exact",
        "synonyms": {},
    },
    "AESOC": {
        "label": "Primary System Organ Class",
        "description": (
            "Body system or organ class affected, e.g. cardiac, skin, nervous "
            "system, gastrointestinal, psychiatric. Use when the user asks "
            "about a body system rather than one condition; the filter value "
            "may be the key word of the class, e.g. CARDIAC."
        ),
        "match": "contains",
        "synonyms": {},
    },
    "AESER": {
        "label": "Serious Event",
        "description": "Whether the adverse event was serious (SAE).",
        "match": "exact",
        "synonyms": {"serious": ["Y"], "sae": ["Y"], "non-serious": ["N"]},
    },
    "AEREL": {
        "label": "Causality",
        "description": ("Investigator's assessment of the relationship to study drug."),
        "match": "exact",
        "synonyms": {
            "related": ["POSSIBLE", "PROBABLE"],
            "drug-related": ["POSSIBLE", "PROBABLE"],
            "unrelated": ["NONE", "REMOTE"],
            "not related": ["NONE", "REMOTE"],
        },
    },
    "AEOUT": {
        "label": "Outcome of Adverse Event",
        "description": "Outcome of the event, e.g. recovered, fatal.",
        "match": "exact",
        "synonyms": {
            "recovered": ["RECOVERED/RESOLVED"],
            "died": ["FATAL"],
            "death": ["FATAL"],
        },
    },
}


def schema_to_text(schema: dict[str, dict[str, Any]], ae: pd.DataFrame) -> str:
    """Render the schema, with the values present in ``ae``, as LLM context.

    Each column is one line:
    ``- COL (label) | match: exact | synonyms: a=>X;Y | values: V1; V2``
    """
    lines = []
    for col, meta in schema.items():
        values = sorted(ae[col].dropna().astype(str).str.upper().unique())
        synonyms = "; ".join(f"{k}=>{'/'.join(v)}" for k, v in meta["synonyms"].items())
        lines.append(
            f"- {col} ({meta['label']}): {meta['description']}"
            f" | match: {meta['match']}"
            f" | synonyms: {synonyms or 'none'}"
            f" | values: {'; '.join(values)}"
        )
    return "\n".join(lines)


# ---------------------------------------------------------------------------
# 2. Structured output contract
# ---------------------------------------------------------------------------
class Filter(BaseModel):
    """One column filter."""

    target_column: str = Field(description="AE dataset column to filter on.")
    filter_value: str | list[str] = Field(
        description="Value to search for (or list of values), written as stored in the dataset."
    )
    require_all: bool = Field(
        default=False,
        description="For a list of values: false = a subject with ANY of them "
        "matches ('headache or nausea'); true = a subject must have had ALL of "
        "them ('headache and nausea').",
    )

    @field_validator("target_column")
    @classmethod
    def _upper_column(cls, v: str) -> str:
        return v.strip().upper()

    def values(self) -> list[str]:
        vals = self.filter_value if isinstance(self.filter_value, list) else [self.filter_value]
        return [str(v).strip().upper() for v in vals]


class FilterSpec(Filter):
    """Structured JSON the LLM must return.

    ``target_column`` / ``filter_value`` hold the main condition, as the
    assessment requires. ``additional_filters`` holds any further conditions
    of the same question (combined with AND), e.g. "severe vomiting" ->
    AETERM = VOMITING plus AESEV = SEVERE.
    """

    additional_filters: list[Filter] = Field(
        default_factory=list,
        description="Further conditions in the same question, combined with AND.",
    )
    unsupported: str | None = Field(
        default=None,
        description="Set (with a short reason) when the question cannot be "
        "expressed as these filters, e.g. it asks for subjects who did NOT have "
        "something, or part of it matches no column value. Leave null otherwise.",
    )

    def all_filters(self) -> list[Filter]:
        main = Filter(
            target_column=self.target_column,
            filter_value=self.filter_value,
            require_all=self.require_all,
        )
        return [main] + list(self.additional_filters)


SYSTEM_PROMPT = """You are a clinical data assistant for an SDTM AE (adverse events) dataset.
Translate the user's question into filters on the dataset columns below.

Columns (description | match type | value synonyms | values present in the data):
{schema}

Rules:
- Use only the columns listed above.
- filter_value must be written as stored (upper case). For "exact" columns use
  one of the listed values; for "contains" columns a key word of the value is
  enough (e.g. CARDIAC). Use the synonyms to translate the user's wording.
- If a synonym maps to several values, give filter_value as a JSON list.
- Put the main condition in target_column/filter_value. If the question has
  more conditions (e.g. a severity AND a condition), put them in
  additional_filters.
- Several values in one column: "A or B" -> require_all false (any of them);
  "A and B" -> require_all true (the same subject had all of them).
- These filters cannot express negation or anything outside the columns. If
  the question asks for subjects who did NOT have something, or part of it
  cannot be matched to a column value, set "unsupported" to a short reason
  instead of guessing a broader or opposite filter.
- Respond with JSON only.

{format_instructions}"""


# ---------------------------------------------------------------------------
# Mock LLM: used when no API key is available
# ---------------------------------------------------------------------------
# Words that make a question inexpressible as positive filters
_NEGATIONS = {"not", "no", "without", "never", "didn", "doesn", "excluding", "except"}

_STOP = {
    # question phrasing, not data
    "whose",
    "affected",
    "affecting",
    "involving",
    "developed",
    "suffered",
    "a",
    "an",
    "and",
    "any",
    "are",
    "by",
    "did",
    "experienced",
    "find",
    "for",
    "give",
    "had",
    "has",
    "have",
    "how",
    "in",
    "is",
    "list",
    "many",
    "me",
    "of",
    "on",
    "or",
    "patient",
    "patients",
    "reported",
    "show",
    "subject",
    "subjects",
    "that",
    "the",
    "their",
    "to",
    "was",
    "were",
    "what",
    "which",
    "who",
    "with",
    "adverse",
    "event",
    "events",
    "ae",
    "aes",
    "issue",
    "issues",
    "problem",
    "problems",
    "disorder",
    "disorders",
    "outcome",
    "severity",
    "intensity",
    "system",
    "organ",
    "class",
}


def _norm(word: str) -> str:
    """Light normalisation so plural forms match: HEADACHES -> HEADACHE."""
    w = word.lower()
    if len(w) > 4 and w.endswith("ies"):
        return w[:-3] + "y"
    if len(w) > 3 and w.endswith("s") and not w.endswith("ss") and not w.endswith("us"):
        return w[:-1]
    return w


def _tokens(text: str) -> list[str]:
    return [_norm(t) for t in re.findall(r"[a-z0-9]+(?:-[a-z0-9]+)*", text.lower())]


class MockSchemaLLM(BaseChatModel):
    """Offline stand-in for a chat model.

    It knows only what is in the prompt: the column lines (match type,
    synonyms, values) and the question. It finds the longest question phrases
    that are a stored value or a synonym. For "contains" columns it also
    accepts a question word that is part of a stored value. Each matched
    phrase becomes a filter and uses up its words. Nothing is specific to one
    question or column name: adding a column to the schema is enough for it
    to be found.
    """

    @property
    def _llm_type(self) -> str:
        return "mock-schema-llm"

    @staticmethod
    def _parse_prompt(system_text: str) -> dict[str, dict[str, Any]]:
        cols: dict[str, dict[str, Any]] = {}
        for line in system_text.splitlines():
            m = re.match(
                r"- ([A-Z]+) \(.*?\| match: (\w+) \| synonyms: (.*?) \| values: (.*)$",
                line.strip(),
            )
            if not m:
                continue
            col, match_type, syn_text, val_text = m.groups()
            synonyms = {}
            if syn_text != "none":
                for item in syn_text.split("; "):
                    key, vals = item.split("=>")
                    synonyms[tuple(_tokens(key))] = vals.split("/")
            values = [v for v in val_text.split("; ") if v]
            cols[col] = {"match": match_type, "synonyms": synonyms, "values": values}
        return cols

    def _generate(
        self, messages: list[BaseMessage], stop=None, run_manager=None, **kwargs: Any
    ) -> ChatResult:
        cols = self._parse_prompt(str(messages[0].content))
        words = _tokens(str(messages[-1].content))

        # Candidate phrases: (column, values, token tuple). Values and
        # synonyms are matched as whole phrases of the question.
        phrases: list[tuple[str, list[str], tuple[str, ...]]] = []
        for col, meta in cols.items():
            for value in meta["values"]:
                phrases.append((col, [value], tuple(_tokens(value))))
            for key, vals in meta["synonyms"].items():
                phrases.append((col, vals, key))

        filters: list[dict[str, Any]] = []
        used = [False] * len(words)

        # How many separately named terms each column filter came from. One
        # synonym that expands to several values ("related" -> POSSIBLE,
        # PROBABLE) is still one named term.
        named_terms: dict[str, int] = {}

        def take(col: str, vals: list[str]) -> None:
            # Several values for one column ("headache or nausea") become one
            # filter with a list of values: any of them matches.
            named_terms[col] = named_terms.get(col, 0) + 1
            for f in filters:
                if f["target_column"] == col:
                    old = f["filter_value"]
                    old = old if isinstance(old, list) else [old]
                    f["filter_value"] = old + [v for v in vals if v not in old]
                    return
            filters.append(
                {"target_column": col, "filter_value": vals if len(vals) > 1 else vals[0]}
            )

        # Longest phrases first, so "application site pruritus" beats "pruritus"
        for col, vals, toks in sorted(phrases, key=lambda p: -len(p[2])):
            n = len(toks)
            if n == 0:
                continue
            for i in range(len(words) - n + 1):
                if tuple(words[i : i + n]) == toks and not any(used[i : i + n]):
                    take(col, vals)
                    used[i : i + n] = [True] * n

        # Remaining content words: part of a value in a "contains" column
        for i, w in enumerate(words):
            if used[i] or w in _STOP:
                continue
            for col, meta in cols.items():
                if meta["match"] == "contains" and any(w in _tokens(v) for v in meta["values"]):
                    take(col, [w.upper()])
                    used[i] = True
                    break

        unsupported = None
        # Negation words inside a matched value ("NOT RECOVERED/NOT
        # RESOLVED") are part of that value, not a negated question.
        negations = sorted({w for i, w in enumerate(words) if w in _NEGATIONS and not used[i]})
        unmatched = [w for i, w in enumerate(words) if not used[i] and w not in _STOP]
        unmatched = [w for w in unmatched if w not in _NEGATIONS and w != "t"]
        if negations:
            unsupported = f"negation ({', '.join(negations)}) cannot be expressed as a filter"
        elif unmatched:
            # Filtering on only part of the question would give a broader
            # answer than was asked for, so say so instead.
            unsupported = f"words not matched to any column value: {', '.join(unmatched)}"

        if not filters:
            # Nothing recognised: pass the content words on as a condition name
            leftover = [w for w in words if w not in _STOP]
            filters.append({"target_column": "AETERM", "filter_value": " ".join(leftover).upper()})

        # "A and B" in one column: the same subject must have had all values.
        # Only when the user named several terms for that column.
        if "and" in words and "or" not in words:
            for f in filters:
                if named_terms.get(f["target_column"], 0) > 1:
                    f["require_all"] = True

        # Main filter: the most specific one (a named condition first)
        filters.sort(key=lambda f: f["target_column"] != "AETERM")
        payload = dict(filters[0])
        payload["additional_filters"] = filters[1:]
        payload["unsupported"] = unsupported
        return ChatResult(
            generations=[ChatGeneration(message=AIMessage(content=json.dumps(payload)))]
        )


# ---------------------------------------------------------------------------
# 3. Execution
# ---------------------------------------------------------------------------
class UnmappedQueryError(ValueError):
    """The LLM's filter does not correspond to anything in the data."""


def check_filters(
    ae: pd.DataFrame, spec: FilterSpec, schema: dict[str, dict[str, Any]] = AE_SCHEMA
) -> None:
    """Check every filter refers to a known column and values that exist.

    Catches both an offline mock that could not interpret the question and a
    real LLM inventing a value, so the agent says "could not map" instead of
    answering a confident 0.
    """
    for flt in spec.all_filters():
        col = flt.target_column
        if col not in schema or col not in ae.columns:
            raise UnmappedQueryError(f"column {col!r} is not in the AE schema")
        stored = set(ae[col].dropna().astype(str).str.upper().str.strip())
        for value in flt.values():
            if schema[col]["match"] == "contains":
                found = any(value in s for s in stored)
            else:
                found = value in stored
            if not found:
                raise UnmappedQueryError(f"no {col} value {value!r} exists in the data")


def apply_filters(
    ae: pd.DataFrame, spec: FilterSpec, schema: dict[str, dict[str, Any]] = AE_SCHEMA
) -> tuple[int, list[str]]:
    """Apply every filter in ``spec`` and return the unique subjects.

    Filters on different columns are combined with AND. The values of one
    filter are combined with OR, or, with ``require_all``, the subject must
    have had every value (checked per subject, across records). Matching is
    case-insensitive. "exact" columns need a stored value equal to a filter
    value; "contains" columns accept a filter
    value that is part of the stored value. Raises UnmappedQueryError if a
    column or value does not exist (see check_filters).
    """
    check_filters(ae, spec, schema)

    def value_mask(col: str, values: list[str]) -> pd.Series:
        series = ae[col].astype("string").str.upper().str.strip()
        if schema[col]["match"] == "contains":
            pattern = "|".join(re.escape(v) for v in values)
            return series.str.contains(pattern, regex=True, na=False).astype(bool)
        return series.isin(values).fillna(False).astype(bool)

    # Record-level conditions: every "any of" filter must hold on the record
    mask = pd.Series(True, index=ae.index)
    all_of = [f for f in spec.all_filters() if f.require_all and len(f.values()) > 1]
    for flt in spec.all_filters():
        if flt not in all_of:
            mask &= value_mask(flt.target_column, flt.values())

    subjects = set(ae.loc[mask, "USUBJID"].dropna())
    # Subject-level conditions: the subject had a qualifying record for EACH
    # value ("headache and nausea" = both, possibly on different records)
    for flt in all_of:
        for value in flt.values():
            has_value = mask & value_mask(flt.target_column, [value])
            subjects &= set(ae.loc[has_value, "USUBJID"].dropna())

    ids = sorted(subjects)
    return len(ids), ids


def _op(column: str) -> str:
    """How a column is matched, for display."""
    return "contains" if AE_SCHEMA.get(column, {}).get("match") == "contains" else "in"


@dataclass
class QueryResult:
    """Answer to one question.

    ``mapped`` is False when the question could not be translated into
    filters on existing data; ``n_subjects`` is then None, not 0, and
    ``message`` says why.
    """

    question: str
    spec: FilterSpec
    n_subjects: int | None
    subject_ids: list[str] = field(default_factory=list)
    mapped: bool = True
    message: str = ""

    def __str__(self) -> str:
        def describe(f: Filter) -> str:
            if f.require_all and len(f.values()) > 1:
                return f"{f.target_column}: subject had ALL of {f.values()}"
            return f"{f.target_column} {_op(f.target_column)} {f.values()}"

        filters = " AND ".join(describe(f) for f in self.spec.all_filters())
        head = (
            f"Q: {self.question}\n"
            f"   LLM JSON : {self.spec.model_dump_json(exclude_defaults=True)}\n"
        )
        if not self.mapped:
            return head + f"   Result   : COULD NOT MAP QUESTION - {self.message}"
        ids = ", ".join(self.subject_ids[:10]) + (" ..." if len(self.subject_ids) > 10 else "")
        return (
            head + f"   Filter   : {filters}\n"
            f"   Unique subjects: {self.n_subjects}\n"
            f"   USUBJIDs : {ids}"
        )


# ---------------------------------------------------------------------------
# 4. Agent
# ---------------------------------------------------------------------------
class ClinicalTrialDataAgent:
    """Answers free-text questions about the AE dataset."""

    def __init__(
        self,
        ae: pd.DataFrame,
        llm: BaseChatModel | None = None,
        schema: dict[str, dict[str, Any]] | None = None,
    ):
        self.ae = ae
        self.schema = schema or AE_SCHEMA
        self.llm = llm or self.default_llm()
        parser = PydanticOutputParser(pydantic_object=FilterSpec)
        prompt = ChatPromptTemplate.from_messages(
            [("system", SYSTEM_PROMPT), ("human", "{question}")]
        ).partial(
            schema=schema_to_text(self.schema, ae),
            format_instructions=parser.get_format_instructions(),
        )
        # Prompt -> LLM -> Parse
        self.chain = prompt | self.llm | parser

    @staticmethod
    def default_llm() -> BaseChatModel:
        """OpenAI via LangChain if OPENAI_API_KEY is set, else the mock."""
        if os.getenv("OPENAI_API_KEY"):
            from langchain_openai import ChatOpenAI

            return ChatOpenAI(model=os.getenv("OPENAI_MODEL", "gpt-4o-mini"), temperature=0)
        return MockSchemaLLM()

    def parse_question(self, question: str) -> FilterSpec:
        """Prompt -> LLM -> Parse: question to validated FilterSpec."""
        spec: FilterSpec = self.chain.invoke({"question": question})
        return spec

    def ask(self, question: str) -> QueryResult:
        """Full flow: parse the question, then filter the AE data."""
        spec = self.parse_question(question)
        if spec.unsupported:
            return QueryResult(question, spec, None, [], mapped=False, message=spec.unsupported)
        try:
            n, ids = apply_filters(self.ae, spec, self.schema)
        except UnmappedQueryError as err:
            return QueryResult(question, spec, None, [], mapped=False, message=str(err))
        return QueryResult(question, spec, n, ids)

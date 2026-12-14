# Analytical Data Science Programmer – Coding Assessment

[![Video walkthrough: click to play on YouTube](https://img.youtube.com/vi/j7ql1xN92ew/hqdefault.jpg)](https://www.youtube.com/watch?v=j7ql1xN92ew)

*▶ 2-minute video walkthrough: click the image to play it on YouTube. The narration is AI-generated (text-to-speech).*

Solutions to the four assessment questions: an SDTM domain, an ADaM dataset and AE tables and figures (TLGs) with the Pharmaverse R packages, plus a GenAI clinical data assistant in Python.

| # | Question | Main packages | Folder | Verified by |
|---|----------|---------------|--------|-------------|
| 1 | SDTM DS (Disposition) domain | `{sdtm.oak}` | [`question_1_sdtm/`](question_1_sdtm) | Matches `pharmaversesdtm::ds` on all 850 records × 12 variables |
| 2 | ADaM ADSL (Subject-Level) dataset | `{admiral}` | [`question_2_adam/`](question_2_adam) | Re-derivation without admiral matches on all 306 subjects |
| 3 | TEAE summary table + 2 AE plots | `{gtsummary}`, `{ggplot2}` | [`question_3_tlg/`](question_3_tlg) | All 1,016 table cells (254 rows × 4 columns) re-counted by the tests; matches the sample output |
| 4 *(bonus)* | GenAI Clinical Data Assistant | LangChain, Pandas, Pydantic | [`question_4_python/`](question_4_python) | 37 pytest tests; replayed replies from a real LLM |

**Status:** `bash run_all.sh` runs every program, QC and test suite, and all of them pass. There are 1,054 R test expectations (testthat) and 37 Python tests (pytest). Both `lintr` (R) and `ruff` (Python) report zero findings.

**Jump to:** [How to run](#how-to-run) · [Q1 SDTM DS](#question-1--sdtm-ds-domain-sdtmoak) · [Q2 ADSL](#question-2--adam-adsl-admiral) · [Q3 TLG](#question-3--tlg-adverse-events-reporting) · [Q4 GenAI](#question-4--genai-clinical-data-assistant-python-bonus) · [Quality checks](#quality-checks)

**Where the brief is ambiguous, the brief wins.** Data issues that a literal reading exposes are implemented as specified and raised as queries in the logs and below, not silently "fixed" (see ITTFL in Q2).

---

## Repository structure

```
.
├── README.md
├── run_all.sh                          <- runs everything and writes one log per program
├── install_packages.R                  <- installs the R packages used
├── ads-programmer-assessment.Rproj     <- open in RStudio / Posit Cloud
├── .lintr                              <- R lint configuration
│
├── question_1_sdtm/
│   ├── 01_create_ds_domain.R           <- DELIVERABLE: builds SDTM DS with {sdtm.oak}
│   ├── 02_qc_compare_ds.R              <- QC: compares with pharmaversesdtm::ds
│   ├── sdtm_ct.csv                     <- study controlled terminology (study_ct)
│   └── output/   ds.rds, ds.csv, 01_create_ds_domain.log, 02_qc_compare_ds.log
│
├── question_2_adam/
│   ├── create_adsl.R                   <- DELIVERABLE: builds ADSL with {admiral}
│   ├── adsl_functions.R                <- spec rules as small functions (unit-tested)
│   ├── 02_qc_adsl.R                    <- QC: independent re-derivation without admiral
│   └── output/   adsl.rds, adsl.csv, create_adsl.log, 02_qc_adsl.log
│
├── question_3_tlg/
│   ├── 01_create_ae_summary_table.R    <- DELIVERABLE: TEAE table with {gtsummary}
│   ├── 02_create_visualizations.R      <- DELIVERABLE: two {ggplot2} figures
│   └── output/   ae_summary_table.html (+ .csv), ae_severity_by_treatment.png,
│                 top10_ae_incidence.png, *.log
│
├── question_4_python/
│   ├── clinical_agent.py               <- DELIVERABLE: ClinicalTrialDataAgent
│   ├── test_agent.py                   <- DELIVERABLE: test script, runs example queries
│   ├── run_recorded_llm.py             <- replays recorded real-LLM replies through the agent
│   ├── llm_recordings/claude_responses.json  <- those replies (see "Tested with a real LLM")
│   ├── tests/test_clinical_agent.py    <- pytest unit tests
│   ├── adae.csv                        <- pharmaversesdtm::ae exported to CSV (input)
│   ├── requirements.txt, pyproject.toml
│   └── output/   test_agent.log, run_recorded_llm.log, pytest.log
│
└── tests/
    ├── run_tests.R                     <- runs the R unit tests
    ├── testthat/                       <- test-q1-ds.R, test-q2-adsl.R, test-q3-tlg.R
    └── output/testthat.log
```

## How to run

Requirements: R ≥ 4.2.0 (tested on R 4.3.3) and Python ≥ 3.10 (tested on 3.13).

On Posit Cloud, clone the repository, open `ads-programmer-assessment.Rproj` (this sets the working directory to the repository root), then run in the Terminal:

```bash
Rscript install_packages.R
```

```bash
pip install -r question_4_python/requirements.txt
```

```bash
bash run_all.sh
```

All paths are relative to the repository root, so run scripts from there; each one also runs on its own, e.g. `Rscript question_2_adam/create_adsl.R`. `run_all.sh` writes a log for every program, with the exit status and the package versions used. For R, `sessionInfo()` runs in the same R session as the script, so the log lists the packages that were actually loaded. It exits non-zero if anything fails. Expected output:

```
question_1_sdtm/01_create_ds_domain.R                   OK
question_1_sdtm/02_qc_compare_ds.R                      OK
question_2_adam/create_adsl.R                           OK
question_2_adam/02_qc_adsl.R                            OK
question_3_tlg/01_create_ae_summary_table.R             OK
question_3_tlg/02_create_visualizations.R               OK
tests/run_tests.R                                       OK
question_4_python/test_agent.py                         OK
question_4_python/run_recorded_llm.py                   OK
question_4_python/tests (pytest)                        OK
```

Package versions used: sdtm.oak 0.2.0, admiral 1.6.1, pharmaverseraw 0.1.1, pharmaversesdtm 1.6.0, pharmaverseadam 1.4.0, gtsummary 2.7.0, gt 1.4.0, ggplot2 3.4.4, dplyr 1.2.1, testthat 3.2.1; pandas 3.0.5, pydantic 2.13.5, langchain-core 1.9.4, langchain-openai 1.8.9.

**Also verified on Posit Cloud** (R 4.6.2, ggplot2 4.0.5, testthat 3.3.2): all 10 lines `OK`.

**The R tests fail rather than skip.** `tests/run_tests.R` first checks that every package the tests use is installed and names any that are missing. It then fails the run if any test is skipped: testthat 3.3+ silently *skips* a test file whose package is missing, which would otherwise look like an error-free run.

**Troubleshooting (Posit Cloud):** if an install is interrupted, R leaves a lock folder behind and later installs fail with `failed to lock directory … Try removing …/00LOCK-<package>`. Delete the folder named in the message and install again. If installing from source runs out of memory on the free plan, use the default pre-built install instead: `Rscript -e 'install.packages("pharmaverseadam")'`.

---

## Question 1 – SDTM DS domain (`{sdtm.oak}`)

**Inputs:** `pharmaverseraw::ds_raw` (850 eCRF records) and the study CT (`sdtm_ct.csv`, which matches the brief's `study_ct`). `pharmaversesdtm::dm` supplies USUBJID and the reference start date, and `pharmaversesdtm::sv` the visit numbers.
**Output:** `output/ds.rds` / `ds.csv` with STUDYID, DOMAIN, USUBJID, DSSEQ, DSTERM, DSDECOD, DSCAT, VISITNUM, VISIT, DSDTC, DSSTDTC, DSSTDY.

The script follows the Pharmaverse AE example: `generate_oak_id_vars()`, then one mapping call per variable, then `derive_seq()` and `derive_study_day()`. The mapping rules come from the *Subject Disposition aCRF* "General Notes":

| Target | Rule | Implementation |
|---|---|---|
| DSTERM | `OTHERSP` if populated, else `IT.DSTERM` | `assign_no_ct()` + `condition_add()` |
| DSDECOD | `OTHERSP` if populated, else `IT.DSDECOD` through the CT | `assign_ct()` (C66727 / C114118) + `assign_no_ct()` |
| DSCAT | OTHERSP → `OTHER EVENT`; Randomized → `PROTOCOL MILESTONE`; else `DISPOSITION EVENT` | `hardcode_no_ct()` + `condition_add()` |
| DSDTC | `DSDTCOL` + `DSTMCOL` → ISO 8601 | `assign_datetime()` |
| DSSTDTC | `IT.DSSTDAT` → ISO 8601 | `assign_datetime()` |
| USUBJID / STUDYID | from DM (raw `PATNUM` = DM `SITEID-SUBJID`) | join |
| VISIT / VISITNUM | eCRF `INSTANCE`; number from SV | `assign_no_ct()` + join |
| DSSEQ | per subject, by date, then eCRF record order | `derive_seq()` |
| DSSTDY | relative to `DM.RFSTDTC`, no day 0 | `derive_study_day()` |

**Design decisions**
* **CT spellings.** `{sdtm.oak}` matches raw values exactly. Four eCRF spellings differ from the brief's CT, e.g. "Completed" vs "Complete". They are added as extra collected values inside the program; the raw data and `sdtm_ct.csv` are not edited. In production this would also go to the CT owner as a query.
* **"Randomized"** is not an NCOMPLT (C66727) term. CDISC CT has it in the Protocol Milestone codelist (C114118, C25196), so that term is added and every DSDECOD goes through `assign_ct()`.
* **Each CT mapping gets only its own records.** Called with `condition_add()`, `assign_ct()` checks every raw value against the CT and prints misleading "could not be mapped" messages. Each record type is therefore mapped from its own subset and the results are combined, which keeps the log clean.
* **No hard-coded identifiers or visit schedule.** USUBJID comes from DM and VISITNUM from SV. The script stops if a subject or visit is not found. SV isn't among the brief's listed inputs, but the raw data has only visit names and the brief gives no visit schedule, so SV (the study's own visit record) is the source for VISITNUM.
* **`derive_study_day()` side effect.** It converts the date to `Date`, which would also blank a partial date. It runs on a copy, so DSSTDTC stays an ISO 8601 character string.
* **Verification.** Built-in checks run on every execution. `02_qc_compare_ds.R` compares with `pharmaversesdtm::ds`, which was built from the same raw data: **all 850 records match on all 12 variables**.

## Question 2 – ADaM ADSL (`{admiral}`)

**Inputs:** `pharmaversesdtm::dm, vs, ex, ds, ae`. **Output:** `output/adsl.rds` / `adsl.csv` (306 subjects, one per DM subject).

DM is the starting point, as in the admiral ADSL vignette. The template variables (TRT01P/A, TRTSDT/TRTEDT, TRTEDTM, TRTDURD, SAFFL, EOSDT, EOSSTT) are derived too, because LSTAVLDT needs TRTEDTM. The spec rules are in `adsl_functions.R`, so they can be unit-tested.

| Variable | Implementation |
|---|---|
| AGEGR9 / AGEGR9N | `derive_vars_cat()` with a condition lookup: `<18`=1, `18 - 50`=2, `>50`=3 (missing age stays missing) |
| TRTSDTM / TRTSTMF | `derive_vars_dtm(highest_imputation = "h", time_imputation = "first")` on EX, then `derive_vars_merged(mode = "first")` over valid-dose records with a complete date |
| ITTFL | `"Y"` if DM.ARM is populated, else `"N"`, exactly as specified (see the spec query below) |
| LSTAVLDT | `derive_vars_extreme_event(mode = "last")` over four events: VS (valid result, complete date), AE onset, DS start, ADSL.TRTEDTM. "Complete" means no date imputation |

**Design decisions**
* **Valid dose** (`EXDOSE > 0`, or `EXDOSE == 0` and EXTRT contains "PLACEBO") is defined once and used for TRTSDTM, TRTEDTM and SAFFL.
* **"Only seconds missing → no flag."** admiral's `ignore_seconds_flag = TRUE` does this only for data that never collects seconds; it **stops with an error** as soon as any record has seconds. The unit tests caught this. The code instead lets admiral flag the case `"S"` and then clears it, which follows the spec for any data. The tests cover complete times, missing seconds, missing minutes, missing time and partial dates. In this study every EXSTDTC is date-only, so all treated subjects have `TRTSTMF = "H"`.
* **ITTFL follows the spec, with a spec query.** The rule is implemented as written. In this legacy pilot DM, ARM is never blank: the 52 screen failures have `ARM = "Screen Failure"`, where SDTMIG 3.3+ would leave ARM null and use ARMNRS. So all 306 subjects get ITTFL = "Y", although DS has a RANDOMIZED record for only 254 of them. Rather than reinterpret the spec in code, the program logs both counts as a query for the study team.
* **LSTAVLDT uses this spec's four sources only:** VS, AE onset, DS, and the last valid dose. `pharmaverseadam::adsl` has a similar variable (LSTALVDT) built from different sources (AE start and end, LB, treatment end). The two differ for 63 subjects (by up to 266 days), and pharmaverseadam leaves screen failures missing while this spec's DS and VS dates give them a date. That is expected, not a defect: different rules give different dates.
* **Verification.** `02_qc_adsl.R` re-derives AGEGR9/N, TRTSDTM, TRTSTMF, ITTFL and LSTAVLDT from SDTM with plain dplyr/stringr, without admiral: **0 differences across 306 subjects.** This is a self-QC written by the same author, not an independent second programmer, so it confirms the implementation matches the author's reading of the spec. TRTSDTM also matches `pharmaverseadam::adsl`.

## Question 3 – TLG: adverse events reporting

**Inputs:** `pharmaverseadam::adae`, `pharmaverseadam::adsl`.

1. **`01_create_ae_summary_table.R` → `output/ae_summary_table.html`** (FDA Table 10 layout)
   * TEAEs (`TRTEMFL == "Y"`). Rows are AESOC with AETERM nested inside, plus an overall "Treatment Emergent AEs" row. Columns are ACTARM and Total. Cells are subject n (%).
   * `tbl_hierarchical(id = USUBJID, denominator = adsl)` counts each subject once per row. The denominator is the safety population (N = 86 / 72 / 96 / 254). `sort_hierarchical("descending")` sorts by frequency.
   * Matches the sample output exactly (e.g. 65 (76%), 68 (94%), 84 (88%)). The same numbers are saved to `ae_summary_table.csv`. The tests re-count every cell of every row (all 4 columns) from ADAE and check the formatting, including gtsummary's rounding of exact halves (9/72 = 12.5% → 13%, as in the sample).
2. **`02_create_visualizations.R`**
   * `output/ae_severity_by_treatment.png`: AE records (events, all of ADAE, as the brief specifies) by arm, stacked by AESEV. Colours and layout follow the sample output; a caption states what is counted.
   * `output/top10_ae_incidence.png`: the 10 AETERMs with the highest subject incidence, with exact 95% Clopper-Pearson CIs from `binom.test()`. Terms with equal counts (APPLICATION SITE IRRITATION and DERMATITIS, 21 each) are ordered as in the sample, and the rule is written in the code. There is no tie at the 10th place (17 vs 16).
   * **Denominator:** as in the sample output (n = 225), incidence is divided by the subjects in ADAE, i.e. those with at least one AE. The usual definition of incidence divides by the safety population (254); set `denom` to 254 for that. This is commented in the code.

## Question 4 – GenAI Clinical Data Assistant (Python, bonus)

`ClinicalTrialDataAgent` turns a free-text question into Pandas filters on the AE data and returns the number of unique subjects and their USUBJIDs.

```
question ─► prompt (schema + values in the data) ─► LLM ─► Pydantic parser ─► apply_filters() ─► n + USUBJIDs
                                                   {"target_column", "filter_value", "additional_filters"}
```

* **Schema definition.** `AE_SCHEMA` describes AESEV, AETERM, AESOC, AESER, AEREL and AEOUT: meaning, match type (exact or contains) and value synonyms, e.g. *related* → POSSIBLE/PROBABLE and *serious* → Y. At start-up the agent adds each column's actual values from the data, so the LLM knows which values exist. The schema is the only place column meaning is defined; the code has no per-question rules.
* **LLM.** With `OPENAI_API_KEY` set, the agent uses `ChatOpenAI` (`gpt-4o-mini`, temperature 0) through LangChain. Without a key it uses `MockSchemaLLM`, a LangChain chat model that reads **the same prompt** and returns **the same JSON**. It matches question phrases to the values and synonyms in the prompt, longest phrase first and tolerant of plurals. The brief allows a mock; the Prompt → Parse → Execute flow is identical either way.
* **Structured output.** `FilterSpec` holds the required `target_column` and `filter_value` (a value or a list of values), validated by Pydantic. Optional fields:
  * `require_all`: "and" rather than "or" within one column;
  * `additional_filters`: multi-condition questions ("moderate vomiting" → AETERM = VOMITING **and** AESEV = MODERATE);
  * `unsupported`: a reason, when the question can't be expressed as filters.

  Unknown columns are rejected.
* **Execution.** Exact columns use case-insensitive equality, so "PRURITUS" does not also return "APPLICATION SITE PRURITUS". AESOC uses contains, so "CARDIAC" finds "CARDIAC DISORDERS". Different filters are combined with AND.
* **"or" vs "and" within one column.** "headache **or** nausea" matches subjects with either term (26). "headache **and** nausea" sets `require_all`, and the executor then checks **per subject**, across records, that each term occurred: 2 subjects, the same as a direct Pandas check. `require_all` applies only when the user **named** several values. A synonym that expands to several values ("related" → POSSIBLE/PROBABLE) still means any of them, so "drug-related and serious events" gives the correct 2 subjects.
* **No silent or misleading answers.** The agent answers "could not map" (with the reason, and `n_subjects = None`) instead of returning 0, a broader set or the opposite set when:
  * a value doesn't exist in the data, e.g. "diarrhea" (the data says DIARRHOEA) or a value an LLM invents;
  * the question uses negation ("did **not** have headache", "**without**"), which positive filters can't express. A "not" inside a stored value is not a negation: "not recovered/not resolved" is an AEOUT value and is answered (210 subjects);
  * part of the question matches nothing. "heart attack" or "stomach ache" would otherwise widen to all cardiac or gastrointestinal AEs.

  The JSON contract has an `unsupported` field for this, and the prompt tells a real LLM to use it.

To run (from `question_4_python/`):

```bash
python test_agent.py
```

```bash
python -m pytest
```

To use the real model: `OPENAI_API_KEY=sk-... python test_agent.py`. The tests cover routing, "or" vs "and", synonyms, every kind of "could not map", checks that each answer equals a direct Pandas filter, and the real-LLM path (scripted chat-model replies through the same chain, including an invented value and an `unsupported` flag). Example (mock LLM):

```
Q: Give me the subjects who had Adverse events of Moderate severity.
   LLM JSON : {"target_column":"AESEV","filter_value":"MODERATE"}
   Unique subjects: 136
Q: Which patients reported Headache?
   LLM JSON : {"target_column":"AETERM","filter_value":"HEADACHE"}
   Unique subjects: 16
Q: Show me subjects with cardiac adverse events.
   LLM JSON : {"target_column":"AESOC","filter_value":"CARDIAC"}
   Unique subjects: 44
```

**Tested with a real LLM (recorded replies)**

A live OpenAI run wasn't possible: the available API account has no credits. Instead, **Claude (Anthropic) acted as the LLM**. It was given the agent's exact system prompt (schema, every value in the data, the rules and the JSON format instructions) and wrote one JSON reply per question. The replies are in `llm_recordings/claude_responses.json`. `run_recorded_llm.py` replays them through the agent's own chain (prompt → chat model → `PydanticOutputParser` → value checks → Pandas); only the network call is replaced. The recording stores a SHA-256 of the system prompt, and the replay stops if the prompt has changed since the replies were written. The log is `output/run_recorded_llm.log`.

| | 21 questions |
|---|---|
| Rule-based mock | 12 answered, 9 "could not map" |
| Real LLM (recorded) | **19 answered, 2 correctly declined** (negation; "stroke", which has no matching term) |

The LLM handles what the mock can't: "diarrhea" → DIARRHOEA (18), "heart attack" → MYOCARDIAL INFARCTION (10), "trouble sleeping" → INSOMNIA (4), "Did any subject die?" → AEOUT = FATAL (3), and phrasing like "during the study". Both paths agree on every question the mock can answer. A test checks the replayed answers against direct Pandas filters.

**Limitations**
* **The mock is a deliberately limited stand-in for the LLM**, which the brief allows when no API key is available. It is rule-based (stop words, negation words, "and"/"or"), and those rules are exactly what the real LLM replaces. It fails safe: unfamiliar phrasing such as "severe AEs during the study" or "Did any subject die?" is refused as "could not map", not answered wrongly. I chose not to keep adding rules to it, because the design is in the schema, the `FilterSpec` contract and the checks against the data, which are the same for the real LLM.
* The offline mock only recognises wording that appears in the schema or the data. "Stomach ache" or "heart attack" need a real LLM to map them to ABDOMINAL PAIN or MYOCARDIAL INFARCTION; with the mock they are reported as "could not map". Negative questions ("did not have …") are always reported as "could not map", because the output format has no way to express them.
* The live OpenAI call itself has not been run (no API credits); the `ChatOpenAI` wiring is covered only by a unit test that checks it is selected when a key is set. Real-LLM behaviour is shown with the recorded replies above, which are not a live API run and are fixed for this prompt. Its parsing and execution are tested with a scripted chat model.
* The prompt lists every value of each column. That is fine for this study (about 240 terms) but would not scale to a full MedDRA dictionary. A production version would first retrieve candidate terms (e.g. fuzzy or embedding search) and give only those to the LLM.
* An OR across different columns ("cardiac events or severe events") can't be expressed; filters on different columns are always combined with AND. The brief asks for one target column per question.

## Quality checks

| Check | Result |
|---|---|
| All programs run error-free (`run_all.sh`) | ✅ 9 / 9, with logs incl. package versions |
| Q1 vs `pharmaversesdtm::ds` | ✅ 850 / 850 records, 12 / 12 variables |
| Q2 re-derivation without admiral | ✅ 0 differences, 306 subjects |
| Q3 table cells re-counted | ✅ 1,016 / 1,016 |
| R unit tests (testthat) | ✅ 1,054 expectations passed, none skipped |
| Python unit tests (pytest) | ✅ 37 passed |
| `lintr` 3.4.0 (tidyverse style; `object_usage_linter` off for column names in dplyr/admiral code, `pipe_consistency_linter` off because the code uses `%>%` as the admiral docs do) | ✅ 0 findings |
| `ruff check` / `ruff format` | ✅ clean |

## What I learned

* `{sdtm.oak}`'s one-call-per-variable approach makes the aCRF annotations easy to trace in code. Its CT mapping needs exact collected values, and conditional mappings need care to keep the log clean.
* `{admiral}` turns rules like "last known alive date" into a short, declarative list of events. Its convenience flags have preconditions: `ignore_seconds_flag` assumes seconds are never collected. Unit tests on synthetic edge cases find this kind of problem before real data does.
* Checking derived data against the source (ITTFL vs DS milestones) catches issues that reading the spec alone misses, such as how this study codes screen failures in ARM. The right response is to implement the spec and raise the issue, not to quietly change the rule.

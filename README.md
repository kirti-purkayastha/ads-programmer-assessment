# Analytical Data Science Programmer – Coding Assessment

Solutions to the four assessment questions: an SDTM domain, an ADaM dataset and AE tables and figures (TLGs) with the Pharmaverse R packages, plus a GenAI clinical data assistant in Python.

| # | Question | Main packages | Folder | Verified by |
|---|----------|---------------|--------|-------------|
| 1 | SDTM DS (Disposition) domain | `{sdtm.oak}` | [`question_1_sdtm/`](question_1_sdtm) | Matches `pharmaversesdtm::ds` on all 850 records × 12 variables |
| 2 | ADaM ADSL (Subject-Level) dataset | `{admiral}` | [`question_2_adam/`](question_2_adam) | Independent re-derivation matches on all 306 subjects |
| 3 | TEAE summary table + 2 AE plots | `{gtsummary}`, `{ggplot2}` | [`question_3_tlg/`](question_3_tlg) | Every table cell re-counted independently; matches the sample output |
| 4 *(bonus)* | GenAI Clinical Data Assistant | LangChain, Pandas, Pydantic | [`question_4_python/`](question_4_python) | 17 pytest tests, incl. the LLM-reply path |

**Status:** `bash run_all.sh` runs every program, QC and test suite, and all of them pass. There are 295 R test expectations (testthat) and 17 Python tests (pytest). Both `lintr` (R) and `ruff` (Python) report zero findings.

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
│   ├── tests/test_clinical_agent.py    <- pytest unit tests
│   ├── adae.csv                        <- pharmaversesdtm::ae exported to CSV (input)
│   ├── requirements.txt, pyproject.toml
│   └── output/   test_agent.log, pytest.log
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

All paths are relative to the repository root, so run scripts from there; each one also runs on its own, e.g. `Rscript question_2_adam/create_adsl.R`. `run_all.sh` writes a log for every program, ending with the exit status and `sessionInfo()`. It exits non-zero if anything fails. Expected output:

```
question_1_sdtm/01_create_ds_domain.R                   OK
question_1_sdtm/02_qc_compare_ds.R                      OK
question_2_adam/create_adsl.R                           OK
question_2_adam/02_qc_adsl.R                            OK
question_3_tlg/01_create_ae_summary_table.R             OK
question_3_tlg/02_create_visualizations.R               OK
tests/run_tests.R                                       OK
question_4_python/test_agent.py                         OK
question_4_python/tests (pytest)                        OK
```

Package versions used: sdtm.oak 0.2.0, admiral 1.6.1, pharmaverseraw 0.1.1, pharmaversesdtm 1.6.0, pharmaverseadam 1.4.0, gtsummary 2.7.0, gt 1.4.0, ggplot2 3.4.4, dplyr 1.2.1, testthat 3.2.1; pandas 3.0.5, pydantic 2.13.5, langchain-core 1.9.4, langchain-openai 1.8.9.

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
* **CT spellings.** `{sdtm.oak}` matches raw values exactly. Four eCRF spellings differ from the brief's CT, e.g. "Completed" vs "Complete". They are added as extra collected values; the raw data is not edited.
* **"Randomized"** is not an NCOMPLT (C66727) term. CDISC CT has it in the Protocol Milestone codelist (C114118, C25196), so that term is added and every DSDECOD goes through `assign_ct()`.
* **Each CT mapping gets only its own records.** Called with `condition_add()`, `assign_ct()` checks every raw value against the CT and prints misleading "could not be mapped" messages. Each record type is therefore mapped from its own subset and the results are combined, which keeps the log clean.
* **No hard-coded identifiers or visit schedule.** USUBJID comes from DM and VISITNUM from SV. The script stops if a subject or visit is not found.
* **`derive_study_day()` side effect.** It converts the date to `Date`, which would also blank a partial date. It runs on a copy, so DSSTDTC stays an ISO 8601 character string.
* **Verification.** Built-in checks run on every execution. `02_qc_compare_ds.R` compares with `pharmaversesdtm::ds`, which was built from the same raw data: **all 850 records match on all 12 variables**.

## Question 2 – ADaM ADSL (`{admiral}`)

**Inputs:** `pharmaversesdtm::dm, vs, ex, ds, ae`. **Output:** `output/adsl.rds` / `adsl.csv` (306 subjects, one per DM subject).

DM is the starting point, as in the admiral ADSL vignette. The template variables (TRT01P/A, TRTSDT/TRTEDT, TRTEDTM, TRTDURD, SAFFL, EOSDT, EOSSTT) are derived too, because LSTAVLDT needs TRTEDTM. The spec rules are in `adsl_functions.R`, so they can be unit-tested.

| Variable | Implementation |
|---|---|
| AGEGR9 / AGEGR9N | `derive_vars_cat()` with a condition lookup: `<18`=1, `18 - 50`=2, `>50`=3 (missing age stays missing) |
| TRTSDTM / TRTSTMF | `derive_vars_dtm(highest_imputation = "h", time_imputation = "first")` on EX, then `derive_vars_merged(mode = "first")` over valid-dose records with a complete date |
| ITTFL | `"Y"` if ARM is populated, else `"N"` (see the data note below) |
| LSTAVLDT | `derive_vars_extreme_event(mode = "last")` over four events: VS (valid result, complete date), AE onset, DS start, ADSL.TRTEDTM. "Complete" means no date imputation |

**Design decisions**
* **Valid dose** (`EXDOSE > 0`, or `EXDOSE == 0` and EXTRT contains "PLACEBO") is defined once and used for TRTSDTM, TRTEDTM and SAFFL.
* **"Only seconds missing → no flag."** admiral's `ignore_seconds_flag = TRUE` does this only for data that never collects seconds; it **stops with an error** as soon as any record has seconds. The unit tests caught this. The code instead lets admiral flag the case `"S"` and then clears it, which follows the spec for any data. The tests cover complete times, missing seconds, missing minutes, missing time and partial dates. In this study every EXSTDTC is date-only, so all treated subjects have `TRTSTMF = "H"`.
* **ITTFL, a data note.** This legacy pilot DM never leaves ARM blank: the 52 screen failures have `ARM = "Screen Failure"`, where SDTMIG 3.3+ would leave ARM null and use ARMNRS. Read literally, the rule would flag all 306 subjects as randomized. ARM values that only say a subject was never assigned therefore count as missing. The result is checked against the data: ITTFL = "Y" for exactly the **254** subjects with a RANDOMIZED record in DS. The log prints both counts.
* **Verification.** `02_qc_adsl.R` re-derives AGEGR9/N, TRTSDTM, TRTSTMF, ITTFL and LSTAVLDT from SDTM with plain dplyr/stringr, without admiral. **0 differences across 306 subjects.** TRTSDTM also matches `pharmaverseadam::adsl`.

## Question 3 – TLG: adverse events reporting

**Inputs:** `pharmaverseadam::adae`, `pharmaverseadam::adsl`.

1. **`01_create_ae_summary_table.R` → `output/ae_summary_table.html`** (FDA Table 10 layout)
   * TEAEs (`TRTEMFL == "Y"`). Rows are AESOC with AETERM nested inside, plus an overall "Treatment Emergent AEs" row. Columns are ACTARM and Total. Cells are subject n (%).
   * `tbl_hierarchical(id = USUBJID, denominator = adsl)` counts each subject once per row. The denominator is the safety population (N = 86 / 72 / 96 / 254). `sort_hierarchical("descending")` sorts by frequency.
   * Matches the sample output exactly (e.g. 65 (76%), 68 (94%), 84 (88%)). The same numbers are saved to `ae_summary_table.csv`, and the tests re-count **every cell** independently.
2. **`02_create_visualizations.R`**
   * `output/ae_severity_by_treatment.png`: AE counts by arm, stacked by AESEV.
   * `output/top10_ae_incidence.png`: the 10 AETERMs with the highest subject incidence, with exact 95% Clopper-Pearson CIs from `binom.test()`.
   * **Denominator:** as in the sample, incidence uses the n = 225 subjects in ADAE. For incidence over the whole safety population, set `denom` to 254; this is commented in the code.

## Question 4 – GenAI Clinical Data Assistant (Python, bonus)

`ClinicalTrialDataAgent` turns a free-text question into Pandas filters on the AE data and returns the number of unique subjects and their USUBJIDs.

```
question ─► prompt (schema + values in the data) ─► LLM ─► Pydantic parser ─► apply_filters() ─► n + USUBJIDs
                                                   {"target_column", "filter_value", "additional_filters"}
```

* **Schema definition.** `AE_SCHEMA` describes AESEV, AETERM, AESOC, AESER, AEREL and AEOUT: meaning, match type (exact or contains) and value synonyms, e.g. *related* → POSSIBLE/PROBABLE and *serious* → Y. At start-up the agent adds each column's actual values from the data, so the LLM knows which values exist. The schema is the only place column meaning is defined; the code has no per-question rules.
* **LLM.** With `OPENAI_API_KEY` set, the agent uses `ChatOpenAI` (`gpt-4o-mini`, temperature 0) through LangChain. Without a key it uses `MockSchemaLLM`, a LangChain chat model that reads **the same prompt** and returns **the same JSON**. It matches question phrases to the values and synonyms in the prompt, longest phrase first and tolerant of plurals. The brief allows a mock; the Prompt → Parse → Execute flow is identical either way.
* **Structured output.** `FilterSpec` holds the required `target_column` and `filter_value` (a value or a list of values). Optional `additional_filters` handle multi-condition questions ("moderate vomiting" → AETERM = VOMITING **and** AESEV = MODERATE). Unknown columns are rejected.
* **Execution.** Exact columns use case-insensitive equality, so "PRURITUS" does not also return "APPLICATION SITE PRURITUS". AESOC uses contains, so "CARDIAC" finds "CARDIAC DISORDERS". Filters are combined with AND.

To run (from `question_4_python/`):

```bash
python test_agent.py
```

```bash
python -m pytest
```

To use the real model: `OPENAI_API_KEY=sk-... python test_agent.py`. The tests cover routing for 11 question types, checks that every answer equals a direct Pandas filter, and the real-LLM path (a scripted chat model returning fenced JSON through the same chain). Example (mock LLM):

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

*Limitation:* the offline mock only recognises wording that appears in the schema or the data. A question like "stomach ache" needs a real LLM to map it to ABDOMINAL PAIN; that is exactly what the LLM is for.

## Quality checks

| Check | Result |
|---|---|
| All programs run error-free (`run_all.sh`) | ✅ 9 / 9, with logs |
| Q1 vs `pharmaversesdtm::ds` | ✅ 850 / 850 records, 12 / 12 variables |
| Q2 independent re-derivation | ✅ 0 differences, 306 subjects |
| R unit tests (testthat) | ✅ 295 expectations passed |
| Python unit tests (pytest) | ✅ 17 passed |
| `lintr` (tidyverse style; `object_usage_linter` off for column names in dplyr/admiral code) | ✅ 0 findings |
| `ruff check` / `ruff format` | ✅ clean |

## What I learned

* `{sdtm.oak}`'s one-call-per-variable approach makes the aCRF annotations easy to trace in code. Its CT mapping needs exact collected values, and conditional mappings need care to keep the log clean.
* `{admiral}` turns rules like "last known alive date" into a short, declarative list of events. Its convenience flags have preconditions: `ignore_seconds_flag` assumes seconds are never collected. Unit tests on synthetic edge cases find this kind of problem before real data does.
* Independent double programming, and checking derived data against the source (ITTFL vs DS milestones), catch issues that reading the spec alone misses, such as how this study codes screen failures in ARM.

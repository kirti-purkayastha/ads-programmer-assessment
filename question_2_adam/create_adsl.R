# =============================================================================
# Program     : create_adsl.R
# Purpose     : Create the ADaM ADSL (Subject-Level Analysis Dataset) with
#               {admiral} and tidyverse tools.
# Input       : pharmaversesdtm::dm, ::vs, ::ex, ::ds, ::ae
# Output      : question_2_adam/output/adsl.rds, adsl.csv
#               question_2_adam/output/create_adsl.log (run log)
# Reference   : {admiral} ADSL vignette / Pharmaverse examples - ADSL
# Helpers     : question_2_adam/adsl_functions.R (spec rules, unit-tested in
#               tests/testthat/test-q2-adsl.R)
#
# Variables requested by the assessment (see the spec at each step):
#   AGEGR9 / AGEGR9N   Age groups "<18", "18 - 50", ">50"  (1, 2, 3)
#   TRTSDTM / TRTSTMF  First valid-dose exposure datetime + time imputation flag
#   ITTFL              Randomized flag (ARM populated)
#   LSTAVLDT           Last known alive date (VS, AE, DS, treatment end)
# Standard ADSL variables from the admiral template are derived as well
# (treatment variables, dates, duration, SAFFL, end of study), because
# LSTAVLDT needs TRTEDTM, and a reviewer expects them in an ADSL.
# =============================================================================

suppressPackageStartupMessages({
  library(admiral)
  library(pharmaversesdtm)
  library(dplyr)
  library(stringr)
})

# Paths are relative to the repository root:
#   Rscript question_2_adam/create_adsl.R
out_dir <- file.path("question_2_adam", "output")
dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)

source(file.path("question_2_adam", "adsl_functions.R"))

# -----------------------------------------------------------------------------
# 1. Read SDTM inputs
#    SAS-sourced data stores missing character values as "". Convert them to
#    NA so admiral's missing-value logic works.
# -----------------------------------------------------------------------------
dm <- convert_blanks_to_na(pharmaversesdtm::dm)
vs <- convert_blanks_to_na(pharmaversesdtm::vs)
ex <- convert_blanks_to_na(pharmaversesdtm::ex)
ds <- convert_blanks_to_na(pharmaversesdtm::ds)
ae <- convert_blanks_to_na(pharmaversesdtm::ae)

# DM is the basis of ADSL: one record per subject.
adsl <- dm %>%
  select(-DOMAIN)

# -----------------------------------------------------------------------------
# 2. Treatment variables (admiral template)
# -----------------------------------------------------------------------------
no_treatment_arms <- c("Screen Failure", "Not Assigned", "Not Treated")

adsl <- adsl %>%
  mutate(
    TRT01P = if_else(ARM %in% no_treatment_arms, "No Treatment", ARM),
    TRT01A = if_else(ACTARM %in% no_treatment_arms, "No Treatment", ACTARM)
  )

# -----------------------------------------------------------------------------
# 3. AGEGR9 / AGEGR9N
#    Spec: age groups "<18", "18 - 50", ">50" from DM.AGE, numbered 1, 2, 3.
#    derive_vars_cat() applies the condition lookup `agegr9_lookup`
#    (adsl_functions.R). Missing age stays missing.
# -----------------------------------------------------------------------------
adsl <- adsl %>%
  derive_vars_cat(definition = agegr9_lookup)

# -----------------------------------------------------------------------------
# 4. TRTSDTM / TRTSTMF (and TRTEDTM / TRTETMF, needed for LSTAVLDT)
#    Spec: datetime of the first exposure record (EX.EXSTDTC, sorted by
#    date/time) among records where the subject received a valid dose
#    (`valid_dose`) and the date part of EXSTDTC is complete. Missing time is
#    imputed as 00:00:00; TRTSTMF is not set when only seconds are missing.
#    `impute_ex_datetimes()` (adsl_functions.R) holds the derive_vars_dtm()
#    settings. A partial date gives EXSTDTM = NA, which the filter drops.
# -----------------------------------------------------------------------------
ex_ext <- impute_ex_datetimes(ex)

adsl <- adsl %>%
  # First valid exposure -> treatment start datetime + imputation flag
  derive_vars_merged(
    dataset_add = ex_ext,
    filter_add = !!valid_dose & !is.na(EXSTDTM),
    new_vars = exprs(TRTSDTM = EXSTDTM, TRTSTMF = EXSTTMF),
    order = exprs(EXSTDTM, EXSEQ),
    mode = "first",
    by_vars = exprs(STUDYID, USUBJID)
  ) %>%
  # Last valid exposure -> treatment end datetime
  derive_vars_merged(
    dataset_add = ex_ext,
    filter_add = !!valid_dose & !is.na(EXENDTM),
    new_vars = exprs(TRTEDTM = EXENDTM, TRTETMF = EXENTMF),
    order = exprs(EXENDTM, EXSEQ),
    mode = "last",
    by_vars = exprs(STUDYID, USUBJID)
  ) %>%
  # Date parts and treatment duration
  derive_vars_dtm_to_dt(source_vars = exprs(TRTSDTM, TRTEDTM)) %>%
  derive_var_trtdurd() %>%
  # Safety population: received at least one valid dose
  derive_var_merged_exist_flag(
    dataset_add = ex,
    by_vars = exprs(STUDYID, USUBJID),
    new_var = SAFFL,
    condition = !!valid_dose,
    false_value = "N",
    missing_value = "N"
  )

# -----------------------------------------------------------------------------
# 5. ITTFL
#    Spec: "Y" if DM.ARM is not missing, else "N" (randomized subjects).
#    Data note: this legacy CDISC pilot DM never leaves ARM blank. The 52
#    screen failures have ARM = "Screen Failure" (SDTMIG 3.3+ would leave ARM
#    null and give the reason in ARMNRS). Read literally, the rule would flag
#    every subject, screen failures included, as randomized. derive_ittfl()
#    therefore treats ARM values that only say "never assigned" as missing.
#    Section 9 checks the result against the RANDOMIZED milestone in DS and
#    logs the literal count for transparency.
# -----------------------------------------------------------------------------
adsl <- adsl %>%
  mutate(ITTFL = derive_ittfl(ARM))

# -----------------------------------------------------------------------------
# 6. End of study (admiral template): EOSDT, EOSSTT
# -----------------------------------------------------------------------------
ds_ext <- derive_vars_dt(ds, dtc = DSSTDTC, new_vars_prefix = "DSST")

format_eosstt <- function(x) {
  case_when(
    x %in% "COMPLETED" ~ "COMPLETED",
    x %in% "SCREEN FAILURE" ~ NA_character_,
    TRUE ~ "DISCONTINUED"
  )
}

adsl <- adsl %>%
  derive_vars_merged(
    dataset_add = ds_ext,
    by_vars = exprs(STUDYID, USUBJID),
    new_vars = exprs(EOSDT = DSSTDT),
    filter_add = DSCAT == "DISPOSITION EVENT" & DSDECOD != "SCREEN FAILURE"
  ) %>%
  derive_vars_merged(
    dataset_add = ds,
    by_vars = exprs(STUDYID, USUBJID),
    filter_add = DSCAT == "DISPOSITION EVENT",
    new_vars = exprs(EOSSTT = format_eosstt(DSDECOD)),
    missing_values = exprs(EOSSTT = "ONGOING")
  )

# -----------------------------------------------------------------------------
# 7. LSTAVLDT - last known alive date
#    Spec: the latest of
#      (1) last complete VS date with a valid result
#          (VSSTRESN and VSSTRESC not both missing)
#      (2) last complete AE onset date (date part of AESTDTC)
#      (3) last complete disposition date (date part of DSSTDTC)
#      (4) last date of treatment with a valid dose (date part of TRTEDTM)
#
#    "Complete" means no date imputation: convert_dtc_to_dt() with the
#    default highest_imputation = "n" gives NA for partial dates, and those
#    records are dropped by the !is.na() conditions.
#    derive_vars_extreme_event() pools the candidate dates from all four
#    sources and keeps the latest per subject (mode = "last").
# -----------------------------------------------------------------------------
adsl <- adsl %>%
  derive_vars_extreme_event(
    by_vars = exprs(STUDYID, USUBJID),
    events = list(
      # (1) Vital signs with a valid result and a complete date
      event(
        dataset_name = "vs",
        order = exprs(VSDTC, VSSEQ),
        condition = !(is.na(VSSTRESN) & is.na(VSSTRESC)) &
          !is.na(convert_dtc_to_dt(VSDTC)),
        set_values_to = exprs(LSTAVLDT = convert_dtc_to_dt(VSDTC), seq = VSSEQ)
      ),
      # (2) AE onset with a complete date
      event(
        dataset_name = "ae",
        order = exprs(AESTDTC, AESEQ),
        condition = !is.na(convert_dtc_to_dt(AESTDTC)),
        set_values_to = exprs(
          LSTAVLDT = convert_dtc_to_dt(AESTDTC),
          seq = AESEQ
        )
      ),
      # (3) Any disposition record with a complete date
      event(
        dataset_name = "ds",
        order = exprs(DSSTDTC, DSSEQ),
        condition = !is.na(convert_dtc_to_dt(DSSTDTC)),
        set_values_to = exprs(
          LSTAVLDT = convert_dtc_to_dt(DSSTDTC),
          seq = DSSEQ
        )
      ),
      # (4) Last valid-dose treatment date from ADSL.TRTEDTM
      event(
        dataset_name = "adsl",
        condition = !is.na(TRTEDTM),
        set_values_to = exprs(LSTAVLDT = as.Date(TRTEDTM), seq = 0)
      )
    ),
    source_datasets = list(vs = vs, ae = ae, ds = ds, adsl = adsl),
    tmp_event_nr_var = event_nr,
    order = exprs(LSTAVLDT, seq, event_nr),
    mode = "last",
    new_vars = exprs(LSTAVLDT)
  )

# -----------------------------------------------------------------------------
# 8. Labels and variable order
# -----------------------------------------------------------------------------
new_labels <- c(
  AGEGR9 = "Pooled Age Group 9", AGEGR9N = "Pooled Age Group 9 (N)",
  TRT01P = "Planned Treatment for Period 01",
  TRT01A = "Actual Treatment for Period 01",
  TRTSDTM = "Datetime of First Exposure to Treatment",
  TRTSTMF = "Time of First Exposure Imput. Flag",
  TRTEDTM = "Datetime of Last Exposure to Treatment",
  TRTETMF = "Time of Last Exposure Imput. Flag",
  TRTSDT = "Date of First Exposure to Treatment",
  TRTEDT = "Date of Last Exposure to Treatment",
  TRTDURD = "Total Treatment Duration (Days)",
  SAFFL = "Safety Population Flag", ITTFL = "Intent-To-Treat Population Flag",
  EOSDT = "End of Study Date", EOSSTT = "End of Study Status",
  LSTAVLDT = "Last Known Alive Date"
)
for (v in names(new_labels)) attr(adsl[[v]], "label") <- new_labels[[v]]

adsl <- adsl %>%
  relocate(
    STUDYID, USUBJID, SUBJID, SITEID, AGE, AGEU, AGEGR9, AGEGR9N,
    SEX, RACE, ETHNIC,
    ARM, ACTARM, TRT01P, TRT01A, ITTFL, SAFFL,
    TRTSDTM, TRTSTMF, TRTSDT, TRTEDTM, TRTETMF, TRTEDT, TRTDURD,
    EOSDT, EOSSTT, LSTAVLDT
  ) %>%
  arrange(USUBJID)

# -----------------------------------------------------------------------------
# 9. Checks
# -----------------------------------------------------------------------------
n_randomized_ds <- n_distinct(ds$USUBJID[ds$DSDECOD == "RANDOMIZED"])

stopifnot(
  nrow(adsl) == nrow(dm),                       # one record per DM subject
  !anyDuplicated(adsl$USUBJID),
  sum(adsl$ITTFL == "Y") == n_randomized_ds,    # ITTFL agrees with DS milestone
  # every non-missing age is grouped
  all(is.na(adsl$AGE) == is.na(adsl$AGEGR9)),
  # alive at least until the last dose
  all(adsl$LSTAVLDT >= adsl$TRTEDT, na.rm = TRUE)
)

cat("ADSL records:", nrow(adsl), "\n\n")
cat("AGEGR9 x AGEGR9N:\n")
print(as.data.frame(count(adsl, AGEGR9, AGEGR9N)))
cat("\nITTFL by ARM (subjects with a RANDOMIZED record in DS:",
    n_randomized_ds, ")\n")
print(as.data.frame(count(adsl, ARM, ITTFL)))
cat("For comparison, a literal 'ARM is not NA' rule would flag",
    sum(!is.na(adsl$ARM)), "of", nrow(adsl),
    "subjects as randomized, including the screen failures.\n")
cat("\nTRTSTMF (all EXSTDTC values are date-only,",
    "so the time is imputed -> 'H'):\n")
print(as.data.frame(count(adsl, TRTSTMF)))
cat("\nSubjects with TRTSDTM:", sum(!is.na(adsl$TRTSDTM)),
    " | with LSTAVLDT:", sum(!is.na(adsl$LSTAVLDT)), "\n\n")
cat("Requested variables, first 10 subjects:\n")
adsl %>%
  select(USUBJID, AGE, AGEGR9, AGEGR9N, ARM, ITTFL,
         TRTSDTM, TRTSTMF, TRTEDTM, LSTAVLDT) %>%
  mutate(across(c(TRTSDTM, TRTEDTM), ~ format(.x, "%Y-%m-%d %H:%M:%S"))) %>%
  head(10) %>%
  as.data.frame() %>%
  print()

# -----------------------------------------------------------------------------
# 10. Save
# -----------------------------------------------------------------------------
saveRDS(adsl, file.path(out_dir, "adsl.rds"))
write.csv(adsl, file.path(out_dir, "adsl.csv"), row.names = FALSE, na = "")
cat("\nSaved:", file.path(out_dir, c("adsl.rds", "adsl.csv")), sep = "\n  ")

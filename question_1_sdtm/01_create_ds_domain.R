# =============================================================================
# Program : 01_create_ds_domain.R
# Purpose : Create the SDTM DS (Disposition) domain from raw eCRF data with
#           {sdtm.oak}.
# Inputs  : pharmaverseraw::ds_raw       raw disposition eCRF data
#           question_1_sdtm/sdtm_ct.csv  study controlled terminology
#           pharmaversesdtm::dm          USUBJID and reference start date
#           pharmaversesdtm::sv          visit numbers (VISIT -> VISITNUM)
# Outputs : question_1_sdtm/output/ds.rds, ds.csv
# Run     : Rscript question_1_sdtm/01_create_ds_domain.R  (from repo root)
# Spec    : Subject Disposition aCRF "General Notes" (pharmaverseraw),
#           SDTMIG v3.4 DS domain
#
# aCRF mapping rules
#   DSTERM  : OTHERSP if populated, else IT.DSTERM
#   DSDECOD : OTHERSP if populated, else IT.DSDECOD mapped through the CT
#   DSCAT   : OTHER EVENT when OTHERSP is populated; PROTOCOL MILESTONE
#             when IT.DSDECOD is Randomized; DISPOSITION EVENT otherwise
#   DSDTC   : DSDTCOL (mm-dd-yyyy) + DSTMCOL (hh:mm) as ISO 8601
#   DSSTDTC : IT.DSSTDAT (mm-dd-yyyy) as ISO 8601
# =============================================================================

suppressPackageStartupMessages({
  library(sdtm.oak)
  library(dplyr)
  library(stringr)
})

out_dir <- file.path("question_1_sdtm", "output")
dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)

# -----------------------------------------------------------------------------
# 1. Inputs
# -----------------------------------------------------------------------------
dm <- pharmaversesdtm::dm
sv <- pharmaversesdtm::sv
study_ct <- read.csv(
  file.path("question_1_sdtm", "sdtm_ct.csv"),
  stringsAsFactors = FALSE
)

# {sdtm.oak} maps a raw value by exact match against the CT columns
# `collected_value` and `term_synonyms` (several values separated by ";").
# The study_ct given in the brief does not list the spelling the eCRF uses for
# four NCOMPLT reasons (e.g. eCRF "Completed" vs CT "Complete"), so those
# spellings are added as collected values. The raw data and sdtm_ct.csv are
# left untouched. In production this would also be raised as a query to
# whoever maintains the study CT, so the CT file itself gets corrected.
extra_collected <- c(
  "COMPLETED"                   = "Completed",
  "SCREEN FAILURE"              = "Screen Failure",
  "LOST TO FOLLOW-UP"           = "Lost to Follow-Up",
  "STUDY TERMINATED BY SPONSOR" = "Study Terminated by Sponsor"
)

study_ct <- study_ct %>%
  mutate(
    collected_value = if_else(
      codelist_code == "C66727" & term_value %in% names(extra_collected),
      paste(collected_value, extra_collected[term_value], sep = "; "),
      collected_value
    )
  ) %>%
  # "Randomized" is a protocol milestone, not a completion/discontinuation
  # reason, so it is not in NCOMPLT (C66727). CDISC CT has it in the Protocol
  # Milestone codelist (C114118, term C25196). Adding it lets every DSDECOD
  # value go through the CT.
  bind_rows(
    tibble::tibble(
      codelist_code = "C114118",
      term_code = "C25196",
      term_value = "RANDOMIZED",
      collected_value = "Randomized",
      term_preferred_term = "Randomization",
      term_synonyms = NA_character_
    )
  )

# -----------------------------------------------------------------------------
# 2. Raw data with oak id variables
#    oak_id / raw_source / patient_number are the keys {sdtm.oak} uses to join
#    every mapped variable back to its raw record.
# -----------------------------------------------------------------------------
ds_raw <- pharmaverseraw::ds_raw %>%
  generate_oak_id_vars(pat_var = "PATNUM", raw_src = "ds_raw")

# The three aCRF record types. Every record is exactly one of them.
raw_other <- filter(ds_raw, !is.na(OTHERSP))
raw_rand <- filter(ds_raw, is.na(OTHERSP), IT.DSDECOD == "Randomized")
raw_disp <- filter(ds_raw, is.na(OTHERSP), IT.DSDECOD != "Randomized")

stopifnot(
  nrow(raw_other) + nrow(raw_rand) + nrow(raw_disp) == nrow(ds_raw)
)

# -----------------------------------------------------------------------------
# 3. Topic variable DSTERM
#    condition_add() flags the records a mapping applies to; a later mapping
#    into the same variable fills only its own flagged records.
# -----------------------------------------------------------------------------
ds <-
  assign_no_ct(
    raw_dat = condition_add(ds_raw, is.na(OTHERSP)),
    raw_var = "IT.DSTERM",
    tgt_var = "DSTERM",
    id_vars = oak_id_vars()
  ) %>%
  assign_no_ct(
    raw_dat = condition_add(ds_raw, !is.na(OTHERSP)),
    raw_var = "OTHERSP",
    tgt_var = "DSTERM",
    id_vars = oak_id_vars()
  )

# -----------------------------------------------------------------------------
# 4. DSDECOD
#    Each record type is mapped into its own working variable, which are then
#    combined. The CT mappings get only the records they apply to, so the CT
#    check inside assign_ct() sees exactly the values it has to map.
# -----------------------------------------------------------------------------
ds <- ds %>%
  # Completion/discontinuation reasons through NCOMPLT (C66727)
  assign_ct(
    raw_dat = raw_disp,
    raw_var = "IT.DSDECOD",
    tgt_var = "decod_ncomplt",
    ct_spec = study_ct,
    ct_clst = "C66727",
    id_vars = oak_id_vars()
  ) %>%
  # Randomization through Protocol Milestone (C114118)
  assign_ct(
    raw_dat = raw_rand,
    raw_var = "IT.DSDECOD",
    tgt_var = "decod_milestone",
    ct_spec = study_ct,
    ct_clst = "C114118",
    id_vars = oak_id_vars()
  ) %>%
  # OTHERSP populated -> DSDECOD = OTHERSP
  assign_no_ct(
    raw_dat = raw_other,
    raw_var = "OTHERSP",
    tgt_var = "decod_other",
    id_vars = oak_id_vars()
  ) %>%
  mutate(DSDECOD = coalesce(decod_ncomplt, decod_milestone, decod_other)) %>%
  select(-c(decod_ncomplt, decod_milestone, decod_other))

# -----------------------------------------------------------------------------
# 5. DSCAT and timing variables
# -----------------------------------------------------------------------------
ds <- ds %>%
  hardcode_no_ct(
    raw_dat = condition_add(ds_raw, !is.na(OTHERSP)),
    raw_var = "OTHERSP",
    tgt_var = "DSCAT",
    tgt_val = "OTHER EVENT",
    id_vars = oak_id_vars()
  ) %>%
  hardcode_no_ct(
    raw_dat = condition_add(
      ds_raw, is.na(OTHERSP) & IT.DSDECOD == "Randomized"
    ),
    raw_var = "IT.DSDECOD",
    tgt_var = "DSCAT",
    tgt_val = "PROTOCOL MILESTONE",
    id_vars = oak_id_vars()
  ) %>%
  hardcode_no_ct(
    raw_dat = condition_add(
      ds_raw, is.na(OTHERSP) & IT.DSDECOD != "Randomized"
    ),
    raw_var = "IT.DSDECOD",
    tgt_var = "DSCAT",
    tgt_val = "DISPOSITION EVENT",
    id_vars = oak_id_vars()
  ) %>%
  # DSDTC: collection date + time as ISO 8601
  assign_datetime(
    raw_dat = ds_raw,
    raw_var = c("DSDTCOL", "DSTMCOL"),
    tgt_var = "DSDTC",
    raw_fmt = c("m-d-y", "H:M"),
    id_vars = oak_id_vars()
  ) %>%
  # DSSTDTC: start date of the disposition event as ISO 8601
  assign_datetime(
    raw_dat = ds_raw,
    raw_var = "IT.DSSTDAT",
    tgt_var = "DSSTDTC",
    raw_fmt = "m-d-y",
    id_vars = oak_id_vars()
  ) %>%
  # VISIT: the eCRF visit (folder) name
  assign_no_ct(
    raw_dat = ds_raw,
    raw_var = "INSTANCE",
    tgt_var = "VISIT",
    id_vars = oak_id_vars()
  )

# -----------------------------------------------------------------------------
# 6. Identifiers and VISITNUM from the study's own SDTM data
#    USUBJID comes from DM (raw PATNUM = DM SITEID-SUBJID) and VISITNUM from
#    SV (Subject Visits), so neither the subject id format nor the visit
#    schedule is hard-coded. The raw eCRF data has only the visit name, and
#    the brief lists no visit schedule, so SV is the study's own source for
#    VISITNUM (the pharmaverse data has no TV domain).
# -----------------------------------------------------------------------------
subject_keys <- dm %>%
  transmute(
    patient_number = paste(SITEID, SUBJID, sep = "-"),
    STUDYID,
    USUBJID
  )

visit_keys <- sv %>%
  distinct(VISIT, VISITNUM)

stopifnot(!anyDuplicated(visit_keys$VISIT))  # one number per visit name

ds <- ds %>%
  mutate(VISIT = toupper(VISIT)) %>%
  left_join(subject_keys, by = "patient_number") %>%
  left_join(visit_keys, by = "VISIT")

stopifnot(
  "Raw subject not found in DM" = !anyNA(ds$USUBJID),
  "Visit not found in SV" = !anyNA(ds$VISITNUM[!is.na(ds$VISIT)])
)

# -----------------------------------------------------------------------------
# 7. DOMAIN, DSSEQ, DSSTDY
# -----------------------------------------------------------------------------
ds <- ds %>%
  mutate(
    DOMAIN = "DS",
    # Submitted terms in upper case
    DSTERM = toupper(DSTERM),
    DSDECOD = toupper(DSDECOD),
    # --DTC variables are ISO 8601 character strings
    DSDTC = as.character(DSDTC),
    DSSTDTC = as.character(DSSTDTC)
  ) %>%
  # DSSEQ: per subject, by event date, then by eCRF record order
  derive_seq(
    tgt_var = "DSSEQ",
    rec_vars = c("USUBJID", "DSSTDTC", "oak_id")
  )

# DSSTDY: study day of DSSTDTC relative to DM.RFSTDTC (no day 0).
# derive_study_day() converts its target date to Date (which would also blank
# a partial date), so it runs on a copy and only DSSTDY is kept.
ds <- ds %>%
  left_join(
    derive_study_day(
      sdtm_in = select(ds, oak_id, USUBJID, DSSTDTC),
      dm_domain = dm,
      tgdt = "DSSTDTC",
      refdt = "RFSTDTC",
      study_day_var = "DSSTDY"
    ) %>%
      select(oak_id, DSSTDY),
    by = "oak_id"
  )

# -----------------------------------------------------------------------------
# 8. Final variables and labels
# -----------------------------------------------------------------------------
ds_labels <- c(
  STUDYID  = "Study Identifier",
  DOMAIN   = "Domain Abbreviation",
  USUBJID  = "Unique Subject Identifier",
  DSSEQ    = "Sequence Number",
  DSTERM   = "Reported Term for the Disposition Event",
  DSDECOD  = "Standardized Disposition Term",
  DSCAT    = "Category for Disposition Event",
  VISITNUM = "Visit Number",
  VISIT    = "Visit Name",
  DSDTC    = "Date/Time of Collection",
  DSSTDTC  = "Start Date/Time of Disposition Event",
  DSSTDY   = "Study Day of Start of Disposition Event"
)

ds <- ds %>%
  select(all_of(names(ds_labels))) %>%
  arrange(USUBJID, DSSEQ)

for (v in names(ds_labels)) attr(ds[[v]], "label") <- ds_labels[[v]]

# -----------------------------------------------------------------------------
# 9. Checks
# -----------------------------------------------------------------------------
ct_terms <- study_ct$term_value[
  study_ct$codelist_code %in% c("C66727", "C114118")
]
coded_decod <- ds$DSDECOD[ds$DSCAT != "OTHER EVENT"]

stopifnot(
  "One DS record per raw record" = nrow(ds) == nrow(ds_raw),
  "USUBJID + DSSEQ is unique" = !anyDuplicated(ds[c("USUBJID", "DSSEQ")]),
  "DSTERM, DSDECOD, DSCAT populated" =
    !anyNA(ds$DSTERM) && !anyNA(ds$DSDECOD) && !anyNA(ds$DSCAT),
  "DSDECOD is a CT term" = all(coded_decod %in% ct_terms),
  "DSSTDTC is ISO 8601" =
    all(str_detect(ds$DSSTDTC, "^\\d{4}-\\d{2}-\\d{2}$"), na.rm = TRUE)
)

cat("Checks passed: record count, unique key, required variables populated,",
    "DSDECOD in CT, ISO 8601 dates.\n\n")
cat("DS records:", nrow(ds), "| subjects:", n_distinct(ds$USUBJID), "\n\n")
cat("DSCAT x DSDECOD:\n")
print(as.data.frame(count(ds, DSCAT, DSDECOD)))
cat("\nFirst 10 records:\n")
print(as.data.frame(head(ds, 10)))

# -----------------------------------------------------------------------------
# 10. Save
# -----------------------------------------------------------------------------
saveRDS(ds, file.path(out_dir, "ds.rds"))
write.csv(ds, file.path(out_dir, "ds.csv"), row.names = FALSE, na = "")
cat("\nSaved:", file.path(out_dir, c("ds.rds", "ds.csv")), sep = "\n  ")

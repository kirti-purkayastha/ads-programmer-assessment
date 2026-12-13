# =============================================================================
# Program     : 01_create_ae_summary_table.R
# Purpose     : Summary table of treatment-emergent adverse events (TEAEs) by
#               System Organ Class and Reported Term, with {gtsummary}.
#               Layout follows FDA Standard Safety Table 10.
# Input       : pharmaverseadam::adae, pharmaverseadam::adsl
# Outputs     : in question_3_tlg/output: the HTML table, and a CSV with the
#               same numbers (machine-readable, used by the tests)
#               question_3_tlg/output/01_create_ae_summary_table.log
#
# Specification:
#   - TEAEs: ADAE records with TRTEMFL == "Y"
#   - Rows: AESOC and AETERM nested within it, plus an overall
#     "Treatment Emergent AEs" row (any TEAE)
#   - Columns: actual treatment arm (ACTARM) and a Total column
#   - Cells: n (%) of SUBJECTS. A subject is counted once per row, however
#     many events they had.
#   - Denominator (N): safety population per arm from ADSL (SAFFL == "Y").
#     Screen failures were never dosed and are excluded.
#   - Sorting: SOCs, and terms within each SOC, by descending frequency
# =============================================================================

suppressPackageStartupMessages({
  library(gtsummary)
  library(gt)
  library(dplyr)
})

out_dir <- file.path("question_3_tlg", "output")
dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)

# -----------------------------------------------------------------------------
# 1. Data
# -----------------------------------------------------------------------------
adsl <- pharmaverseadam::adsl %>%
  filter(SAFFL == "Y") # denominator population

adae <- pharmaverseadam::adae %>%
  filter(
    TRTEMFL == "Y",                 # treatment-emergent only
    USUBJID %in% adsl$USUBJID       # within the safety population
  )

cat("Safety population by arm:\n")
print(as.data.frame(count(adsl, ACTARM)))
cat("\nTEAE records:", nrow(adae),
    "| subjects with >= 1 TEAE:", n_distinct(adae$USUBJID), "\n")

# -----------------------------------------------------------------------------
# 2. Hierarchical table
#    tbl_hierarchical() counts unique subjects (id = USUBJID) at each level,
#    with ADSL as denominator so the header shows the arm N.
# -----------------------------------------------------------------------------
tbl <- tbl_hierarchical(
  data = adae,
  variables = c(AESOC, AETERM),
  by = ACTARM,
  id = USUBJID,
  denominator = adsl,
  overall_row = TRUE,
  label = list(
    ..ard_hierarchical_overall.. = "Treatment Emergent AEs",
    AESOC = "Primary System Organ Class",
    AETERM = "Reported Term for the Adverse Event"
  )
) %>%
  add_overall(last = TRUE, col_label = "**Total**  \nN = {style_number(N)}") %>%
  # Descending frequency at SOC and term level (ties: alphabetical)
  sort_hierarchical(sort = "descending") %>%
  modify_header(
    label ~ paste0(
      "**Primary System Organ Class**  \n",
      "&nbsp;&nbsp;&nbsp;&nbsp;**Reported Term for the Adverse Event**"
    )
  ) %>%
  modify_caption(paste(
    "**Table 10. Subjects with Treatment-Emergent Adverse Events",
    "by System Organ Class and Reported Term (Safety Population)**"
  )) %>%
  modify_footnote_header(
    footnote = paste(
      "n (%) = number (percentage) of subjects with at least one event.",
      "A subject is counted once per row.",
      "N = subjects in the safety population."
    ),
    columns = all_stat_cols()
  )

# Plain-text version of the table: printed to the log and saved as CSV
# `row_level` comes from the table body: "overall", "AESOC" or "AETERM".
tbl_data <- as_tibble(tbl, col_labels = FALSE) %>%
  mutate(
    row_level = recode(
      tbl$table_body$variable,
      ..ard_hierarchical_overall.. = "overall"
    ),
    .before = 1
  ) %>%
  rename(
    row_label = label,
    placebo = stat_1, xanomeline_high = stat_2, xanomeline_low = stat_3,
    total = stat_0
  )
cat("\nTable preview (first 25 rows):\n")
print(as.data.frame(head(tbl_data, 25)), right = FALSE)

# -----------------------------------------------------------------------------
# 3. Save as HTML
# -----------------------------------------------------------------------------
gt_tbl <- as_gt(tbl) %>%
  cols_width(starts_with("stat_") ~ px(130)) %>% # keep "n (%)" on one line
  tab_source_note(paste(
    "Source: pharmaverseadam::adae (TRTEMFL = 'Y'),",
    "pharmaverseadam::adsl (SAFFL = 'Y')."
  ))

out_file <- file.path(out_dir, "ae_summary_table.html")
gtsave(gt_tbl, out_file)
csv_file <- file.path(out_dir, "ae_summary_table.csv")
write.csv(tbl_data, csv_file, row.names = FALSE)
cat("\nSaved:", out_file, csv_file, sep = "\n  ")

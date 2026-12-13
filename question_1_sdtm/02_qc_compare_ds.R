# =============================================================================
# Program : 02_qc_compare_ds.R
# Purpose : Independent QC of the DS domain built in 01_create_ds_domain.R.
#           pharmaversesdtm::ds was derived from the same raw data
#           (pharmaverseraw::ds_raw), so it serves as the reference.
#           Every requested variable is compared record by record.
# Run     : Rscript question_1_sdtm/02_qc_compare_ds.R   (from the repo root)
# =============================================================================

suppressPackageStartupMessages({
  library(dplyr)
})

ds_prod <- readRDS(file.path("question_1_sdtm", "output", "ds.rds"))
ds_ref <- pharmaversesdtm::ds

vars <- c(
  "STUDYID", "DOMAIN", "USUBJID", "DSSEQ", "DSTERM", "DSDECOD", "DSCAT",
  "VISITNUM", "VISIT", "DSDTC", "DSSTDTC", "DSSTDY"
)

# Strip labels and blank strings so only values are compared
normalise <- function(d) {
  d %>%
    select(all_of(vars)) %>%
    mutate(across(everything(), ~ {
      x <- as.vector(.x)
      if (is.character(x)) x[x == ""] <- NA
      x
    })) %>%
    arrange(USUBJID, DSSEQ)
}

prod <- normalise(ds_prod)
ref <- normalise(ds_ref)

cat("Records  - production:", nrow(prod), " reference:", nrow(ref), "\n")
cat("Subjects - production:", n_distinct(prod$USUBJID),
    " reference:", n_distinct(ref$USUBJID), "\n\n")

# DSSEQ is a derived sort key and its order may legitimately differ, so
# compare on content: match records on all variables except DSSEQ.
content_vars <- setdiff(vars, "DSSEQ")
only_prod <- anti_join(prod, ref, by = content_vars)
only_ref <- anti_join(ref, prod, by = content_vars)

cat("Records in production but not in reference:", nrow(only_prod), "\n")
cat("Records in reference but not in production:", nrow(only_ref), "\n")

# Per-variable agreement, aligning records on USUBJID + DSSEQ
cmp <- inner_join(
  prod, ref,
  by = c("USUBJID", "DSSEQ"), suffix = c(".prod", ".ref")
)
cat("\nPer-variable agreement (records aligned on USUBJID + DSSEQ):\n")
total_diff <- 0
for (v in setdiff(vars, c("USUBJID", "DSSEQ"))) {
  a <- cmp[[paste0(v, ".prod")]]
  b <- cmp[[paste0(v, ".ref")]]
  same <- (a == b & !is.na(a) & !is.na(b)) | (is.na(a) & is.na(b))
  n_diff <- sum(!same)
  total_diff <- total_diff + n_diff
  cat(sprintf("  %-9s %4d differences\n", v, n_diff))
}

if (nrow(only_prod) == 0 && nrow(only_ref) == 0 && total_diff == 0) {
  cat("\nQC RESULT: PASS - production DS matches pharmaversesdtm::ds",
      "on all requested variables.\n")
} else {
  cat("\nQC RESULT: DIFFERENCES FOUND - first unmatched records:\n")
  print(as.data.frame(head(only_prod, 10)))
  print(as.data.frame(head(only_ref, 10)))
  stop("QC failed: production DS differs from pharmaversesdtm::ds")
}

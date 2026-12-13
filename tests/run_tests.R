# Runs the R unit tests for Questions 1-3 (from the repository root, after
# the question scripts have produced their outputs).
#
# The run fails if any test fails, errors or is skipped. A skipped test is
# treated as a failure because testthat (>= 3.3) silently skips a test file
# when a package it uses is not installed, which would otherwise report an
# error-free run without having checked anything.

required <- c(
  "testthat", "admiral", "dplyr", "pharmaverseraw", "pharmaversesdtm",
  "pharmaverseadam"
)
installed <- vapply(required, requireNamespace, logical(1), quietly = TRUE)
missing <- required[!installed]
if (length(missing) > 0) {
  stop(
    "Required package(s) not installed: ", paste(missing, collapse = ", "),
    ". Run `Rscript install_packages.R` first.",
    call. = FALSE
  )
}

results <- testthat::test_dir(
  file.path("tests", "testthat"),
  reporter = testthat::ProgressReporter$new(show_praise = FALSE),
  stop_on_failure = TRUE
)

summary_df <- as.data.frame(results)
skipped <- summary_df[summary_df$skipped > 0, c("file", "test")]
if (nrow(skipped) > 0) {
  stop(
    nrow(skipped), " test(s) were skipped, so the run is not complete:\n",
    paste0("  ", skipped$file, ": ", skipped$test, collapse = "\n"),
    call. = FALSE
  )
}

cat("\nAll", sum(summary_df$nb), "expectations passed; no tests skipped.\n")

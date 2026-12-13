# Runs the R unit tests for Questions 1-3 (from the repository root, after
# the question scripts have produced their outputs). Fails on any failure.
testthat::test_dir(
  file.path("tests", "testthat"),
  reporter = testthat::ProgressReporter$new(show_praise = FALSE),
  stop_on_failure = TRUE
)

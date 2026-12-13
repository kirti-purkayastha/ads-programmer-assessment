# Question 2 - ADSL: spec rules on synthetic edge cases + output checks

suppressPackageStartupMessages(library(admiral))
source(repo_path("question_2_adam", "adsl_functions.R"))

adsl <- readRDS(repo_path("question_2_adam", "output", "adsl.rds"))

test_that("AGEGR9/AGEGR9N boundaries: 17, 18, 50, 51 and missing age", {
  d <- data.frame(AGE = c(17, 18, 50, 51, NA))
  out <- derive_vars_cat(d, definition = agegr9_lookup)
  expect_identical(out$AGEGR9, c("<18", "18 - 50", "18 - 50", ">50", NA))
  expect_identical(out$AGEGR9N, c(1, 2, 2, 3, NA))
})

test_that("valid dose: EXDOSE > 0, or 0 for placebo only", {
  d <- data.frame(
    EXDOSE = c(54, 0, 0, NA),
    EXTRT = c("XANOMELINE", "PLACEBO", "XANOMELINE", "PLACEBO")
  )
  expect_identical(
    rlang::eval_tidy(valid_dose, d) %in% TRUE,
    c(TRUE, TRUE, FALSE, FALSE)
  )
})

test_that("start time imputation and TRTSTMF flag follow the spec", {
  ex <- data.frame(
    USUBJID = "S1",
    EXSTDTC = c(
      "2020-01-15T10:30:45", # complete             -> no imputation
      "2020-01-15T10:30",    # only seconds missing -> imputed, no flag
      "2020-01-15T10",       # minutes missing      -> "M"
      "2020-01-15",          # time missing         -> "H"
      "2020-01"              # partial date         -> NA (excluded)
    ),
    EXENDTC = NA_character_
  )
  out <- impute_ex_datetimes(ex)
  expect_identical(
    format(out$EXSTDTM, "%Y-%m-%d %H:%M:%S"),
    c("2020-01-15 10:30:45", "2020-01-15 10:30:00", "2020-01-15 10:00:00",
      "2020-01-15 00:00:00", NA)
  )
  expect_identical(out$EXSTTMF, c(NA, NA, "M", "H", NA))
})

test_that("ITTFL: Y when ARM populated; never-assigned counts as missing", {
  expect_identical(
    derive_ittfl(
      c("Placebo", "Not Treated", NA, "Screen Failure", "Not Assigned")
    ),
    c("Y", "Y", "N", "N", "N")
  )
})

test_that("ADSL: one record per DM subject with all requested variables", {
  expect_equal(nrow(adsl), nrow(pharmaversesdtm::dm))
  expect_false(anyDuplicated(adsl$USUBJID) > 0)
  expect_true(all(c("AGEGR9", "AGEGR9N", "TRTSDTM", "TRTSTMF", "ITTFL",
                    "LSTAVLDT") %in% names(adsl)))
  expect_s3_class(adsl$TRTSDTM, "POSIXct")
  expect_s3_class(adsl$LSTAVLDT, "Date")
})

test_that("ADSL: ITTFL agrees with the RANDOMIZED milestone in DS", {
  ds <- pharmaversesdtm::ds
  randomized <- unique(ds$USUBJID[ds$DSDECOD == "RANDOMIZED"])
  expect_setequal(adsl$USUBJID[adsl$ITTFL == "Y"], randomized)
})

test_that("ADSL: treated have TRTSDTM; LSTAVLDT on/after last dose", {
  expect_true(all(!is.na(adsl$TRTSDTM[adsl$SAFFL == "Y"])))
  expect_true(all(is.na(adsl$TRTSDTM[adsl$SAFFL == "N"])))
  expect_true(all(adsl$LSTAVLDT >= adsl$TRTEDT, na.rm = TRUE))
})

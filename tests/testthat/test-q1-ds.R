# Question 1 - SDTM DS: output checked against the aCRF rules and SDTMIG

ds <- readRDS(repo_path("question_1_sdtm", "output", "ds.rds"))
raw <- pharmaverseraw::ds_raw

test_that("DS has exactly the requested variables, in order", {
  expect_identical(
    names(ds),
    c("STUDYID", "DOMAIN", "USUBJID", "DSSEQ", "DSTERM", "DSDECOD", "DSCAT",
      "VISITNUM", "VISIT", "DSDTC", "DSSTDTC", "DSSTDY")
  )
  expect_true(all(ds$DOMAIN == "DS"))
})

test_that("one DS record per raw record and a unique key", {
  expect_equal(nrow(ds), nrow(raw))
  expect_false(anyDuplicated(ds[c("USUBJID", "DSSEQ")]) > 0)
  expect_true(all(ds$USUBJID %in% pharmaversesdtm::dm$USUBJID))
})

test_that("DSCAT follows the aCRF rules", {
  expect_equal(sum(ds$DSCAT == "OTHER EVENT"), sum(!is.na(raw$OTHERSP)))
  expect_equal(
    sum(ds$DSCAT == "PROTOCOL MILESTONE"),
    sum(is.na(raw$OTHERSP) & raw$IT.DSDECOD %in% "Randomized")
  )
  expect_true(all(ds$DSDECOD[ds$DSCAT == "PROTOCOL MILESTONE"] == "RANDOMIZED"))
})

test_that("OTHERSP is mapped to both DSTERM and DSDECOD", {
  other <- ds[ds$DSCAT == "OTHER EVENT", ]
  # compare values only: the two columns carry different variable labels
  expect_identical(as.vector(other$DSTERM), as.vector(other$DSDECOD))
  expect_setequal(unique(other$DSTERM), toupper(unique(na.omit(raw$OTHERSP))))
})

test_that("DSDECOD of disposition events uses the NCOMPLT terminology", {
  ct <- read.csv(repo_path("question_1_sdtm", "sdtm_ct.csv"))
  ncomplt <- ct$term_value[ct$codelist_code == "C66727"]
  expect_true(all(ds$DSDECOD[ds$DSCAT == "DISPOSITION EVENT"] %in% ncomplt))
})

test_that("dates are ISO 8601 and DSDTC carries the collection time", {
  expect_type(ds$DSDTC, "character")
  expect_type(ds$DSSTDTC, "character")
  expect_true(all(grepl("^\\d{4}-\\d{2}-\\d{2}(T\\d{2}:\\d{2})?$", ds$DSDTC)))
  expect_true(all(grepl("^\\d{4}-\\d{2}-\\d{2}$", ds$DSSTDTC)))
  expect_equal(sum(grepl("T", ds$DSDTC)), sum(!is.na(raw$DSTMCOL)))
})

test_that("DSSTDY has no day 0 and equals 1 on the reference start date", {
  expect_false(any(ds$DSSTDY == 0, na.rm = TRUE))
  ref <- merge(ds, pharmaversesdtm::dm[c("USUBJID", "RFSTDTC")], by = "USUBJID")
  on_ref <- !is.na(ref$RFSTDTC) & ref$DSSTDTC == substr(ref$RFSTDTC, 1, 10)
  expect_true(all(ref$DSSTDY[on_ref] == 1))
})

test_that("DS matches the published pharmaversesdtm::ds", {
  ref <- pharmaversesdtm::ds[names(ds)]
  strip <- function(d) {
    d <- as.data.frame(lapply(d, function(x) {
      x <- as.vector(x)
      if (is.character(x)) x[x == ""] <- NA
      x
    }))
    d[order(d$USUBJID, d$DSSEQ), ]
  }
  expect_equal(strip(ds), strip(ref), ignore_attr = TRUE)
})

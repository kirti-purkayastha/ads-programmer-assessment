# Question 3 - TLG: table numbers re-counted independently, outputs present

out <- function(...) repo_path("question_3_tlg", "output", ...)

adsl <- pharmaverseadam::adsl
adsl <- adsl[adsl$SAFFL == "Y", ]
teae <- pharmaverseadam::adae
teae <- teae[teae$TRTEMFL %in% "Y" & teae$USUBJID %in% adsl$USUBJID, ]
tbl <- read.csv(out("ae_summary_table.csv"))

# "n (pct%)" as gtsummary formats it: whole percent from 10% up, one
# decimal below; halves round up (12.5% -> 13%), unlike sprintf().
round_half_up <- function(x, digits) {
  floor(x * 10^digits + 0.5 + 1e-9) / 10^digits
}
fmt <- function(n, denom) {
  p <- 100 * n / denom
  pct <- ifelse(
    p >= 10 | p == 0,
    sprintf("%.0f", round_half_up(p, 0)),
    sprintf("%.1f", round_half_up(p, 1))
  )
  sprintf("%d (%s%%)", n, pct)
}
arms <- c(placebo = "Placebo", xanomeline_high = "Xanomeline High Dose",
          xanomeline_low = "Xanomeline Low Dose")
n_subj <- function(rows, arm = NULL) {
  if (!is.null(arm)) rows <- rows[rows$ACTARM == arm, ]
  length(unique(rows$USUBJID))
}
big_n <- function(arm) sum(adsl$ACTARM == arm)

test_that("overall TEAE row matches an independent count", {
  row <- tbl[tbl$row_level == "overall", ]
  for (col in names(arms)) {
    arm <- arms[[col]]
    expect_identical(row[[col]], fmt(n_subj(teae, arm), big_n(arm)))
  }
  expect_identical(row$total, fmt(n_subj(teae), nrow(adsl)))
})

test_that("every cell of every SOC and term row matches a recount", {
  for (i in seq_len(nrow(tbl))[tbl$row_level != "overall"]) {
    var <- tbl$row_level[i]
    rows <- teae[teae[[var]] == tbl$row_label[i], ]
    if (var == "AETERM") {
      # term rows are nested in the SOC row above them
      above <- seq_len(i)
      soc <- tail(tbl$row_label[above][tbl$row_level[above] == "AESOC"], 1)
      rows <- rows[rows$AESOC == soc, ]
    }
    for (col in names(arms)) {
      arm <- arms[[col]]
      expect_identical(
        tbl[[col]][i], fmt(n_subj(rows, arm), big_n(arm)),
        info = paste(tbl$row_label[i], col)
      )
    }
    expect_identical(
      tbl$total[i], fmt(n_subj(rows), nrow(adsl)),
      info = paste(tbl$row_label[i], "total")
    )
  }
})

test_that("SOCs are sorted by descending frequency", {
  soc_n <- as.integer(sub(" .*", "", tbl$total[tbl$row_level == "AESOC"]))
  expect_false(is.unsorted(rev(soc_n)))
})

test_that("all output files exist and are non-empty", {
  for (f in c("ae_summary_table.html", "ae_severity_by_treatment.png",
              "top10_ae_incidence.png")) {
    expect_gt(file.size(out(f)), 1000, label = f)
  }
})

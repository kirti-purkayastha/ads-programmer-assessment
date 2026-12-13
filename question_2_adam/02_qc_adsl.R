# =============================================================================
# Program : 02_qc_adsl.R
# Purpose : Self-QC (re-derivation by other means) of the four ADSL variables
#           requested in Question 2. Each is re-derived from the SDTM source
#           with plain dplyr/stringr, without {admiral}, and compared with
#           the production ADSL saved by create_adsl.R.
# Run     : Rscript question_2_adam/02_qc_adsl.R  (from repo root, after
#           create_adsl.R)
# =============================================================================

suppressPackageStartupMessages({
  library(dplyr)
  library(stringr)
})

prod <- readRDS(file.path("question_2_adam", "output", "adsl.rds"))

blank_to_na <- function(d) {
  mutate(d, across(where(is.character), ~ na_if(.x, "")))
}
dm <- blank_to_na(pharmaversesdtm::dm)
ex <- blank_to_na(pharmaversesdtm::ex)
vs <- blank_to_na(pharmaversesdtm::vs)
ae <- blank_to_na(pharmaversesdtm::ae)
ds <- blank_to_na(pharmaversesdtm::ds)

# Date part only when it is a complete YYYY-MM-DD, else NA
complete_date <- function(dtc) {
  is_complete <- str_detect(dtc, "^\\d{4}-\\d{2}-\\d{2}")
  as.Date(if_else(is_complete, str_sub(dtc, 1, 10), NA))
}

# --- AGEGR9 / AGEGR9N ---------------------------------------------------------
qc <- dm %>%
  transmute(
    USUBJID,
    AGEGR9 = case_when(
      AGE < 18 ~ "<18", AGE <= 50 ~ "18 - 50", AGE > 50 ~ ">50"
    ),
    AGEGR9N = case_when(AGE < 18 ~ 1, AGE <= 50 ~ 2, AGE > 50 ~ 3),
    ITTFL = if_else(is.na(ARM), "N", "Y")  # spec: Y if ARM is not missing
  )

# --- TRTSDTM / TRTSTMF --------------------------------------------------------
# Valid dose and complete date. Time part "hh:mm:ss" -> no flag,
# "hh:mm" -> no flag (only seconds missing), "hh" -> "M", none -> "H".
trt_start <- ex %>%
  filter(
    EXDOSE > 0 | (EXDOSE == 0 & str_detect(EXTRT, "PLACEBO")),
    !is.na(complete_date(EXSTDTC))
  ) %>%
  mutate(
    time = str_match(EXSTDTC, "T(.*)$")[, 2],
    n_time_parts = if_else(is.na(time), 0L, str_count(time, ":") + 1L),
    hh = if_else(n_time_parts >= 1, str_sub(time, 1, 2), "00"),
    mm = if_else(n_time_parts >= 2, str_sub(time, 4, 5), "00"),
    ss = if_else(n_time_parts >= 3, str_sub(time, 7, 8), "00"),
    TRTSDTM = as.POSIXct(
      paste0(str_sub(EXSTDTC, 1, 10), " ", hh, ":", mm, ":", ss),
      tz = "UTC"
    ),
    TRTSTMF = case_when(n_time_parts == 0 ~ "H", n_time_parts == 1 ~ "M")
  ) %>%
  arrange(USUBJID, TRTSDTM, EXSEQ) %>%
  distinct(USUBJID, .keep_all = TRUE) %>%
  select(USUBJID, TRTSDTM, TRTSTMF)

# --- LSTAVLDT -----------------------------------------------------------------
trt_end <- ex %>%
  filter(EXDOSE > 0 | (EXDOSE == 0 & str_detect(EXTRT, "PLACEBO"))) %>%
  transmute(USUBJID, d = complete_date(EXENDTC))

alive_dates <- bind_rows(
  vs %>%
    filter(!(is.na(VSSTRESN) & is.na(VSSTRESC))) %>%
    transmute(USUBJID, d = complete_date(VSDTC)),
  ae %>% transmute(USUBJID, d = complete_date(AESTDTC)),
  ds %>% transmute(USUBJID, d = complete_date(DSSTDTC)),
  trt_end
) %>%
  filter(!is.na(d)) %>%
  group_by(USUBJID) %>%
  summarise(LSTAVLDT = max(d), .groups = "drop")

qc <- qc %>%
  left_join(trt_start, by = "USUBJID") %>%
  left_join(alive_dates, by = "USUBJID")

# --- Compare ------------------------------------------------------------------
vars <- c("AGEGR9", "AGEGR9N", "TRTSDTM", "TRTSTMF", "ITTFL", "LSTAVLDT")
cmp <- inner_join(
  prod %>% select(USUBJID, all_of(vars)),
  qc,
  by = "USUBJID",
  suffix = c(".prod", ".qc")
)
stopifnot(nrow(cmp) == nrow(prod), nrow(cmp) == nrow(qc))

same <- function(a, b) (a == b & !is.na(a) & !is.na(b)) | (is.na(a) & is.na(b))

cat("Subjects compared:", nrow(cmp), "\n\n")
n_diff <- vapply(vars, function(v) {
  a <- cmp[[paste0(v, ".prod")]]
  b <- cmp[[paste0(v, ".qc")]]
  if (inherits(a, "POSIXt")) {
    a <- as.numeric(a)
    b <- as.numeric(b)
  }
  as.integer(sum(!same(as.vector(a), as.vector(b))))
}, integer(1))

for (v in vars) cat(sprintf("  %-9s %3d differences\n", v, n_diff[[v]]))

if (all(n_diff == 0)) {
  cat("\nQC RESULT: PASS - re-derivation without admiral matches ADSL for",
      "AGEGR9, AGEGR9N, TRTSDTM, TRTSTMF, ITTFL and LSTAVLDT.\n")
} else {
  stop("QC RESULT: DIFFERENCES FOUND")
}

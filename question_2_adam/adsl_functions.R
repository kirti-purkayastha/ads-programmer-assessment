# =============================================================================
# Program : adsl_functions.R
# Purpose : Spec rules for the ADSL variables requested in Question 2, as
#           small functions. create_adsl.R uses them to build ADSL, and
#           tests/testthat/test-q2-adsl.R checks them on synthetic edge
#           cases (e.g. only seconds missing) that the study data lacks.
# =============================================================================

#' AGEGR9 / AGEGR9N lookup for admiral::derive_vars_cat()
#'
#' Spec: "<18" = 1, "18 - 50" = 2, ">50" = 3, from DM.AGE. Conditions are
#' checked in order; a missing AGE matches none and stays missing.
agegr9_lookup <- rlang::exprs(
  ~condition,                    ~AGEGR9,   ~AGEGR9N,
  AGE < 18,                      "<18",     1,
  dplyr::between(AGE, 18, 50),   "18 - 50", 2,
  AGE > 50,                      ">50",     3
)

#' Valid dose filter for EX records
#'
#' Spec: EXDOSE > 0, or EXDOSE == 0 and EXTRT contains "PLACEBO".
valid_dose <- rlang::expr(
  EXDOSE > 0 | (EXDOSE == 0 & stringr::str_detect(EXTRT, "PLACEBO"))
)

#' Numeric exposure start/end datetimes with imputation flags
#'
#' Spec for TRTSDTM/TRTSTMF: impute a missing time as 00:00:00 (missing hours
#' -> 00, missing minutes -> 00, missing seconds -> 00); do not set the flag
#' when only the seconds are missing; never impute the date, so records with a
#' partial date part get NA and drop out of the derivation.
#'
#' * highest_imputation = "h"  impute time components only, never the date
#' * time_imputation = "first" 00:00:00 for the start ("last" = 23:59:59 for
#'   the end)
#' * "only seconds missing -> no flag": admiral flags that case with "S",
#'   which is cleared afterwards. (admiral's `ignore_seconds_flag = TRUE`
#'   would do the same only for data that never collects seconds; it stops
#'   with an error as soon as any record has seconds.)
#'
#' @param ex SDTM EX data.
#' @return `ex` with EXSTDTM/EXSTTMF and EXENDTM/EXENTMF added.
impute_ex_datetimes <- function(ex) {
  ex |>
    admiral::derive_vars_dtm(
      dtc = EXSTDTC,
      new_vars_prefix = "EXST",
      highest_imputation = "h",
      time_imputation = "first",
      ignore_seconds_flag = FALSE # flag "S"; cleared below
    ) |>
    admiral::derive_vars_dtm(
      dtc = EXENDTC,
      new_vars_prefix = "EXEN",
      highest_imputation = "h",
      time_imputation = "last",
      ignore_seconds_flag = FALSE
    ) |>
    dplyr::mutate(
      EXSTTMF = dplyr::na_if(EXSTTMF, "S"),
      EXENTMF = dplyr::na_if(EXENTMF, "S")
    )
}

#' ARM values that mean the subject was never assigned to an arm
#'
#' SDTMIG 3.3+ leaves ARM null for such subjects and gives the reason in
#' ARMNRS. This legacy CDISC pilot DM instead stores the reason in ARM itself
#' (ARM = "Screen Failure"), so these values count as "ARM missing".
#' "Not Treated" is not on the list: those subjects were randomized.
arm_not_assigned <- c("Screen Failure", "Not Assigned")

#' ITTFL: randomized flag
#'
#' Spec: "Y" if DM.ARM is not missing, else "N". ARM values in
#' `arm_not_assigned` count as missing (see above).
#'
#' @param arm Character vector of DM.ARM.
#' @return Character vector of "Y"/"N".
derive_ittfl <- function(arm) {
  dplyr::if_else(!is.na(arm) & !arm %in% arm_not_assigned, "Y", "N")
}

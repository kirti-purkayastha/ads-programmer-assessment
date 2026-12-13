# =============================================================================
# Program     : 02_create_visualizations.R
# Purpose     : Adverse event visualizations with {ggplot2}
#                 Plot 1 - AE severity distribution by treatment arm
#                 Plot 2 - Top 10 most frequent AEs with 95% CIs
# Input       : pharmaverseadam::adae
# Outputs     : in question_3_tlg/output: ae_severity_by_treatment.png and
#               top10_ae_incidence.png
#               question_3_tlg/output/02_create_visualizations.log
# =============================================================================

suppressPackageStartupMessages({
  library(ggplot2)
  library(dplyr)
  library(scales)
})

out_dir <- file.path("question_3_tlg", "output")
dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)

adae <- pharmaverseadam::adae

# =============================================================================
# Plot 1: AE severity distribution by treatment
#   One bar per actual treatment arm (ACTARM), stacked by severity (AESEV).
#   The y axis counts AE records (events, not subjects), as in the sample.
# =============================================================================
sev_counts <- adae %>%
  filter(!is.na(AESEV)) %>%
  mutate(AESEV = factor(AESEV, levels = c("MILD", "MODERATE", "SEVERE"))) %>%
  count(ACTARM, AESEV, name = "n_events")

cat("Plot 1 data - AE records by arm and severity:\n")
print(as.data.frame(sev_counts))

p1 <- ggplot(sev_counts, aes(x = ACTARM, y = n_events, fill = AESEV)) +
  # ggplot stacks the first factor level (MILD) on top, as in the sample
  geom_col() +
  labs(
    title = "AE severity distribution by treatment",
    x = "Treatment Arm",
    y = "Count of AEs",
    fill = "Severity/Intensity",
    caption = "Counts are AE records (events) in ADAE, all severities."
  )

ggsave(file.path(out_dir, "ae_severity_by_treatment.png"), p1,
       width = 7, height = 5, dpi = 300)

# =============================================================================
# Plot 2: Top 10 most frequent AEs with 95% Clopper-Pearson CIs
#   Incidence = subjects with the AE / subjects with at least one AE.
#   As in the sample, the denominator is the n = 225 subjects in ADAE. For
#   incidence in the whole safety population, set `denom` to the number of
#   ADSL subjects with SAFFL == "Y" (254).
#   Clopper-Pearson (exact) intervals come from binom.test().
# =============================================================================
denom <- n_distinct(adae$USUBJID)

# Exact (Clopper-Pearson) 95% CI for x subjects out of n
clopper_pearson <- function(x, n) {
  ci <- binom.test(x, n)$conf.int
  c(ci_low = ci[1], ci_high = ci[2])
}

# Ranking: most subjects first; terms with the same count are ordered Z-A,
# which reproduces the order in the sample output (APPLICATION SITE
# IRRITATION above APPLICATION SITE DERMATITIS, both 21 subjects).
top10 <- adae %>%
  distinct(USUBJID, AETERM) %>%   # one count per subject per term
  count(AETERM, name = "n_subj") %>%
  arrange(desc(n_subj), desc(AETERM)) %>%
  slice_head(n = 10) %>%
  mutate(pct = n_subj / denom)

ci <- t(vapply(top10$n_subj, clopper_pearson, numeric(2), n = denom))
top10 <- top10 %>%
  mutate(
    ci_low = ci[, "ci_low"],
    ci_high = ci[, "ci_high"],
    # factor levels bottom-to-top: reverse of the ranking
    AETERM = factor(AETERM, levels = rev(AETERM))
  )

cat("\nPlot 2 data - top 10 AEs (denominator =", denom, "subjects):\n")
top10 %>%
  mutate(across(c(pct, ci_low, ci_high), ~ round(.x * 100, 1))) %>%
  as.data.frame() %>%
  print()

p2 <- ggplot(top10, aes(x = pct, y = AETERM)) +
  # Horizontal error bars (geom_errorbarh() is deprecated in ggplot2 >= 4.0)
  geom_errorbar(
    aes(xmin = ci_low, xmax = ci_high),
    width = 0.3, orientation = "y"
  ) +
  geom_point(size = 3) +
  scale_x_continuous(labels = label_percent(accuracy = 1)) +
  labs(
    title = "Top 10 Most Frequent Adverse Events",
    subtitle = paste0("n = ", denom, " subjects; 95% Clopper-Pearson CIs"),
    x = "Percentage of Patients (%)",
    y = NULL
  )

ggsave(file.path(out_dir, "top10_ae_incidence.png"), p2,
       width = 8, height = 5, dpi = 300)

png_files <- c("ae_severity_by_treatment.png", "top10_ae_incidence.png")
cat("\nSaved:", file.path(out_dir, png_files), sep = "\n  ")

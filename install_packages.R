# Installs the R packages used by Questions 1-3 and the R tests (R >= 4.2.0).
# Run once from the repository root:  Rscript install_packages.R
pkgs <- c(
  "sdtm.oak", "admiral", "pharmaverseraw", "pharmaversesdtm", "pharmaverseadam",
  "gtsummary", "gt", "ggplot2", "dplyr", "tidyr", "stringr", "forcats",
  "scales", "testthat", "lintr"
)
missing <- setdiff(pkgs, rownames(installed.packages()))
if (length(missing) > 0) {
  install.packages(missing, repos = "https://cloud.r-project.org")
}
for (p in pkgs) {
  cat(sprintf("%-16s %s\n", p, as.character(packageVersion(p))))
}

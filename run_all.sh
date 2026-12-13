#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# Runs every solution, QC program and test suite from the repository root,
# and writes one log per program. The logs are the evidence that the code
# runs error-free: each one ends with the exit status and the R / Python
# session info. The script exits non-zero if anything fails.
#
# Usage:  bash run_all.sh
# -----------------------------------------------------------------------------
set -u
cd "$(dirname "$0")"

overall=0

run_r() {
  local script="$1" log="$2"
  mkdir -p "$(dirname "$log")"
  (
    echo "Script : $script"
    echo "Run at : $(date -u '+%Y-%m-%d %H:%M:%S UTC')"
    echo "=============================================================="
    # The script and sessionInfo() run in the same R session, so the log
    # records the packages and versions that were actually loaded.
    # sessionInfo() is reached only if the script finished without error.
    Rscript -e "source('$script'); cat('\n'); cat(strrep('=', 62), '\n');
      cat('Session info (same R session as the script)\n');
      print(sessionInfo())"
    status=$?
    echo
    echo "=============================================================="
    echo "Exit status: $status $( [ $status -eq 0 ] && echo '(SUCCESS - no errors)' || echo '(FAILED)')"
    echo "=============================================================="
    exit $status
  ) > "$log" 2>&1
  local status=$?
  printf '%-55s %s\n' "$script" "$( [ $status -eq 0 ] && echo OK || echo FAILED)"
  [ $status -eq 0 ] || overall=1
}

run_py() {
  local dir="$1" script="$2" log="$3" label="${4:-$1/$2}"
  mkdir -p "$(dirname "$log")"
  (
    echo "Script : $dir/$script"
    echo "Run at : $(date -u '+%Y-%m-%d %H:%M:%S UTC')"
    echo "=============================================================="
    # shellcheck disable=SC2086  # $script may carry arguments
    (cd "$dir" && python3 $script)
    status=$?
    echo
    echo "=============================================================="
    echo "Exit status: $status $( [ $status -eq 0 ] && echo '(SUCCESS - no errors)' || echo '(FAILED)')"
    echo "=============================================================="
    echo "Python and package versions (same interpreter as the run):"
    python3 -c "import sys, importlib.metadata as m; print(sys.version)
for p in ('pandas', 'pydantic', 'langchain-core', 'langchain-openai', 'pytest'):
    try: print(f'{p:18} {m.version(p)}')
    except m.PackageNotFoundError: print(f'{p:18} not installed')"
    exit $status
  ) > "$log" 2>&1
  local status=$?
  printf '%-55s %s\n' "$label" "$( [ $status -eq 0 ] && echo OK || echo FAILED)"
  [ $status -eq 0 ] || overall=1
}

# Question 1 - SDTM DS
run_r question_1_sdtm/01_create_ds_domain.R \
  question_1_sdtm/output/01_create_ds_domain.log
run_r question_1_sdtm/02_qc_compare_ds.R \
  question_1_sdtm/output/02_qc_compare_ds.log

# Question 2 - ADaM ADSL
run_r question_2_adam/create_adsl.R \
  question_2_adam/output/create_adsl.log
run_r question_2_adam/02_qc_adsl.R \
  question_2_adam/output/02_qc_adsl.log

# Question 3 - TLG
run_r question_3_tlg/01_create_ae_summary_table.R \
  question_3_tlg/output/01_create_ae_summary_table.log
run_r question_3_tlg/02_create_visualizations.R \
  question_3_tlg/output/02_create_visualizations.log

# R unit tests (Questions 1-3)
run_r tests/run_tests.R tests/output/testthat.log

# Question 4 - Python
run_py question_4_python test_agent.py question_4_python/output/test_agent.log
run_py question_4_python run_recorded_llm.py \
  question_4_python/output/run_recorded_llm.log
run_py question_4_python "-m pytest -v" question_4_python/output/pytest.log \
  "question_4_python/tests (pytest)"

exit $overall

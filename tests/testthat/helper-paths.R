# testthat runs tests with the working directory set to tests/testthat.
# All repository paths in the tests are built from the repository root.
repo_root <- normalizePath(file.path("..", ".."))
repo_path <- function(...) file.path(repo_root, ...)

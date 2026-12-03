# run_all.R
# ECON 491 Final Project: reproduce every result and the final report.
#
# Open ECON491_gas.Rproj in RStudio, then run this file (Source, or
# Rscript run_all.R from the project folder). It:
#   1. installs any missing R packages from CRAN,
#   2. rebuilds the core and every side file from the raw downloads in data/raw/
#      (nothing is downloaded from FRED: the files there are our data vintage),
#   3. runs every analysis script, each in its own fresh R session,
#   4. runs build_final.R (once it exists) and knits final_report.Rmd to PDF.
#
# Scripts are found by name, so a new build_side_<topic>.R or
# analysis_<topic>.R is picked up without editing this file. Add any package
# your script needs to `packages` below (propose it to the group first).
#
# Knitting the PDF needs LaTeX. If you don't have it, run once:
#   install.packages("tinytex"); tinytex::install_tinytex()
# Total runtime is about 5 minutes.


# ---- 0. Packages ------------------------------------------------------------------

packages <- c(
  # analysis scripts
  "boot", "glmnet", "tree", "randomForest", "rpart", "e1071", "leaps",
  # report
  "rmarkdown", "knitr", "tinytex"
)
missing <- packages[!vapply(packages, requireNamespace, logical(1), quietly = TRUE)]
if (length(missing) > 0) {
  message("Installing missing packages: ", paste(missing, collapse = ", "))
  install.packages(missing, repos = "https://cloud.r-project.org")
}

if (!file.exists("week_helpers.R")) {
  stop("Run this from the project folder (open ECON491_gas.Rproj first).", call. = FALSE)
}


# ---- 1. Scripts, in order -----------------------------------------------------------

side_builds <- setdiff(sort(Sys.glob("build_side_*.R")), "build_side_TEMPLATE.R")
analyses    <- sort(Sys.glob("analysis_*.R"))
# The baseline runs first: every other question is compared against it.
analyses    <- c(intersect("analysis_crude_baseline.R", analyses),
                 setdiff(analyses, "analysis_crude_baseline.R"))
final       <- if (file.exists("build_final.R")) "build_final.R"

scripts <- c("build_core.R", side_builds, analyses, final)

# Each script runs in a fresh R session, the same way each owner tested it, so
# no script can lean on objects another one left behind.
rscript <- file.path(R.home("bin"), "Rscript")
run_script <- function(s) {
  cat(sprintf("\n==== %s ====\n", s))
  t0 <- Sys.time()
  status <- system2(rscript, shQuote(s))
  if (status != 0) stop(s, " failed (exit status ", status, "). Fix it and rerun.", call. = FALSE)
  cat(sprintf("---- %s done in %.0f s\n", s, as.numeric(difftime(Sys.time(), t0, units = "secs"))))
}

for (s in scripts) run_script(s)


# ---- 2. Report ----------------------------------------------------------------------

if (!tinytex::is_tinytex() && !nzchar(Sys.which("pdflatex"))) {
  stop("All results are rebuilt, but LaTeX is missing so the PDF can't be knit. Run\n",
       "  tinytex::install_tinytex()\nonce, then rerun this file (or knit final_report.Rmd).",
       call. = FALSE)
}
cat("\n==== final_report.Rmd ====\n")
rmarkdown::render("final_report.Rmd", envir = new.env(), quiet = TRUE)
cat("\nDone: every result in output/ is rebuilt and final_report.pdf is up to date.\n")

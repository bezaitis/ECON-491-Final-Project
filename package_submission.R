# package_submission.R
# ECON 491 Final Project: build the zip we submit to the professor.
#
# Run this once the team has signed off, after run_all.R has rebuilt every
# result and final_report.pdf, and after everything is committed:
#
#   Rscript package_submission.R      (or Source it in RStudio)
#
# It packages the COMMITTED project (git HEAD), not the working folder, so the
# zip holds exactly what is on main. It leaves out team-process files the
# professor doesn't need (guidelines, templates, this script) and swaps the
# team README for SUBMISSION_README.md, which is written for the professor.
# Output: ECON491_final_project.zip in this folder (ignored by git).

zip_name <- "ECON491_final_project.zip"
folder   <- "ECON491_gas"      # top-level folder inside the zip

# Committed files left out of the zip.
exclude <- c(
  ".gitignore",
  "README.md",                 # replaced by SUBMISSION_README.md (below)
  "SUBMISSION_README.md",
  "MERGE_GUIDELINES.md",
  "WRITEUP_GUIDELINES.md",
  "build_side_TEMPLATE.R",
  "writeup/_TEMPLATE.Rmd",
  "package_submission.R"
)

git <- function(...) {
  out <- suppressWarnings(system2("git", c(...), stdout = TRUE, stderr = TRUE))
  status <- attr(out, "status")
  if (!is.null(status) && status != 0) stop("git ", paste(...), " failed:\n", paste(out, collapse = "\n"), call. = FALSE)
  out
}

if (!file.exists("run_all.R")) stop("Run this from the project folder (open ECON491_gas.Rproj first).", call. = FALSE)

# ---- 1. Checks -----------------------------------------------------------------------

# Changes to committed files would be silently left out, so refuse to run.
dirty <- git("status", "--porcelain", "--untracked-files=no")
if (length(dirty) > 0) {
  stop("Commit or discard these changes first; the zip is built from the last commit:\n",
       paste(dirty, collapse = "\n"), call. = FALSE)
}
tracked <- git("ls-files")
if (!"final_report.pdf" %in% tracked) stop("final_report.pdf is not committed. Run run_all.R and commit it.", call. = FALSE)
if (!"SUBMISSION_README.md" %in% tracked) stop("SUBMISSION_README.md is not committed.", call. = FALSE)

# The PDF must be at least as new as everything it is built from.
last_commit <- function(paths) as.numeric(git("log", "-1", "--format=%ct", "--", paths))
pdf_time <- last_commit("final_report.pdf")
src_time <- last_commit(c("final_report.Rmd", "writeup", "output", "data", "week_helpers.R"))
if (src_time > pdf_time) {
  stop("final_report.pdf is older than the report sources or results it is built from.\n",
       "Run run_all.R, commit the new PDF, then rerun this script.", call. = FALSE)
}

# ---- 2. Stage the committed project, minus the excluded files ------------------------

stage <- file.path(tempfile("submission_"), folder)
dir.create(stage, recursive = TRUE)
tarball <- tempfile(fileext = ".tar")
invisible(git("archive", "--format=tar", "-o", tarball, "HEAD"))
utils::untar(tarball, exdir = stage)

invisible(file.copy(file.path(stage, "SUBMISSION_README.md"), file.path(stage, "README_tmp.md")))
unlink(file.path(stage, exclude))
invisible(file.rename(file.path(stage, "README_tmp.md"), file.path(stage, "README.md")))

# ---- 3. Zip ---------------------------------------------------------------------------

out <- file.path(normalizePath("."), zip_name)
if (file.exists(out)) invisible(file.remove(out))
old <- setwd(dirname(stage))
on.exit(setwd(old), add = TRUE)
files <- list.files(folder, recursive = TRUE, all.files = TRUE)
utils::zip(out, file.path(folder, files), flags = "-q")
setwd(old)

cat(sprintf("\nWrote %s (%d files, %.1f MB) from commit %s.\n", zip_name, length(files),
            file.size(out) / 1e6, git("rev-parse", "--short", "HEAD")))
cat("Left out:", paste(exclude[exclude != "README.md"], collapse = ", "), "\n")
cat("README.md in the zip is SUBMISSION_README.md.\n")

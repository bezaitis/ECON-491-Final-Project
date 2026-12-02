# week_helpers.R
# Shared date, merge, and transformation rules for the ECON 491 gas price project.
# Every script in the project sources this file. Do not edit a personal copy:
# if a rule needs to change, agree on it as a group and change it here.
# Base R only, so nobody needs to install packages.


# ---- Reading data -----------------------------------------------------------

# Downloads a FRED series once into data/raw/<id>.csv, then reads that local
# copy on every later run, so the whole team works from the same data vintage.
# Set refresh = TRUE only when the group agrees to update the pull.
read_fred <- function(id, raw_dir = file.path("data", "raw"), refresh = FALSE) {
  dir.create(raw_dir, recursive = TRUE, showWarnings = FALSE)
  path <- file.path(raw_dir, paste0(id, ".csv"))
  if (refresh || !file.exists(path)) {
    url <- paste0("https://fred.stlouisfed.org/graph/fredgraph.csv?id=", id)
    ok <- tryCatch({
      utils::download.file(url, path, mode = "wb", quiet = TRUE)
      TRUE
    }, error = function(e) FALSE, warning = function(w) FALSE)
    if (!ok) {
      if (file.exists(path)) file.remove(path)
      stop("Could not download ", id, ". Open https://fred.stlouisfed.org/series/", id,
           ", choose Download > CSV, and save the file as ", path, call. = FALSE)
    }
    cat(paste0(id, ",", format(Sys.time(), "%Y-%m-%d %H:%M:%S"), "\n"),
        file = file.path(raw_dir, "pull_log.csv"), append = TRUE)
  }
  x <- utils::read.csv(path, na.strings = c(".", "", "NA"), stringsAsFactors = FALSE)
  x <- x[, 1:2]
  names(x) <- c("date", "value")
  x$date  <- as.Date(x$date)
  x$value <- suppressWarnings(as.numeric(x$value))
  x[!is.na(x$date) & !is.na(x$value), ]
}

# Reads any project CSV (the core or a side file) and restores week as a Date.
read_project_csv <- function(path) {
  x <- utils::read.csv(path, stringsAsFactors = FALSE)
  if (!"week" %in% names(x)) stop(path, " has no 'week' column.", call. = FALSE)
  x$week <- as.Date(x$week)
  x
}


# ---- Putting data on the weekly key -------------------------------------------
# The key is `week`: the Monday EIA collects retail pump prices.

weekday_num <- function(d) as.integer(format(as.Date(d), "%u"))  # Mon = 1 ... Sun = 7

# Monday of the calendar week containing d. Used for Monday-dated EIA retail
# prices, so a holiday-shifted Tuesday survey still lands on its own Monday.
monday_of <- function(d) {
  d <- as.Date(d)
  d - (weekday_num(d) - 1L)
}

# Daily data: an observation on date d counts toward the first Monday strictly
# after d. Week t therefore summarizes the 7 days before Monday t, all of which
# are known by the time pump prices are collected that Monday morning.
# fun = mean for prices; fun = max with 0/1 event data gives "any event that week".
# add_count = TRUE adds <col>_days, the number of observations behind each value.
daily_to_week <- function(df, value_cols, date_col = "date", fun = mean, add_count = TRUE) {
  d  <- as.Date(df[[date_col]])
  wk <- d + (8L - weekday_num(d))
  out <- data.frame(week = sort(unique(wk)))
  key <- as.character(out$week)
  for (v in value_cols) {
    agg <- tapply(df[[v]], wk, function(x) {
      x <- x[!is.na(x)]
      if (length(x) == 0) NA_real_ else fun(x)
    })
    out[[v]] <- as.numeric(agg[key])
    if (add_count) {
      cnt <- tapply(df[[v]], wk, function(x) sum(!is.na(x)))
      out[[paste0(v, "_days")]] <- as.integer(cnt[key])
    }
  }
  out
}

# Weekly data dated by the end of its week (EIA supply data is dated the Friday
# the week ends): moves to the next Monday. Monday-dated values stay put.
weekly_to_week <- function(d) {
  d <- as.Date(d)
  u <- weekday_num(d)
  d + ifelse(u == 1L, 0L, 8L - u)
}

# Monthly data: every Monday gets the value for the calendar month it falls in.
# lag_months = 1 gives each Monday the previous month's value instead, a simple
# way to respect publication delays in forecasting models.
month_index <- function(d) {
  d <- as.Date(d)
  as.integer(format(d, "%Y")) * 12L + as.integer(format(d, "%m")) - 1L
}

monthly_to_week <- function(df, value_cols, weeks, date_col = "date", lag_months = 0L) {
  weeks <- as.Date(weeks)
  pos <- match(month_index(weeks) - lag_months, month_index(df[[date_col]]))
  out <- data.frame(week = weeks)
  for (v in value_cols) out[[v]] <- df[[v]][pos]
  out
}


# ---- Checking and merging -----------------------------------------------------

# Stops with a list of problems if a side file would make a messy merge.
check_side_file <- function(side, core = NULL) {
  problems <- character(0)
  if (!"week" %in% names(side)) {
    problems <- c(problems, "no 'week' column")
  } else if (!inherits(side$week, "Date")) {
    problems <- c(problems, "'week' is not a Date (use as.Date or read_project_csv)")
  } else {
    if (anyNA(side$week)) problems <- c(problems, "'week' has missing values")
    if (any(weekday_num(side$week) != 1L, na.rm = TRUE)) problems <- c(problems, "some weeks are not Mondays")
    if (anyDuplicated(side$week)) problems <- c(problems, "duplicate weeks (one row per week only)")
  }
  bad <- names(side)[!grepl("^[a-z][a-z0-9_]*$", names(side))]
  if (length(bad)) problems <- c(problems, paste("names not lowercase snake_case:", paste(bad, collapse = ", ")))
  if (!is.null(core)) {
    clash <- setdiff(intersect(names(side), names(core)), "week")
    if (length(clash)) problems <- c(problems, paste("names already used:", paste(clash, collapse = ", ")))
  }
  if (ncol(side) < 2) problems <- c(problems, "no variables besides 'week'")
  if (length(problems)) stop("Side file problems:\n - ", paste(problems, collapse = "\n - "), call. = FALSE)
  message("Side file OK: ", nrow(side), " weeks, ", ncol(side) - 1, " variable(s).")
  invisible(TRUE)
}

# Left joins side files (data frames or CSV paths) onto the core by week.
# Checks each one first and stops if the row count changes.
merge_core <- function(core, ...) {
  out <- core
  for (s in list(...)) {
    if (is.character(s)) s <- read_project_csv(s)
    check_side_file(s, out)
    out <- merge(out, s, by = "week", all.x = TRUE, sort = TRUE)
  }
  if (nrow(out) != nrow(core)) stop("Merge changed the number of rows; look for duplicate weeks.", call. = FALSE)
  out
}


# ---- Derived variables (build after merging, never save into side files) ------

# Lags of k weeks, matched on dates rather than row positions, so a missing
# week can never shift the series. Creates <var>_l1, <var>_l2, ...
add_lags <- function(df, var, lags = 1) {
  for (k in lags) {
    df[[paste0(var, "_l", k)]] <- df[[var]][match(df$week - 7L * k, df$week)]
  }
  df
}

# Week-over-week change, split into increases and decreases for the asymmetric
# pass-through models. Creates <var>_d1, <var>_up, <var>_dn.
add_changes <- function(df, var) {
  prev <- df[[var]][match(df$week - 7L, df$week)]
  d <- df[[var]] - prev
  df[[paste0(var, "_d1")]] <- d
  df[[paste0(var, "_up")]] <- pmax(d, 0)
  df[[paste0(var, "_dn")]] <- pmin(d, 0)
  df
}


# ---- Modeling conventions ------------------------------------------------------

# Shared chronological train/test split. Train on weeks before TEST_START and
# score on TEST_START onward, so every model in the project is tested on the
# same weeks and test errors are comparable.
TEST_START <- as.Date("2019-01-07")
is_test <- function(week) as.Date(week) >= TEST_START

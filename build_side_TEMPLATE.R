# build_side_TEMPLATE.R
# Copy this to build_side_<topic>.R (for example build_side_risk.R) and edit.
# Output: data/side_<topic>.csv with one row per Monday week and your variables.
# Read MERGE_GUIDELINES.md first.

source("week_helpers.R")
core <- read_project_csv("data/core_weekly.csv")


# ---- Example A: a daily FRED series (VIX) -------------------------------------
vix <- read_fred("VIXCLS")
names(vix)[2] <- "vix"
side <- daily_to_week(vix, "vix")        # gives week, vix, vix_days


# ---- Example B: an EIA weekly series dated the Friday the week ends -----------
# Save the original EIA download, unedited, in data/raw/, then:
# stocks <- read.csv("data/raw/eia_gasoline_stocks.csv", stringsAsFactors = FALSE)
# stocks$date <- as.Date(stocks$date)              # adjust to the file's column names
# stocks_w <- data.frame(week = weekly_to_week(stocks$date), gas_stocks = stocks$value)
# side <- merge(side, stocks_w, by = "week", all = TRUE)


# ---- Example C: a monthly series ----------------------------------------------
# gpr <- read.csv("data/raw/gpr_monthly.csv", stringsAsFactors = FALSE)
# gpr$date <- as.Date(gpr$date)
# side <- merge(side, monthly_to_week(gpr, "gpr", core$week), by = "week", all = TRUE)


# ---- Example D: calendar dummies built straight from the week key -------------
# cal <- data.frame(week = core$week)
# m <- as.integer(format(cal$week, "%m"))
# cal$hurricane_season <- as.integer(m >= 6 & m <= 11)
# side <- merge(side, cal, by = "week", all = TRUE)


# ---- Finish: trim, check, save -------------------------------------------------
side <- side[side$week %in% core$week, ]
check_side_file(side, core)
write.csv(side, file.path("data", "side_TOPIC.csv"), row.names = FALSE)   # rename TOPIC

# ---- War and Risk Data --------------------------------------------------------
# Purpose: Construct weekly geopolitical and financial risk variables to
# investigate whether risk influences the relationship between crude oil
# prices and retail gasoline prices.
#
# Output: data/side_war_risk.csv


# ---- Setup --------------------------------------------------------------------

# Load shared functions and the core weekly dataset.
# Core provides the reference dates for aligning all risk variables.
source("week_helpers.R")
core <- read_project_csv("data/core_weekly.csv")


# ---- VIX: Financial Market Risk -----------------------------------------------

# Source: FRED (VIXCLS)
# VIX measures expected stock market volatility over the next 30 days.
# Higher VIX values indicate greater expected financial market volatility.
vix <- read_fred("VIXCLS")
names(vix)[2] <- "vix"

# Convert daily VIX observations to weekly averages to match the core data.
# Each Monday represents the average VIX over the preceding seven days.
# vix_days counts the number of daily observations used in each average.
side <- daily_to_week(vix, "vix")


# ---- Monthly GPR: Geopolitical Risk -------------------------------------------

# Source: Caldara and Iacoviello Geopolitical Risk Index
# https://www.matteoiacoviello.com/gpr.htm
#
# The GPR index measures geopolitical risk using newspaper coverage
# of geopolitical threats and adverse geopolitical events.
gpr <- read.csv("data/raw/gpr_monthly.csv", stringsAsFactors = FALSE,
                fileEncoding = "UTF-8-BOM")

# Select the relevant monthly variables:
# month: Observation month
# GPR: Overall geopolitical risk
# GPRT: Geopolitical threats (anticipated conflicts and tensions)
# GPRA: Geopolitical acts (realized adverse geopolitical events)
#
# Separating threats from acts allows us to investigate whether anticipated
# and realized geopolitical events have different relationships with gas prices.
gpr <- gpr[, c("month", "GPR", "GPRT", "GPRA")]

# Rename columns to follow the group's lowercase naming convention
# and convert dates to R's Date format.
names(gpr) <- c("date", "gpr", "gprt", "gpra")
gpr$date <- as.Date(gpr$date, format = "%m/%d/%Y")

# Create a weekly table by assigning each core week its calendar month's
# GPR, GPRT, and GPRA values.
# All Mondays within the same month receive the same monthly values.
#
# Note: These contemporaneous monthly values are intended for retrospective
# analysis. Publication delays must be considered when forecasting.
#
# Note: The last month in the download (November 2026) was exported before the
# month ended, so its values cover only part of the month and may be revised.
# It is kept as downloaded (guideline 10); refresh the file to update it.
gpr_w <- monthly_to_week(gpr, c("gpr", "gprt", "gpra"), core$week)

# Merge monthly geopolitical risk variables with the weekly VIX data.
side <- merge(side, gpr_w, by = "week", all = TRUE)


# ---- Daily GPR: Weekly Geopolitical Risk --------------------------------------

# Source: Caldara and Iacoviello Daily Geopolitical Risk Index
# Daily GPR allows us to capture short-term geopolitical shocks that
# may be obscured by monthly averages.
gpr_daily <- read.csv("data/raw/gpr_daily.csv", stringsAsFactors = FALSE,
                      fileEncoding = "UTF-8-BOM")

# Select the relevant daily variables:
# date: Daily observation date
# GPRD: Overall daily geopolitical risk index
#
# Only the overall daily index is selected because the monthly dataset
# already provides separate measures of geopolitical threats and acts.
gpr_daily <- gpr_daily[, c("date", "GPRD")]
names(gpr_daily)[2] <- "gprd"

# Convert dates to R's Date format.
gpr_daily$date <- as.Date(gpr_daily$date, format = "%m/%d/%Y")

# Remove thousands separators and convert GPR values to numeric.
# Some values (e.g., "1,045.60") caused R to import the column as character.
# This preserves the original numerical values while allowing aggregation.
gpr_daily$gprd <- as.numeric(gsub(",", "", gpr_daily$gprd))

# Create a weekly geopolitical risk table by averaging daily GPR
# observations over the seven days preceding each Monday.
# gprd_days counts the number of observations used in each average.
#
# This provides a higher-frequency measure of geopolitical risk than
# the monthly GPR variables.
gpr_daily_w <- daily_to_week(gpr_daily, "gprd")

# Merge weekly GPR with the existing financial and geopolitical risk variables.
side <- merge(side, gpr_daily_w, by = "week", all = TRUE)


# ---- Finish: Trim, Check, Save -------------------------------------------------

# Align the risk dataset with the core dataset's weekly dates.
# A left merge retains every core week, even if risk data is unavailable.
# Only the week column is selected because the core economic variables
# will be merged with the risk variables during the analysis stage.
side <- merge(core["week"], side, by = "week", all.x = TRUE)

# Validate the dataset using the group's shared validation function.
check_side_file(side, core)

# Export the final weekly war and risk dataset for group analysis.
write.csv(side, file.path("data", "side_war_risk.csv"), row.names = FALSE)
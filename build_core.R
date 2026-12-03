# build_core.R
# Builds data/core_weekly.csv, the shared core dataset for the ECON 491 project.
# Owner: John. Open ECON491_gas.Rproj first so paths resolve to this folder.
# Teammates use the finished CSV and do not rerun this script.

source("week_helpers.R")
dir.create("data", showWarnings = FALSE)

base_year <- 2025  # real prices are in constant 2025 dollars


# 1. Raw series (downloaded once, then read from data/raw) ---------------------
gas    <- read_fred("GASREGW")       # retail regular gas, all formulations, U.S., $/gal, weekly (Mon)
diesel <- read_fred("GASDESW")       # retail on-highway diesel, U.S., $/gal, weekly (Mon)
wti    <- read_fred("DCOILWTICO")    # WTI spot, Cushing OK, $/bbl, daily
brent  <- read_fred("DCOILBRENTEU")  # Brent spot, Europe, $/bbl, daily
cpi    <- read_fred("CPIAUCSL")      # CPI-U all items, seasonally adjusted, monthly


# 2. Retail prices define the week key -----------------------------------------
moved <- sum(weekday_num(gas$date) != 1L)
if (moved > 0) message(moved, " GASREGW dates were not Mondays and were snapped to their week's Monday.")

core <- data.frame(week = monday_of(gas$date), gas_nom = gas$value)
dsl  <- data.frame(week = monday_of(diesel$date), diesel_nom = diesel$value)
if (anyDuplicated(core$week) || anyDuplicated(dsl$week)) stop("Duplicate retail weeks after snapping to Mondays.")
core <- merge(core, dsl, by = "week", all.x = TRUE)


# 3. Daily crude to prior-week averages ----------------------------------------
names(wti)[2]   <- "wti_nom"
names(brent)[2] <- "brent_nom"
wti_w   <- daily_to_week(wti, "wti_nom")
brent_w <- daily_to_week(brent, "brent_nom")
names(wti_w)[names(wti_w) == "wti_nom_days"]       <- "wti_days"
names(brent_w)[names(brent_w) == "brent_nom_days"] <- "brent_days"
core <- merge(core, wti_w, by = "week", all.x = TRUE)
core <- merge(core, brent_w, by = "week", all.x = TRUE)

core$wti_nom_gal   <- core$wti_nom / 42
core$brent_nom_gal <- core$brent_nom / 42


# 4. CPI, deflator, and real prices --------------------------------------------
names(cpi)[2] <- "cpi"
# BLS never published October 2025 CPI (federal government shutdown), so FRED
# has no value for that month. The base is the mean of the other 11 months of
# 2025. Any other missing base-year month still stops the build. The weeks of
# October 2025 keep cpi, deflator, and real prices as NA (guideline 9).
known_missing <- as.Date("2025-10-01")
base_rows <- cpi[format(cpi$date, "%Y") == as.character(base_year), ]
expected  <- seq(as.Date(paste0(base_year, "-01-01")), by = "month", length.out = 12)
expected  <- expected[!expected %in% known_missing]
if (!setequal(base_rows$date, expected)) {
  stop("CPI for ", base_year, " is missing months other than the known gap: ",
       paste(format(expected[!expected %in% base_rows$date]), collapse = ", "))
}
cpi_base <- mean(base_rows$cpi)
base_note <- if (any(format(known_missing, "%Y") == as.character(base_year))) {
  paste0(" (mean of ", nrow(base_rows), " months; missing: ",
         paste(format(known_missing, "%Y-%m"), collapse = ", "), ")")
} else ""

core <- core[order(core$week), ]
core$cpi      <- monthly_to_week(cpi, "cpi", core$week)$cpi
core$deflator <- core$cpi / cpi_base   # real = nominal / deflator

core$gas_real    <- core$gas_nom / core$deflator
core$diesel_real <- core$diesel_nom / core$deflator
core$wti_real    <- core$wti_nom / core$deflator
core$brent_real  <- core$brent_nom / core$deflator


# 5. Tidy ----------------------------------------------------------------------
core <- core[!is.na(core$gas_nom), ]
cols <- c("week", "gas_nom", "diesel_nom", "wti_nom", "brent_nom", "wti_nom_gal", "brent_nom_gal",
          "gas_real", "diesel_real", "wti_real", "brent_real", "cpi", "deflator",
          "wti_days", "brent_days")
core <- core[, cols]
num4 <- setdiff(cols, c("week", "deflator", "wti_days", "brent_days"))
core[num4] <- lapply(core[num4], round, 4)
core$deflator <- round(core$deflator, 6)
rownames(core) <- NULL


# 6. Checks --------------------------------------------------------------------
stopifnot(!anyDuplicated(core$week), all(weekday_num(core$week) == 1L))
gaps <- core$week[c(FALSE, as.numeric(diff(core$week)) != 7)]
if (length(gaps)) warning("Weekly gaps before: ", paste(format(gaps), collapse = ", "))
if (any(core$wti_days == 0, na.rm = TRUE)) warning("Some weeks have no WTI trading days.")

cat("core_weekly:", nrow(core), "weeks,", format(min(core$week)), "to", format(max(core$week)), "\n")
cat("Missing values by column:\n")
print(colSums(is.na(core)))
print(summary(core[, c("gas_nom", "diesel_nom", "wti_nom", "brent_nom")]))


# 7. Write ---------------------------------------------------------------------
write.csv(core, file.path("data", "core_weekly.csv"), row.names = FALSE)
writeLines(c(
  paste("Built:", format(Sys.time(), "%Y-%m-%d %H:%M %Z")),
  paste("R version:", R.version.string),
  paste("Weeks:", nrow(core)),
  paste("First week:", format(min(core$week))),
  paste("Last week:", format(max(core$week))),
  paste0("Real prices: constant ", base_year, " dollars, CPIAUCSL base = ", round(cpi_base, 3), base_note),
  "Raw FRED pull times: data/raw/pull_log.csv"
), file.path("data", "core_weekly_meta.txt"))
cat("Wrote data/core_weekly.csv and data/core_weekly_meta.txt\n")


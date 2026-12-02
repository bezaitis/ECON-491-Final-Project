# Merge Guidelines: ECON 491 Gas Price Project

Everyone works off one shared core dataset. Each person builds their own variables in a separate **side file** and merges it onto the core by `week`. If you follow the rules below, every side file will merge cleanly and the row count will never change.

All work is in R (base R only, no packages needed). Open `ECON491_gas.Rproj` in RStudio before running anything so file paths resolve to this folder.

## Files

| File | What it is | Rule |
|---|---|---|
| `week_helpers.R` | Shared functions for dates, checks, merging, lags | Don't edit your own copy. Propose changes to the group. |
| `build_core.R` | Builds the core from FRED | Jack runs it. Everyone else uses the CSV. |
| `data/core_weekly.csv` | The core dataset | Read only |
| `data/core_weekly_meta.txt` | Build date, sample, CPI base | Read only |
| `data/raw/` | Original downloads, unedited (this is our data vintage) | Never edit files here by hand |
| `build_side_TEMPLATE.R` | Starting point for your side file | Copy and rename |
| `data/side_<topic>.csv` | Your variables | One file per person or topic |

## What the core contains

One row per week, from the first GASREGW week (August 1990) to the pull date. `week` is the Monday EIA collects retail pump prices. It is the only merge key.

| Column | Meaning | Units | Source |
|---|---|---|---|
| `week` | Monday of the EIA retail price survey | Date | |
| `gas_nom` | Retail regular gasoline, all formulations, U.S. average | $/gallon | FRED GASREGW |
| `diesel_nom` | Retail on-highway diesel, U.S. average (starts March 1994) | $/gallon | FRED GASDESW |
| `wti_nom` | WTI spot, average of trading days in the 7 days before `week` | $/barrel | FRED DCOILWTICO |
| `brent_nom` | Brent spot, same averaging | $/barrel | FRED DCOILBRENTEU |
| `wti_nom_gal`, `brent_nom_gal` | Crude divided by 42 | $/gallon | derived |
| `gas_real`, `diesel_real`, `wti_real`, `brent_real` | Nominal divided by `deflator` | constant 2025 $ | derived |
| `cpi` | CPI-U for the month `week` falls in | index | FRED CPIAUCSL |
| `deflator` | `cpi` divided by the 2025 average CPI | ratio | derived |
| `wti_days`, `brent_days` | Trading days behind each weekly crude average | count | derived |

## Agreed definitions

These are fixed. If you think one should change, bring it to the group instead of changing it in your own code.

1. **Key.** Weekly, one row per `week`, always a Monday, stored as an R `Date`.
2. **Outcomes.** GASREGW for gasoline and GASDESW for diesel. Not GASREGCOVW.
3. **Crude.** WTI is the default predictor. Brent is the robustness check.
4. **Daily to weekly.** Average of the trading days in the 7 days before the Monday. Never include the Monday itself or anything after it.
5. **Units.** Pump prices are per gallon, crude is per barrel. Use the `_gal` columns (crude / 42) whenever you subtract crude from a per-gallon price, such as RBOB in a crack spread.
6. **Nominal vs real.** Both are in the core. Pick one per model and never mix nominal and real variables in the same regression. To deflate a new dollar series, divide it by `deflator` from the core.
7. **Sample.** Keep every core week in your side file, even if your variable starts later. It will be `NA` there. Each model picks its own sample from complete cases. Late starters to keep in mind: diesel (1994) and the broad dollar index (2006).
8. **Vintage.** `read_fred()` downloads each series once into `data/raw/` and logs the time in `pull_log.csv`. Don't refresh unless the group agrees, because FRED revises some series and a refresh changes everyone's numbers.
9. **Missing values.** Leave them as `NA`. Don't fill, carry forward, interpolate, or replace with 0 in a side file. If a model needs filled values, do it in that model's script and say so in the write-up.
10. **Outliers.** Keep raw values as they are. WTI settled at -$37.63 on April 20, 2020. It stays in, so the week of April 27, 2020 has an unusually low average. Handle odd weeks in the modeling (a dummy, a robustness check), not by editing data.

## Putting your data on the weekly key

Pick the helper based on how your source dates its observations.

| Source is dated... | Examples | Use | Lands on |
|---|---|---|---|
| Daily | VIX, broad dollar index, Henry Hub, RBOB spot, daily GPR | `daily_to_week(df, "col")` | Average of the 7 days before the Monday |
| Weekly, by the Friday the week ends | EIA refinery utilization, gasoline stocks, product supplied | `weekly_to_week(date)` | The Monday after that Friday |
| Monthly | Monthly GPR | `monthly_to_week(df, "col", core$week)` | Every Monday in that month |
| By event day | HURDAT2 Gulf landfalls (0/1) | `daily_to_week(df, "col", fun = max, add_count = FALSE)` | 1 if any event in the 7 days before the Monday |
| Calendar rule | Summer blend season, hurricane season | Compute directly from `core$week` | |

Before converting anything, check the series notes on FRED or EIA to see how its weeks are dated.

**Timing.** EIA weekly supply data covers the week ending Friday but comes out the following Wednesday, two days after the Monday it lands on. Monthly data like CPI and GPR also comes out after the month ends. That's fine for explaining prices in the same week. But in any model that claims to *forecast*, lag these variables at least one week (`add_lags`), or use `lag_months = 1` for monthly data, so the model only uses information that existed at the time.

## Building your side file

1. Copy `build_side_TEMPLATE.R` to `build_side_<topic>.R`.
2. Read FRED series with `read_fred("SERIES_ID")`. For anything else (EIA, GPR, HURDAT2), save the original download unedited in `data/raw/` and read it from there in your script.
3. Convert to the weekly key using the table above.
4. Keep `week` plus your variables at their raw level. Lags, changes, logs, and spreads get built after merging (see below).
5. Run `check_side_file(side, core)` and make sure it passes.
6. Save as `data/side_<topic>.csv`. Share both the CSV and your script.

`check_side_file()` enforces: exactly one row per week, `week` as a Monday `Date`, lowercase snake_case names, and no names already used in the core.

## Naming

Build names in this order: base name, then dollar basis, then unit conversion, then transformations. Example: `wti_nom_gal_l2`.

| Piece | Meaning | Example |
|---|---|---|
| `_nom`, `_real` | Dollar basis (dollar series only) | `rbob_nom` |
| `_gal` | Converted to per gallon | `wti_nom_gal` |
| `_log` | Natural log | `gas_nom_log` |
| `_d1` | Week-over-week change | `wti_nom_d1` |
| `_up`, `_dn` | Positive and negative parts of the change | `wti_nom_up` |
| `_l1`, `_l4` | Lagged 1 or 4 weeks | `wti_nom_l4` |
| `_days` | Observations behind a weekly average | `vix_days` |

Series that aren't in dollars get no `_nom`: `vix`, `gpr`, `refinery_util`.

## Merging and derived variables

```r
source("week_helpers.R")
core <- read_project_csv("data/core_weekly.csv")

df <- merge_core(core,
                 "data/side_supply.csv",
                 "data/side_risk.csv",
                 "data/side_calendar.csv")

df <- add_lags(df, "wti_nom", 1:4)      # wti_nom_l1 ... wti_nom_l4
df <- add_changes(df, "wti_nom")        # wti_nom_d1, wti_nom_up, wti_nom_dn
df$gas_nom_log <- log(df$gas_nom)
df$crack_nom <- df$rbob_nom - df$wti_nom_gal
```

`merge_core()` checks every side file, left joins on `week`, and stops if the row count changes. Always build lags and changes with `add_lags()` and `add_changes()` after merging. They match on dates rather than row positions, so a missing week can't shift a series.

Don't save derived variables back into side files. Everyone builds them in their analysis script from the same helpers, so each one has a single definition.

## Data dictionary

Add a row for every variable in your side file.

| Column | Side file | Meaning | Units | Source and series ID | Starts | Owner |
|---|---|---|---|---|---|---|
| `vix` | `side_war_risk.csv` | CBOE VIX, average of trading days in the 7 days before `week` | index | FRED VIXCLS | 1990 | |
| `vix_days` | `side_war_risk.csv` | Trading days behind `vix` | count | derived | 1990 | |
| `gpr` | `side_war_risk.csv` | Geopolitical Risk index for the month `week` falls in | index (1985–2019 = 100) | Caldara and Iacoviello, `GPR` in `data_gpr_export.xls` | 1985 | |
| `gprt` | `side_war_risk.csv` | GPR threats subindex, same month | index | Caldara and Iacoviello, `GPRT` | 1985 | |
| `gpra` | `side_war_risk.csv` | GPR acts subindex, same month | index | Caldara and Iacoviello, `GPRA` | 1985 | |
| `gprd` | `side_war_risk.csv` | Daily GPR index, average of the 7 days before `week` | index | Caldara and Iacoviello, `GPRD` in `data_gpr_daily_recent.xls` | 1985 | |
| `gprd_days` | `side_war_risk.csv` | Days behind `gprd` | count | derived | 1985 | |
| | | | | | | |

## Before you share a side file

- [ ] `check_side_file(side, core)` passes
- [ ] Raw downloads are in `data/raw/`, unedited
- [ ] Your script runs top to bottom in a fresh R session
- [ ] Data dictionary rows are filled in

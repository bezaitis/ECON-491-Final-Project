# ECON 491 Final Project: Do Gas Prices Follow Crude Oil?

Group project for ECON 491 (Applied Machine Learning in Economics), UIUC, Fall 2026.

Open `ECON491_gas.Rproj` in RStudio before running anything. Read `MERGE_GUIDELINES.md` before adding data.

- `data/core_weekly.csv`: shared weekly core dataset (gas, diesel, WTI, Brent; nominal and real), built by `build_core.R`
- `data/raw/`: original FRED downloads, the data vintage everyone uses
- `week_helpers.R`: shared functions for dates, checks, merging, and lags
- `build_side_TEMPLATE.R`: starting point for each person's side file

Workflow: pull before you start, commit only your own `build_side_<topic>.R` and `data/side_<topic>.csv`, and push when your script runs cleanly. Changes to shared files go to the group first.

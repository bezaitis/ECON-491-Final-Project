# ECON 491 Final Project: Do Gas Prices Follow Crude Oil?

Group project for ECON 491 (Applied Machine Learning in Economics), UIUC, Fall 2026.

Open `ECON491_gas.Rproj` in RStudio before running anything. Read `MERGE_GUIDELINES.md` before adding data.

- `data/core_weekly.csv`: shared weekly core dataset (gas, diesel, WTI, Brent; nominal and real), built by `build_core.R`
- `data/raw/`: original FRED downloads, the data vintage everyone uses
- `week_helpers.R`: shared functions for dates, checks, merging, and lags
- `build_side_TEMPLATE.R`: starting point for each person's side file

Workflow: pull before you start, commit only your own `build_side_<topic>.R` and `data/side_<topic>.csv`, and push when your script runs cleanly. Changes to shared files go to the group first.

## Modeling conventions

**Real prices.** Models use real prices (constant 2025 dollars) by default: the `_real` columns in the core, or any new dollar series divided by the core's `deflator`. Use nominal prices only if your question specifically needs them, and say so in the write-up.

**Chronological train/test split.** Train on weeks before `TEST_START` (January 7, 2019, set in `week_helpers.R`) and report test MSE on weeks from `TEST_START` onward; `is_test(week)` flags the test weeks. Don't split weeks randomly: with weekly prices that lets a model learn from the future. Everyone uses the same cutoff so test errors are comparable across models. Deviate only if your question requires it (for example, comparing specific conflict periods), and note why in your script and the write-up.

# ECON 491 Final Project: Do Gas Prices Follow Crude Oil?

Group project for ECON 491 (Applied Machine Learning in Economics), UIUC, Fall 2026.

**The question.** How well does crude oil alone predict U.S. retail gasoline and diesel prices, and how much does each additional set of predictors (supply, war and risk, seasonality, and so on) improve on that?

Open `ECON491_gas.Rproj` in RStudio before running anything, so file paths resolve to this folder. Read `MERGE_GUIDELINES.md` before adding data and `WRITEUP_GUIDELINES.md` before writing your report section.

**Deliverable.** One R Markdown report knit to PDF (`final_report.Rmd`), submitted with the whole project folder zipped so the professor can rerun every result with `run_all.R`.

## How the project works

Every part of the project moves through the same six stages. Each person owns one question and the files for it; the shared files tie everything together.

**1. Core data (shared, built once).** `build_core.R` pulls retail gas, diesel, WTI, Brent, and CPI from FRED and writes `data/core_weekly.csv`: one row per week, keyed on `week` (the Monday EIA collects pump prices), with nominal and real prices. Everyone builds on this file and nobody edits it. Changes to it go through the group.

**2. Bring in your data (one side file per person).** Write `build_side_<topic>.R` (start from `build_side_TEMPLATE.R`). It reads your sources, puts them on the Monday `week` key with the helpers in `week_helpers.R`, runs `check_side_file()`, and saves `data/side_<topic>.csv`. Side files hold variables at their raw level only. Original downloads go in `data/raw/`, unedited. The detailed rules are in `MERGE_GUIDELINES.md`.

**3. Run your analysis (one script per question).** Write `analysis_<topic>.R`. It sources `week_helpers.R`, reads the core, merges in the side files it needs with `merge_core()`, and builds derived variables (lags, changes, logs, interactions) inside the script. Fit models on the training weeks and score them on the test weeks (see Modeling conventions). Stick to methods covered in the ECON 491 R labs and lecture slides.

**4. Compare to the baseline.** Every model is judged by how much it beats the crude-only baseline on the same test weeks (see How models are compared). Save your results as `output/<topic>_results.csv` in the standard format and your figures as `output/figures/<topic>_*.png`.

**5. Write up.** Copy `writeup/_TEMPLATE.Rmd` to `writeup/<topic>.Rmd` and write the section for your question: what you added, how you modeled it, and how it compares with the baseline. The section reads your saved results and figures (it never fits models), and `final_report.Rmd` includes it automatically. Rules and checklist: `WRITEUP_GUIDELINES.md`.

**6. Assemble.** `build_final.R` (written at the end) stacks every `output/*_results.csv` into one comparison table and builds the fully merged panel for the all-predictor models. `run_all.R` reruns every script in a fresh R session and knits `final_report.pdf`; that run, plus the zipped project, is the submission.

### Folder layout

```
Final Project/
├── README.md                 this overview
├── MERGE_GUIDELINES.md       data rules: week key, units, naming, missing values
├── WRITEUP_GUIDELINES.md     report rules: your section, knitting, submitting
├── run_all.R                 reruns everything and knits the report (what the professor runs)
├── final_report.Rmd          main report; pulls in every writeup/<topic>.Rmd
├── week_helpers.R            shared functions (dates, checks, merging, lags, test split)
├── build_core.R              builds the core dataset
├── build_side_<topic>.R      each person's data script
├── analysis_<topic>.R        each person's models
├── build_final.R             stacks all results (end of project)
├── writeup/
│   ├── _TEMPLATE.Rmd         copy this to start your section
│   └── <topic>.Rmd           each person's report section
├── data/
│   ├── raw/                  original downloads, unedited (the shared data vintage)
│   ├── core_weekly.csv       shared core
│   └── side_<topic>.csv      each person's variables
└── output/
    ├── <topic>_results.csv   each question's results table
    └── figures/              <topic>_*.png
```

### Who owns what

| Question | Owner | Data script | Analysis script |
|---|---|---|---|
| Crude-only baseline: how well crude predicts gas vs diesel | John | `build_core.R` | `analysis_crude_baseline.R` |
| War and risk: does risk change how crude passes through? | Lucas | `build_side_war_risk.R` | `analysis_war_risk.R` |
| Crude pass-through and lags: do rises pass through faster than falls, and do lags help? | Arjun | none (core data only) | `analysis_passthrough.R` |
| Seasonality: does the calendar improve on crude alone? | Siheng | none (core data only) | `analysis_seasonality.R` |
| | | | |

Add your row when you start.

## Modeling conventions

**Real prices.** Models use real prices (constant 2025 dollars) by default: the `_real` columns in the core, or any new dollar series divided by the core's `deflator`. Crude enters per gallon (`wti_real / 42`) so its coefficient reads as pass-through to the pump. Use nominal prices only if your question specifically needs them, and say so in the write-up.

**Chronological train/test split.** Train on weeks before `TEST_START` (January 7, 2019, set in `week_helpers.R`) and report test MSE on weeks from `TEST_START` onward; `is_test(week)` flags the test weeks. Don't split weeks randomly: with weekly prices that lets a model learn from the future. Everyone uses the same cutoff so test errors are comparable across models. Deviate only if your question requires it (for example, comparing specific conflict periods), and note why in your script and the write-up.

**No lookahead.** A predictor can only use information that existed by that Monday. Daily data averaged over the prior week is fine. Monthly data (GPR, CPI-based measures) and EIA weekly supply data are published with a delay, so lag them (`lag_months = 1`, or `add_lags()`) in any model scored on the test period.

## How models are compared

**The baseline.** Model M1 in `analysis_crude_baseline.R`: `gas_real ~ wti_real_gal` for gasoline and `diesel_real ~ wti_real_gal` for diesel, fit on the training weeks. Every other model in the project is measured against it.

**The score.** Test MSE on the shared test weeks, plus test RMSE (its square root, in dollars per gallon). Report improvement over the baseline as `1 - test_mse / baseline_mse`. A value of 0.10 means the model cuts the baseline's test error by 10%; a negative value means it does worse than crude alone.

**Same weeks, always.** A model and the baseline it's compared to must use the same training weeks. If your predictors start late or lags drop early rows, refit M1 on your exact training sample (same rows, same outcome) before computing improvement. The test weeks never change.

**Gas vs diesel.** Diesel prices run higher than gas, so when comparing across the two outcomes, also report RMSE divided by the mean test-period price of that outcome.

**Standard results format.** Each `output/<topic>_results.csv` has one row per outcome and model, with these columns:

| Column | Meaning |
|---|---|
| `outcome` | `gas` or `diesel` |
| `model` | short label, e.g. `M1 + GPR x crude` |
| `train_r2` | R-squared on the training weeks |
| `test_mse`, `test_rmse` | error on the test weeks |
| `n_train`, `n_test` | weeks used |
| `baseline_mse` | M1's test MSE on the same training sample (not needed in the baseline file) |
| `improvement` | `1 - test_mse / baseline_mse` (not needed in the baseline file) |

Keep the column names exactly so `build_final.R` can stack every file.

## Git workflow

Pull before you start. Commit only your own files (`build_side_<topic>.R`, `analysis_<topic>.R`, `data/side_<topic>.csv`, `writeup/<topic>.Rmd`, your outputs and any new raw downloads), and push when your script runs top to bottom in a fresh R session and `final_report.Rmd` knits with your section. Changes to shared files (`week_helpers.R`, `build_core.R`, the core CSV, `final_report.Rmd`, `run_all.R`, this README, the guidelines) go to the group first. If your script needs a new package, add it to the `packages` list in `run_all.R` and tell the group.

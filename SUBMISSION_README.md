# Do Gas Prices Follow Crude Oil?

ECON 491 Final Project, University of Illinois, Fall 2026.
Siheng An (sihenga2), John Bezaitis (jackb8), Lucas Meyer (lucasdm2), Arjun Sahu (arjunbs2).

**The report is `final_report.pdf`.** Everything below is only needed to rerun the results.

## The question

How well does crude oil alone predict U.S. retail gasoline and diesel prices,
and how much does each additional set of predictors improve on that? Each
group member tested one set of predictors against a shared crude-only baseline:

| Question | Author | Data script | Analysis script | Report section |
|---|---|---|---|---|
| Crude-only baseline | John Bezaitis | `build_core.R` | `analysis_crude_baseline.R` | `writeup/crude_baseline.Rmd` |
| Crude pass-through and lags | Arjun Sahu | none (core data only) | `analysis_passthrough.R` | `writeup/passthrough.Rmd` |
| Seasonality | Siheng An | none (core data only) | `analysis_seasonality.R` | `writeup/seasonality.Rmd` |
| War and risk | Lucas Meyer | `build_side_war_risk.R` | `analysis_war_risk.R` | `writeup/war_risk.Rmd` |

## Reproducing the results

1. Open `ECON491_gas.Rproj` in RStudio, so file paths resolve to this folder.
2. Run `run_all.R` (Source). It installs any missing R packages, rebuilds the
   datasets from the original downloads in `data/raw/` (nothing is downloaded),
   runs every analysis script in a fresh R session, and knits
   `final_report.pdf`. It takes about 5 minutes.

Knitting the PDF needs LaTeX. If it is not installed, run this once in R:

```r
install.packages("tinytex"); tinytex::install_tinytex()
```

## What is in this folder

```
run_all.R                  reruns everything and knits the report
final_report.Rmd           main report; includes each writeup/<topic>.Rmd
final_report.pdf           the knit report
week_helpers.R             shared functions (dates, merging, lags, train/test split)
build_core.R               builds the shared weekly dataset
build_side_war_risk.R      builds the war and risk variables
analysis_<topic>.R         one script per question
writeup/<topic>.Rmd        one report section per question
data/raw/                  original downloads (FRED, Caldara-Iacoviello GPR); see data/raw/README.md
data/core_weekly.csv       shared weekly dataset (rebuilt by run_all.R)
data/side_war_risk.csv     war and risk variables (rebuilt by run_all.R)
output/<topic>_results.csv each question's results table
output/figures/            figures used in the report
```

Models are trained on weeks before January 7, 2019 and scored on the same
400 test weeks from that date on. Every model is compared with the crude-only
baseline (M1) on those weeks; see Section 3 of the report.

# Writeup Guidelines: ECON 491 Gas Price Project

We submit one R Markdown report, knit to PDF, plus the whole project folder zipped so the professor can rerun everything. Each person writes the section for their own question and reports how it compares with the crude-only baseline (M1).

## How the report is put together

| File | What it is | Who edits it |
|---|---|---|
| `final_report.Rmd` | Main report: introduction, data, how models are compared, cross-question table, conclusion. Pulls in every section below. | Shared: changes go to the group |
| `writeup/_TEMPLATE.Rmd` | Starting point for a section | Nobody (copy it) |
| `writeup/<topic>.Rmd` | Your section | You only |
| `run_all.R` | Reruns every build and analysis script, then knits the report | Shared |

`final_report.Rmd` includes every `writeup/<topic>.Rmd` automatically (baseline first, then the rest in name order), so you never need to edit it to add your section.

The report only **reads** results. All modeling stays in `analysis_<topic>.R`, which saves `output/<topic>_results.csv` and `output/figures/<topic>_*.png`. Your section reads those files. That keeps knitting fast and means every number in the PDF comes from one place.

## Adding your section

1. Pull. Copy `writeup/_TEMPLATE.Rmd` to `writeup/<topic>.Rmd`, using the topic in your script names (`analysis_war_risk.R` → `writeup/war_risk.Rmd`).
2. Replace every `TOPIC` in the file with your topic: chunk labels, object names, file names.
3. Fill in the sections below. Run your analysis script so `output/` is current, then knit `final_report.Rmd` and check your section.
4. Commit your `.Rmd` with your outputs and push. Don't commit the knit PDF or LaTeX files until the final version.

## What your section covers

Aim for 2 to 3 PDF pages, with at most 2 figures and 1 to 2 tables.

| Heading | What goes in it |
|---|---|
| Question | What you asked and why it could improve on crude alone |
| Data | Variables added, sources and series IDs, start dates, how they reached the weekly key, how you avoided lookahead |
| Method | Models fit and how they were tuned (course methods, time-ordered CV) |
| Results compared with the baseline | Table of test RMSE and improvement over M1, one figure, the main numbers in the text |
| What it means | Does your set of predictors beat crude alone, by how much, for which fuel, and is the gain bigger than its uncertainty? |
| Limitations | What could mislead, what you'd try next |

**Comparing with the baseline.** Report improvement as `1 - test_mse / baseline_mse`, with M1 refit on your exact training weeks (the README's rules). If your models use last week's pump price, they also have to beat a random walk (this week's price = last week's), because that alone beats M1 by a wide margin. Report both.

## Rules that keep the knit working

- **No YAML header and no `knitr::opts_chunk$set()`.** Your file is a section. Start with a `## ` heading and use `###` below it.
- **Start every chunk label with your topic:** `war_risk-table`, not `table`. Two chunks with the same label anywhere in the report stop the knit.
- **Start every R object name with your topic:** `war_risk_res`, not `res`. All sections run in one R session, so a plain name can overwrite another section's object.
- **No hand-typed results.** Put numbers in the text with inline R from your results file, e.g. `` `r pct(war_risk_best$improvement)` ``. When someone reruns with new data, the text updates on its own.
- **Tables with `results_table()` or `knitr::kable()`.** Figures with `fig("<topic>_name.png")`.
- **Plain characters only in text:** no ≤, ≥, ×, curly quotes pasted from Word, or emoji. LaTeX can fail on them. Write math as `$\le$`.
- **Dollar signs:** inline numbers from `usd()` are already escaped. When you type a price by hand in the text, write `\$`.
- **Paths are relative to the project folder** (`output/figures/...`), same as in your scripts.

## Helpers available in every section

Defined in the setup chunk of `final_report.Rmd`:

| Helper | Returns |
|---|---|
| `read_results("topic")` | `output/topic_results.csv` as a data frame |
| `best_model(res, "gas")` | The row with the lowest test MSE for one outcome |
| `results_table(res, caption, cols = ...)` | A formatted table. Default columns: outcome, model, test RMSE, improvement |
| `fig("file.png")` | A figure from `output/figures/` |
| `pct(x, digits = 0)`, `usd(x, digits = 3)` | `0.123` → 12%, `0.26` → $0.260, for the text |
| `m1_gas`, `m1_diesel` | The baseline M1 rows from `output/baseline_results.csv` |
| `TEST_START` | The first test week |

## Before you push your section

- [ ] `analysis_<topic>.R` runs top to bottom in a fresh R session and saved current outputs
- [ ] `final_report.Rmd` knits with your section in it
- [ ] No `TODO` left in your section
- [ ] Every number in your text comes from inline R
- [ ] Any new package is in the `packages` list in `run_all.R` (tell the group)

## Knitting setup (once per computer)

Knit from RStudio (it comes with pandoc). The PDF also needs LaTeX. The easiest way to get it:

```r
install.packages("tinytex")
tinytex::install_tinytex()
```

## Submitting

At the end, once everyone has signed off, one person:

1. Runs `run_all.R` in a fresh R session. It rebuilds every result from `data/raw/` and knits `final_report.pdf`.
2. Commits the final PDF and outputs.
3. Runs `package_submission.R`. It builds `ECON491_final_project.zip` from the committed project, leaves out what the professor doesn't need (these guidelines, the templates, the packaging script), and swaps this README for `SUBMISSION_README.md`, which is written for the professor. It stops if anything is uncommitted or the PDF is older than the results.

The professor unzips it, opens `ECON491_gas.Rproj`, and runs `run_all.R`.

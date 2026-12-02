# data/raw

Original downloads. These files are the project's data vintage: don't edit them by hand and don't refresh them unless the group agrees (see `MERGE_GUIDELINES.md`, guideline 8).

## FRED series

`CPIAUCSL.csv`, `DCOILBRENTEU.csv`, `DCOILWTICO.csv`, `GASDESW.csv`, `GASREGW.csv` and `VIXCLS.csv` are downloaded by `read_fred()` in `week_helpers.R`. Their pull times are written to `pull_log.csv` automatically.

Known gap: FRED has no value for October 2025 in `CPIAUCSL.csv`, because BLS never published that month (federal government shutdown). `build_core.R` handles this explicitly.

## Geopolitical Risk (GPR) index

Source: Caldara, Dario and Matteo Iacoviello, "Measuring Geopolitical Risk," *American Economic Review*, 2022. Data page: https://www.matteoiacoviello.com/gpr.htm

| File | What it is | Used by |
|---|---|---|
| `data_gpr_export.xls` | Original monthly GPR download from the data page | Kept as the source of `gpr_monthly.csv` |
| `data_gpr_daily_recent.xls` | Original daily GPR download from the data page | Kept as the source of `gpr_daily.csv` |
| `gpr_monthly.csv` | `data_gpr_export.xls` saved as CSV | `build_side_war_risk.R` |
| `gpr_daily.csv` | `data_gpr_daily_recent.xls` saved as CSV | `build_side_war_risk.R` |

**Why there are CSV copies.** The project uses base R only, and base R can't read `.xls`. The `.xls` files are the unedited originals; the CSVs are format conversions of them, made in a spreadsheet program with "Save As CSV". They are meant to be identical to the originals, with no values, rows or columns edited. This hasn't been checked cell by cell: the file owner should confirm it.

**Quirks from the conversion.** Scripts must handle these, and `build_side_war_risk.R` does:

- Both CSVs start with a UTF-8 byte-order mark. Read them with `fileEncoding = "UTF-8-BOM"`, or the first column name comes in garbled on some systems.
- Dates are written `m/d/yyyy` (read with `format = "%m/%d/%Y"`).
- Values of 1,000 or more in `gpr_daily.csv` carry a thousands separator and are quoted (for example `"1,045.60"`), so `GPRD` reads as text until the commas are removed.
- `gpr_daily.csv` also has the spreadsheet's variable-label columns (`var_name`, `var_label`) beside the data. They aren't used.

**Download date.** The files were added in commit `65ff463` (2026-12-01). The daily file runs through 2026-12-01, so the download was on that date. The last monthly row (November 2026) was exported before the month ended and covers only part of it.

TODO (file owner): add the exact download time here, and save the next refresh the same way.

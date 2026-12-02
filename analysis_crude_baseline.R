# analysis_crude_baseline.R
# ECON 491 Final Project: crude-only baseline
#
# Question: How well does crude oil alone predict retail gasoline prices
# versus retail diesel prices?
#
# This is the project baseline. Every richer model gets compared against the
# test MSEs in output/baseline_results.csv, so it stays deliberately simple.
#
# Methods are limited to the course labs (Lect5-Lect6_Regression.R and
# Lect10-resample-Rlab.R): lm, summary, confint, predict, poly, glm + cv.glm,
# test MSE computed by hand, and base graphics.
#
# NOTE ON INFERENCE: weekly prices are strongly autocorrelated, so the usual
# lm standard errors (and the t-stats, p-values and confint() intervals built
# from them) are understated. We report them because the labs do, but the
# focus here is prediction accuracy on held-out weeks, not significance.
#
# Run top to bottom in a fresh R session with the project folder as the
# working directory (open ECON491_gas.Rproj first).


# ---- 0. Setup ------------------------------------------------------------------

library(boot)              # cv.glm(), as in the Lect10 lab
source("week_helpers.R")   # read_project_csv(), add_lags(), is_test()

dir.create(file.path("output", "figures"), recursive = TRUE, showWarnings = FALSE)


# ---- 1. Data -------------------------------------------------------------------

core <- read_project_csv("data/core_weekly.csv")

# Real crude in dollars per gallon, so the slope reads as pass-through:
# dollars at the pump per $1/gal change in crude (repo convention: real prices).
core$wti_real_gal   <- core$wti_real / 42
core$brent_real_gal <- core$brent_real / 42   # robustness check only

# Four weekly lags of WTI, matched on dates (built before subsetting so the
# first lag weeks can draw on weeks before the sample starts)
core <- add_lags(core, "wti_real_gal", 1:4)
lag_vars <- paste0("wti_real_gal_l", 1:4)

# Common sample: gas, diesel, WTI and all four WTI lags observed. Diesel starts
# March 1994, so gas and diesel are compared on identical weeks, and M1 and M2
# are fit and tested on the same weeks.
keep <- complete.cases(core[, c("gas_real", "diesel_real", "wti_real_gal", lag_vars)])
df <- core[keep, ]
cat("Common sample:", format(min(df$week)), "to", format(max(df$week)),
    "(", nrow(df), "weeks )\n")

# Shared chronological split (never random): train before TEST_START, test after
train <- !is_test(df$week)
test  <-  is_test(df$week)
cat("Train weeks:", sum(train), " Test weeks:", sum(test),
    " Test starts:", format(TEST_START), "\n")

outcomes <- c(gas = "gas_real", diesel = "diesel_real")


# ---- 2. Helper for the results table --------------------------------------------

# Test MSE by hand, as in the lab: mean((y - yhat)^2) on the test weeks
test_mse <- function(fit, data, y, test_rows) {
  yhat <- predict(fit, newdata = data[test_rows, ])
  mean((data[test_rows, y] - yhat)^2)
}

results <- data.frame()
add_result <- function(outcome, model, fit, data, y, train_rows, test_rows) {
  mse <- test_mse(fit, data, y, test_rows)
  data.frame(outcome  = outcome,
             model    = model,
             train_r2 = summary(fit)$r.squared,
             test_mse = mse,
             test_rmse = sqrt(mse),
             n_train  = sum(train_rows),
             n_test   = sum(test_rows))
}

fits <- list()   # keep fitted models for plots and the summary


# ---- 3. M1: simple regression on WTI ---------------------------------------------
# model: y = b0 + b1 * wti_real_gal + e

for (o in names(outcomes)) {
  y <- outcomes[o]
  f <- as.formula(paste(y, "~ wti_real_gal"))
  fit1 <- lm(f, data = df, subset = train)
  fits[[paste0(o, "_m1")]] <- fit1

  cat("\n==========", toupper(o), "- M1: y ~ wti_real_gal (training weeks) ==========\n")
  print(summary(fit1))
  print(confint(fit1))

  results <- rbind(results, add_result(o, "M1 simple (WTI)", fit1, df, y, train, test))
}


# ---- 4. M2: distributed lag, current WTI plus 4 weekly lags ----------------------
# model: y = b0 + b1 * wti + b2 * wti_l1 + ... + b5 * wti_l4 + e
# The long-run pass-through is the sum of the five crude coefficients.

for (o in names(outcomes)) {
  y <- outcomes[o]
  f <- as.formula(paste(y, "~", paste(c("wti_real_gal", lag_vars), collapse = " + ")))
  fit2 <- lm(f, data = df, subset = train)
  fits[[paste0(o, "_m2")]] <- fit2

  cat("\n", toupper(o), "- M2 long-run pass-through (sum of crude coefs):",
      round(sum(coef(fit2)[-1]), 3), "\n")

  results <- rbind(results, add_result(o, "M2 distributed lag (4 lags)", fit2, df, y, train, test))
}


# ---- 5. M3: polynomial in WTI, degree chosen by 10-fold CV ------------------------
# As in the Lect10 lab: loop over degrees with glm + cv.glm(K = 10), on the
# training weeks only, pick the degree with the lowest CV error, then refit
# that degree on all training weeks and score it on the test weeks.
# cv.glm assigns folds at random; that is acceptable here because it only
# chooses the degree within the training period, and the test weeks stay untouched.

df_train <- df[train, ]
cv_errors <- list()

for (o in names(outcomes)) {
  y <- outcomes[o]
  set.seed(491)
  cv.error.10 <- rep(0, 5)
  for (i in 1:5) {
    glm.fit <- glm(as.formula(paste(y, "~ poly(wti_real_gal,", i, ")")), data = df_train)
    cv.error.10[i] <- cv.glm(df_train, glm.fit, K = 10)$delta[1]
  }
  cv_errors[[o]] <- cv.error.10
  best_deg <- which.min(cv.error.10)
  cat("\n", toupper(o), "- 10-fold CV error by degree:", round(cv.error.10, 4),
      "-> chosen degree:", best_deg, "\n")

  fit3 <- lm(as.formula(paste(y, "~ poly(wti_real_gal,", best_deg, ")")),
             data = df, subset = train)
  fits[[paste0(o, "_m3")]] <- fit3

  results <- rbind(results, add_result(o, paste0("M3 polynomial (degree ", best_deg, ")"),
                                       fit3, df, y, train, test))
}

# CV error curves, as in the lab
png(file.path("output", "figures", "baseline_cv_poly_degree.png"), width = 900, height = 450)
par(mfrow = c(1, 2))
for (o in names(outcomes)) {
  plot(cv_errors[[o]], type = "b", pch = "*", xlab = "Polynomial degree",
       ylab = "10-fold CV MSE", main = paste(o, ": CV error by degree"))
}
par(mfrow = c(1, 1))
invisible(dev.off())


# ---- 6. Robustness: M1 with Brent instead of WTI -----------------------------------
# Same weeks as the main sample, minus any week with no Brent price.

for (o in names(outcomes)) {
  y <- outcomes[o]
  ok <- !is.na(df$brent_real_gal)
  fitb <- lm(as.formula(paste(y, "~ brent_real_gal")), data = df, subset = train & ok)
  fits[[paste0(o, "_brent")]] <- fitb
  results <- rbind(results, add_result(o, "M1 simple (Brent, robustness)", fitb, df, y,
                                       train & ok, test & ok))
}


# ---- 7. Results table --------------------------------------------------------------

results <- results[order(results$outcome != "gas"), ]   # gas rows first
rownames(results) <- NULL
cat("\n========== Baseline results (test period from", format(TEST_START), ") ==========\n")
print(format(results, digits = 4), row.names = FALSE)
write.csv(results, file.path("output", "baseline_results.csv"), row.names = FALSE)


# ---- 8. Figures ----------------------------------------------------------------------

# 8a. Each outcome vs crude with the M1 line (training fit)
png(file.path("output", "figures", "baseline_scatter_m1.png"), width = 1000, height = 500)
par(mfrow = c(1, 2))
for (o in names(outcomes)) {
  y <- outcomes[o]
  plot(df$wti_real_gal[train], df[train, y], pch = 20, col = "grey50",
       xlab = "WTI, real $/gal", ylab = paste(o, "retail, real $/gal"),
       main = paste(o, "vs crude (M1)"),
       xlim = range(df$wti_real_gal), ylim = range(df[, y]))
  points(df$wti_real_gal[test], df[test, y], pch = 20, col = "orange")
  abline(fits[[paste0(o, "_m1")]], col = "red", lwd = 2)
  legend("topleft", c("Train weeks", "Test weeks", "M1 fit (train)"),
         col = c("grey50", "orange", "red"), pch = c(20, 20, NA), lty = c(NA, NA, 1), lwd = 2)
}
par(mfrow = c(1, 1))
invisible(dev.off())

# 8b. Actual vs M1 and M2 predictions over time, test period marked
png(file.path("output", "figures", "baseline_pred_over_time.png"), width = 1100, height = 800)
par(mfrow = c(2, 1))
for (o in names(outcomes)) {
  y <- outcomes[o]
  p1 <- predict(fits[[paste0(o, "_m1")]], newdata = df)
  p2 <- predict(fits[[paste0(o, "_m2")]], newdata = df)
  plot(df$week, df[, y], type = "l", col = "black", lwd = 1.5,
       xlab = "Week", ylab = "Real $/gal", main = paste(o, ": actual vs crude-only predictions"),
       ylim = range(c(df[, y], p1, p2)))
  lines(df$week, p1, col = "red")
  lines(df$week, p2, col = "blue")
  abline(v = TEST_START, lty = 2)
  legend("topleft", c("Actual", "M1 simple", "M2 distributed lag", "Test period starts"),
         col = c("black", "red", "blue", "black"), lty = c(1, 1, 1, 2), lwd = c(1.5, 1, 1, 1))
}
par(mfrow = c(1, 1))
invisible(dev.off())

# 8c. Four diagnostic plots for M1 (gas), as in the lab
png(file.path("output", "figures", "baseline_m1_gas_diagnostics.png"), width = 900, height = 900)
par(mfrow = c(2, 2))
plot(fits$gas_m1)
par(mfrow = c(1, 1))
invisible(dev.off())

cat("\nSaved output/baseline_results.csv and figures in output/figures/\n")


# ---- 9. Summary ------------------------------------------------------------------------
# Numbers below are from the run on the current core_weekly.csv
# (common sample 1994-03-21 to 2026-10-26: 1,279 training weeks, 400 test
# weeks from 2019-01-07).
#
# Pass-through. On the training weeks, a $1/gal rise in real WTI goes with
#   about $1.07/gal at the pump for gasoline and $1.27/gal for diesel (M1).
#   The 4-lag model gives nearly the same long-run totals (1.08 and 1.29), so
#   diesel moves about 20% more than gasoline per dollar of crude.
#
# Out of sample. Crude predicts gasoline far better than diesel. M1 test RMSE
#   is $0.26/gal for gas vs $0.77/gal for diesel (test MSE 0.068 vs 0.588,
#   about 8.6 times larger), even though train R-squared is about 0.94-0.95
#   for both. Diesel's test errors are mostly bias: M1 under-predicts diesel
#   in every test year, by over $1/gal on average in 2022 and 2026, when
#   diesel margins over crude widened far beyond anything in 1994-2018.
#
# Lags and polynomials. They barely help. The 4 lags cut gas test MSE by
#   about 5% and leave diesel slightly worse (+1%). 10-fold CV picks degree 5
#   for both (the top of the grid, but the CV curve is nearly flat after
#   degree 2); the polynomial cuts test MSE by about 2% for gas and 10% for
#   diesel, which still leaves diesel's RMSE near $0.73/gal.
#
# Robustness. Brent fits slightly better than WTI for both outcomes (test MSE
#   16% lower for gas, 23% lower for diesel) but does not change the ranking:
#   crude alone tracks gasoline well and diesel poorly after 2018.

# analysis_seasonality.R
# ECON 491 Final Project: do seasonal patterns improve on crude alone?
#
# Shared data only. Compare each model on the exact M1 training and test
# weeks. Run from the project root after analysis_crude_baseline.R.

# ---- 0. Setup ------------------------------------------------------------------
source("week_helpers.R")

fuels <- c(gas = "Gasoline", diesel = "Diesel")
validation_years <- 2011:2018
block_weeks <- 26L
bootstrap_reps <- 1000L

# ---- 1. Data and seasonal predictors -------------------------------------------
core <- read_project_csv("data/core_weekly.csv")
stopifnot(!anyNA(core$week), !is.unsorted(core$week, strictly = TRUE),
          all(weekday_num(core$week) == 1L))
core$wti_real_gal <- core$wti_real / 42
core <- add_lags(core, "wti_real_gal", 1:4)
baseline_vars <- c("gas_real", "diesel_real", "wti_real_gal", paste0("wti_real_gal_l", 1:4))
df <- core[complete.cases(core[baseline_vars]), ]
train <- which(!is_test(df$week))
test <- which(is_test(df$week))
stopifnot(length(train) > 0, length(test) > 0, max(df$week[train]) < min(df$week[test]))

month <- factor(format(df$week, "%m"), levels = sprintf("%02d", 1:12))
month_day <- format(df$week, "%m-%d")
year <- as.integer(format(df$week, "%Y"))
year_start <- as.Date(sprintf("%d-01-01", year))
next_year <- as.Date(sprintf("%d-01-01", year + 1L))
phase <- 2 * pi * as.numeric(df$week - year_start) / as.numeric(next_year - year_start)

# Calendar proxies for the EPA summer retail gasoline season and the NOAA
# Atlantic hurricane season. Both are determined by the survey date alone.
base <- cbind(intercept = 1, wti = df$wti_real_gal)
months <- cbind(base, model.matrix(~ month)[, -1, drop = FALSE])
groups <- list(
  "Annual cycle" = cbind(sin(phase), cos(phase)),
  "Semiannual cycle" = cbind(sin(2 * phase), cos(2 * phase)),
  "Summer blend" = as.integer(month_day >= "06-01" & month_day <= "09-15"),
  "Hurricane season" = as.integer(month_day >= "06-01" & month_day <= "11-30")
)
group_counts <- 0:length(groups)
subset_key <- function(selected) paste(c("M1", selected), collapse = " + ")
subsets <- c(list(character()), unlist(lapply(group_counts[-1], function(size) {
  combn(names(groups), size, simplify = FALSE)
}), recursive = FALSE))
names(subsets) <- vapply(subsets, subset_key, character(1))
sizes <- lengths(subsets)
designs <- lapply(subsets, function(selected) do.call(cbind, c(list(base), unname(groups[selected]))))
stopifnot(length(designs) == 2^length(groups))

# ---- 2. Selection and scoring helpers -----------------------------------------
mse <- function(y, predicted) mean((y - predicted)^2)

fit_lm <- function(x, y, rows) {
  fit <- lm.fit(x[rows, , drop = FALSE], y[rows])
  if (fit$rank < ncol(x)) stop("Rank-deficient seasonality regression.")
  fit
}

predict_lm <- function(fit, x, rows) drop(x[rows, , drop = FALSE] %*% fit$coefficients)

# WTI stays in every candidate. Each sine/cosine pair enters as one group.
# Best subset searches all groups at a given size. Backward selection drops
# the group with the smallest increase in training RSS at each step.
fit_paths <- function(y, rows) {
  fits <- lapply(designs, fit_lm, y = y, rows = rows)
  rss <- vapply(fits, function(fit) sum(fit$residuals^2), numeric(1))
  lowest_rss <- function(candidates) candidates[which.min(rss[candidates])]
  best <- vapply(group_counts, function(k) lowest_rss(names(subsets)[sizes == k]), character(1))
  backward <- character(length(group_counts))
  backward[length(backward)] <- subset_key(names(groups))
  for (k in rev(group_counts[-1])) {
    current <- subsets[[backward[k + 1L]]]
    candidates <- vapply(current, function(group) subset_key(setdiff(current, group)), character(1))
    backward[k] <- lowest_rss(candidates)
  }
  list(fits = fits, paths = list("Backward selection" = backward, "Best subset" = best))
}

folds <- lapply(validation_years, function(validation_year) {
  rows <- list(train = train[year[train] < validation_year],
               validation = train[year[train] == validation_year])
  stopifnot(length(rows$train) > 0, length(rows$validation) > 0,
            max(df$week[rows$train]) < min(df$week[rows$validation]),
            max(df$week[rows$validation]) < TEST_START)
  rows
})

select_size <- function(y) {
  n_validation <- sum(lengths(lapply(folds, "[[", "validation")))
  fold_sse <- lapply(folds, function(fold) {
    path <- fit_paths(y, fold$train)
    vapply(path$paths, function(keys) {
      vapply(keys, function(key) {
        sum((y[fold$validation] -
               predict_lm(path$fits[[key]], designs[[key]], fold$validation))^2)
      }, numeric(1))
    }, numeric(length(group_counts)))
  })
  Reduce("+", fold_sse) / n_validation
}

# Draw overlapping calendar-contiguous blocks to keep adjacent weeks together.
# The same test indices are used for both M1 and the model being compared.
block_indices <- function(weeks, seed) {
  starts <- seq_len(length(weeks) - block_weeks + 1L)
  starts <- starts[weeks[starts + block_weeks - 1L] - weeks[starts] == 7 * (block_weeks - 1L)]
  stopifnot(length(starts) > 1L)
  set.seed(seed)
  replicate(bootstrap_reps, {
    first <- sample(starts, ceiling(length(weeks) / block_weeks), replace = TRUE)
    as.vector(outer(0:(block_weeks - 1L), first, "+"))[seq_along(weeks)]
  })
}

percentile_ci <- function(x) unname(quantile(x, c(0.025, 0.975)))

# ---- 3. Fit both fuels on the same weeks ---------------------------------------
test_draws <- block_indices(df$week[test], 491L)
train_draws <- block_indices(df$week[train], 492L)
published <- read.csv(file.path("output", "baseline_results.csv"))
published_m1 <- subset(published, model == "M1 simple (WTI)")

analyze_fuel <- function(fuel) {
  y <- df[[paste0(fuel, "_real")]]
  cv <- select_size(y)
  chosen_size <- apply(cv, 2, which.min)
  paths <- fit_paths(y, train)
  backward_key <- paths$paths[["Backward selection"]][chosen_size[["Backward selection"]]]
  subset_key_final <- paths$paths[["Best subset"]][chosen_size[["Best subset"]]]
  selected_keys <- c("Full calendar" = subset_key(names(groups)),
                     "Backward selection" = backward_key, "Best subset" = subset_key_final)
  month_fit <- fit_lm(months, y, train)
  model_fits <- c(list("M1 simple (WTI)" = paths$fits[["M1"]], "Monthly indicators" = month_fit),
                  setNames(paths$fits[selected_keys], names(selected_keys)))
  model_x <- c(list(base, months), unname(designs[selected_keys]))
  fits_train <- Map(function(fit, x) predict_lm(fit, x, train), model_fits, model_x)
  fits_test <- Map(function(fit, x) predict_lm(fit, x, test), model_fits, model_x)
  train_r2 <- vapply(fits_train, function(pred) {
    1 - mse(y[train], pred) / mean((y[train] - mean(y[train]))^2)
  }, numeric(1))
  loss <- vapply(fits_test, function(pred) (y[test] - pred)^2, numeric(length(test)))
  error <- colMeans(loss)
  baseline <- published_m1[published_m1$outcome == fuel, ]
  stopifnot(nrow(baseline) == 1L, length(train) == baseline$n_train, length(test) == baseline$n_test,
            isTRUE(all.equal(unname(error[1]), baseline$test_mse)))
  results <- data.frame(outcome = fuel, model = names(model_fits), train_r2 = unname(train_r2),
                        test_mse = unname(error), test_rmse = sqrt(unname(error)),
                        n_train = length(train), n_test = length(test), baseline_mse = unname(error[1]),
                        improvement = unname(1 - error / error[1]))

  resampled_mse <- apply(loss, 2, function(squared_errors) {
    colMeans(matrix(squared_errors[test_draws], nrow = length(test)))
  })
  ci <- t(apply(1 - resampled_mse / resampled_mse[, 1], 2, percentile_ci))
  groups_used <- c("(none)", "Month factor", unname(selected_keys))
  detail <- data.frame(results, rmse_over_mean_price = results$test_rmse / mean(y[test]),
                       improvement_lo95 = ci[, 1], improvement_hi95 = ci[, 2],
                       terms = sub("^M1 \\+ ", "", groups_used), row.names = NULL)
  validation <- do.call(rbind, lapply(colnames(cv), function(method) {
    data.frame(outcome = fuel, method = method, n_groups = group_counts,
               validation_mse = cv[, method], selected = seq_along(group_counts) == chosen_size[[method]],
               final_formula = paths$paths[[method]], row.names = NULL)
  }))

  centered_month_effect <- function(fit) {
    shift <- c(0, unname(fit$coefficients[-(1:2)]))
    shift - mean(shift)
  }
  month_draws <- apply(train_draws, 2, function(rows) {
    centered_month_effect(fit_lm(months, y, train[rows]))
  })
  month_ci <- t(apply(month_draws, 1, percentile_ci))
  effects <- data.frame(outcome = fuel, month = 1:12, effect = centered_month_effect(month_fit),
                        lower = month_ci[, 1], upper = month_ci[, 2])
  list(results = results, detail = detail, validation = validation, month_effects = effects)
}

analyses <- lapply(names(fuels), analyze_fuel)
table_names <- c("results", "detail", "validation", "month_effects")
output_tables <- setNames(lapply(table_names, function(name) {
  do.call(rbind, lapply(analyses, "[[", name))
}), table_names)
for (name in names(output_tables)) {
  write.csv(output_tables[[name]], file.path("output", paste0("seasonality_", name, ".csv")),
            row.names = FALSE)
}

# ---- 4. Monthly effects figure -------------------------------------------------
dir.create(file.path("output", "figures"), recursive = TRUE, showWarnings = FALSE)
png(file.path("output", "figures", "seasonality_month_effects.png"),
    width = 9.4, height = 4.2, units = "in", res = 200, type = "cairo", bg = "white")
par(mfrow = c(1, 2), mar = c(4.2, 4.6, 2.5, 1), mgp = c(2.6, 0.7, 0), las = 1, bty = "l")
effects <- output_tables$month_effects
limits <- range(0, effects$lower, effects$upper)
for (fuel in names(fuels)) {
  d <- effects[effects$outcome == fuel, ]
  plot(d$month, d$effect, type = "n", xaxt = "n", ylim = limits,
       xlab = "Survey month", ylab = "Effect (2025 dollars per gallon)", main = fuels[[fuel]])
  axis(1, at = 1:12, labels = month.abb, cex.axis = 0.75, gap.axis = 0.05, tck = -0.015)
  abline(h = axTicks(2), col = "#E2E8EE")
  abline(h = 0, lty = 2, col = "#596574")
  segments(d$month, d$lower, d$month, d$upper, col = "#6C9BAB", lwd = 1.8)
  lines(d$month, d$effect, type = "b", col = "#17677C", pch = 16, lwd = 1.6)
}
invisible(dev.off())

cat("Training weeks:", length(train), " Test weeks:", length(test), "\n")
print(output_tables$detail[, c("outcome", "model", "test_rmse", "improvement",
                              "improvement_lo95", "improvement_hi95")],
      digits = 4, row.names = FALSE)

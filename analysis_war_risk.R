
# analysis_war_risk.R
# ECON 491 Final Project: War and Risk
#
# Question: Does geopolitical and financial risk improve
# predictions of retail gasoline and diesel prices, and
# does risk change crude oil price pass-through?


# ---- 0. Setup --------------------------------------------------

library(leaps)

source("week_helpers.R")

dir.create(file.path("output", "figures"),
           recursive = TRUE, showWarnings = FALSE)


# ---- 1. Data ---------------------------------------------------

# Load the shared core dataset and merge our risk variables.
core <- read_project_csv("data/core_weekly.csv")
df <- merge_core(core, "data/side_war_risk.csv")

# Convert real WTI prices from dollars per barrel to dollars
# per gallon, consistent with the baseline model.
df$wti_real_gal <- df$wti_real / 42


# ---- 2. Prepare modeling sample -------------------------------

# Load the original monthly geopolitical risk data.
gpr_monthly <- read.csv("data/raw/gpr_monthly.csv",
                        stringsAsFactors = FALSE,
                        fileEncoding = "UTF-8-BOM")

gpr_monthly <- gpr_monthly[, c("month", "GPR", "GPRT", "GPRA")]
names(gpr_monthly) <- c("date", "gpr", "gprt", "gpra")
gpr_monthly$date <- as.Date(gpr_monthly$date, format = "%m/%d/%Y")

# Match each week to the previous month's GPR values
# to reduce look-ahead bias.
gpr_lagged <- monthly_to_week(
  gpr_monthly,
  c("gpr", "gprt", "gpra"),
  df$week,
  lag_months = 1L
)

# Add lagged monthly predictors to the modeling dataset.
df$gpr_lag1m <- gpr_lagged$gpr
df$gprt_lag1m <- gpr_lagged$gprt
df$gpra_lag1m <- gpr_lagged$gpra


# ---- 3. Common sample and train/test split ---------------------

# Create four weekly WTI lags to match baseline sample requirements.
df <- add_lags(df, "wti_real_gal", 1:4)
lag_vars <- paste0("wti_real_gal_l", 1:4)

# Define risk predictors and candidate model predictors.
risk_vars <- c("vix", "gpr_lag1m", "gprt_lag1m",
               "gpra_lag1m", "gprd")

subset_vars <- c("wti_real_gal", risk_vars)

# Keep weeks with complete outcome, crude oil,
# lagged crude oil, and risk data.
keep <- complete.cases(df[, c("gas_real",
                              "diesel_real",
                              "wti_real_gal",
                              lag_vars,
                              risk_vars)])

df <- df[keep, ]

# Use the shared chronological train/test split.
train <- !is_test(df$week)
test <- is_test(df$week)

train_df <- df[train, ]
test_df <- df[test, ]

# Verify chronological ordering.
stopifnot(!is.unsorted(df$week))


# ---- 4. Model evaluation helpers ------------------------------

# Calculate MSE using predictions on held-out testing weeks.
test_mse <- function(fit, data, y, test_rows) {
  yhat <- predict(fit, newdata = data[test_rows, ])
  mean((data[test_rows, y] - yhat)^2)
}

# Establish five expanding-window cross-validation folds.
K <- 5
n_train <- nrow(train_df)

# Use the first half of the training data as the
# initial estimation window.
initial_train <- floor(n_train / 2)

# Divide remaining observations into consecutive validation periods.
fold_bounds <- floor(seq(initial_train,
                         n_train,
                         length.out = K + 1))


# ---- 5. Crude-only baseline -----------------------------------

# Refit M1 on the exact training sample used by the risk models.
gas_m1 <- lm(gas_real ~ wti_real_gal,
             data = df, subset = train)

diesel_m1 <- lm(diesel_real ~ wti_real_gal,
                data = df, subset = train)

gas_m1_mse <- test_mse(gas_m1, df, "gas_real", test)
diesel_m1_mse <- test_mse(diesel_m1, df, "diesel_real", test)


# ---- 6. R1: Linear regression with risk predictors ------------

# Expand the baseline model by adding financial uncertainty
# and geopolitical risk measures.

# Gasoline model.
gas_r1 <- lm(gas_real ~ wti_real_gal + vix +
               gpr_lag1m + gprt_lag1m +
               gpra_lag1m + gprd,
             data = df, subset = train)

summary(gas_r1)
gas_r1_mse <- test_mse(gas_r1, df, "gas_real", test)
gas_r1_mse

# Diesel model.
diesel_r1 <- lm(diesel_real ~ wti_real_gal + vix +
                  gpr_lag1m + gprt_lag1m +
                  gpra_lag1m + gprd,
                data = df, subset = train)

summary(diesel_r1)
diesel_r1_mse <- test_mse(diesel_r1, df, "diesel_real", test)
diesel_r1_mse


# ---- 7. R2: Linear regression with risk interactions ----------

# Allow crude oil pass-through to vary with each risk measure.

# Gasoline model.
gas_r2 <- lm(gas_real ~ wti_real_gal *
               (vix + gpr_lag1m + gprt_lag1m +
                  gpra_lag1m + gprd),
             data = df, subset = train)

summary(gas_r2)
gas_r2_mse <- test_mse(gas_r2, df, "gas_real", test)
gas_r2_mse

# Diesel model.
diesel_r2 <- lm(diesel_real ~ wti_real_gal *
                  (vix + gpr_lag1m + gprt_lag1m +
                     gpra_lag1m + gprd),
                data = df, subset = train)

summary(diesel_r2)
diesel_r2_mse <- test_mse(diesel_r2, df, "diesel_real", test)
diesel_r2_mse

# Test whether the five interaction terms are jointly significant.
# Compare the additive model (R1) against the interaction model (R2).
anova(gas_r1, gas_r2)
anova(diesel_r1, diesel_r2)


# ---- 8. R3: Best subset selection -----------------------------

# Perform exhaustive subset selection with WTI required.
best_subset <- function(y, data) {
  regsubsets(
    reformulate(subset_vars, response = y),
    data = data,
    nvmax = length(subset_vars),
    force.in = 1,
    method = "exhaustive"
  )
}

# Identify preferred model sizes by BIC and adjusted R-squared.
# These criteria compare subsets returned by regsubsets,
# which exclude the WTI-only model in our forced-WTI setup.
best_sizes <- function(s) {
  sizes <- as.integer(rownames(s$which))
  
  c(BIC = sizes[which.min(s$bic)],
    Adj_R2 = sizes[which.max(s$adjr2)])
}

# Extract selected predictors for a given model size.
selected_vars <- function(s, size) {
  
  # Handle the crude-only model separately.
  if (size == 1) {
    return("wti_real_gal")
  }
  
  selected <- s$which
  vars <- colnames(selected)[
    selected[as.character(size), ]
  ]
  
  setdiff(vars, "(Intercept)")
}


# ---- Best subset selection on training data -------------------

# Gasoline best subset selection.
gas_subset <- best_subset("gas_real", train_df)
gas_subset_summary <- summary(gas_subset)

gas_subset_summary$which
gas_subset_summary$adjr2
gas_subset_summary$bic

# Diesel best subset selection.
diesel_subset <- best_subset("diesel_real", train_df)
diesel_subset_summary <- summary(diesel_subset)

diesel_subset_summary$which
diesel_subset_summary$adjr2
diesel_subset_summary$bic

# Compare model sizes under each selection criterion.
gas_best_sizes <- best_sizes(gas_subset_summary)
diesel_best_sizes <- best_sizes(diesel_subset_summary)

gas_best_sizes
diesel_best_sizes


# ---- Chronological cross-validation ---------------------------

# Evaluate each model size using expanding-window validation.
subset_cv <- function(y) {
  
  p <- length(subset_vars)
  cv_mse <- matrix(NA, nrow = K, ncol = p)
  
  for (k in 1:K) {
    
    # Separate estimation and validation observations.
    fold_train <- train_df[1:fold_bounds[k], ]
    
    fold_valid <- train_df[
      (fold_bounds[k] + 1):fold_bounds[k + 1], ]
    
    # Perform subset selection within the estimation window.
    subset_fit <- best_subset(y, fold_train)
    subset_summary <- summary(subset_fit)
    
    # Evaluate every model size, including WTI only.
    for (j in 1:p) {
      
      # Extract predictors and fit the selected model.
      vars <- selected_vars(subset_summary, j)
      
      fit <- lm(reformulate(vars, response = y),
                data = fold_train)
      
      # Calculate validation MSE.
      yhat <- predict(fit, newdata = fold_valid)
      cv_mse[k, j] <- mean((fold_valid[[y]] - yhat)^2)
    }
  }
  
  return(colMeans(cv_mse))
}

# Gasoline cross-validation.
gas_subset_cv <- subset_cv("gas_real")
gas_subset_cv

# Diesel cross-validation.
diesel_subset_cv <- subset_cv("diesel_real")
diesel_subset_cv

# Select model sizes that minimize validation MSE.
gas_best_cv <- which.min(gas_subset_cv)
diesel_best_cv <- which.min(diesel_subset_cv)

gas_best_cv
diesel_best_cv

# Extract predictors for the CV-selected models.
gas_r3_vars <- selected_vars(gas_subset_summary, gas_best_cv)
diesel_r3_vars <- selected_vars(diesel_subset_summary, diesel_best_cv)

gas_r3_vars
diesel_r3_vars


# ---- Fit and evaluate final R3 models -------------------------

# Gasoline best subset model.
gas_r3 <- lm(
  reformulate(gas_r3_vars, response = "gas_real"),
  data = df, subset = train
)

summary(gas_r3)
gas_r3_mse <- test_mse(gas_r3, df, "gas_real", test)
gas_r3_mse

# Diesel best subset model.
diesel_r3 <- lm(
  reformulate(diesel_r3_vars, response = "diesel_real"),
  data = df, subset = train
)

summary(diesel_r3)
diesel_r3_mse <- test_mse(diesel_r3, df, "diesel_real", test)
diesel_r3_mse


# ---- 9. Model comparison -------------------------------------

# Construct a results row in the shared project format.
model_result <- function(outcome, model, fit, mse, baseline_mse) {
  
  data.frame(
    outcome = outcome,
    model = model,
    train_r2 = summary(fit)$r.squared,
    test_mse = mse,
    test_rmse = sqrt(mse),
    n_train = sum(train),
    n_test = sum(test),
    baseline_mse = baseline_mse,
    improvement = 1 - mse / baseline_mse
  )
}

# Combine gasoline and diesel model results.
results <- rbind(
  
  # Gasoline
  model_result("gas", "R1 additive risk",
               gas_r1, gas_r1_mse, gas_m1_mse),
  
  model_result("gas", "R2 risk interactions",
               gas_r2, gas_r2_mse, gas_m1_mse),
  
  model_result("gas", "R3 best subset",
               gas_r3, gas_r3_mse, gas_m1_mse),
  
  # Diesel
  model_result("diesel", "R1 additive risk",
               diesel_r1, diesel_r1_mse, diesel_m1_mse),
  
  model_result("diesel", "R2 risk interactions",
               diesel_r2, diesel_r2_mse, diesel_m1_mse),
  
  model_result("diesel", "R3 best subset",
               diesel_r3, diesel_r3_mse, diesel_m1_mse)
)

print(results, digits = 6)

# Save results for the final report.
write.csv(results, "output/war_risk_results.csv", row.names = FALSE)

# ---- 10. Normalized RMSE -------------------------------------

# Mean real retail prices during the test period.
gas_test_mean <- mean(test_df$gas_real)
diesel_test_mean <- mean(test_df$diesel_real)

# Normalize RMSE by mean test-period retail prices.
normalized_results <- results[, c("outcome", "model")]

normalized_results$normalized_rmse <- results$test_rmse /
  ifelse(results$outcome == "gas",
         gas_test_mean,
         diesel_test_mean)

print(normalized_results)

write.csv(normalized_results, "output/war_risk_normalized.csv", row.names = FALSE)

# ---- 11. Figures ---------------------------------------------

# Arrange improvements by outcome and model.
improvement_matrix <- rbind(
  Gasoline = results$improvement[results$outcome == "gas"],
  Diesel = results$improvement[results$outcome == "diesel"]
) * 100

colnames(improvement_matrix) <- c(
  "R1: Additive risk",
  "R2: Interactions",
  "R3: Best subset"
)

# Save grouped bar chart.
png("output/figures/war_risk_improvement.png",
    width = 1800, height = 1000, res = 200)

par(mar = c(5, 5, 3, 2))

bar_positions <- barplot(
  improvement_matrix,
  beside = TRUE,
  col = c("#4477AA", "#228833"),
  border = NA,
  ylim = range(c(improvement_matrix, 0)) + c(-5, 5),
  ylab = "MSE improvement over M1 (%)",
  main = "Predictive improvement from risk variables",
  cex.names = 0.85
)

abline(h = 0, lty = 2, col = "gray40")

legend(
  "bottomright",
  legend = rownames(improvement_matrix),
  fill = c("#4477AA", "#228833"),
  bty = "n"
)

text(
  x = bar_positions,
  y = improvement_matrix +
    ifelse(improvement_matrix >= 0, 1, -1),
  labels = sprintf("%.1f%%", improvement_matrix),
  cex = 0.8
)

dev.off()
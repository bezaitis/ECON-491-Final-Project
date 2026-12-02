# analysis_passthrough.R
# ECON 491 Final Project: crude pass-through dynamics ("rockets and feathers")
#
# Question: Does the TIMING and DIRECTION of crude oil moves predict retail
# gasoline and diesel prices better than the crude level alone?
#   1. Do longer crude lags fix the crude-only baseline?          (levels block)
#   2. How fast do pump prices pass crude moves through, and do they rise
#      faster than they fall ("rockets and feathers")?             (dynamic block)
#   3. Do the course's machine-learning methods find anything the linear
#      pass-through model misses?                                  (ML block)
#
# Predictors added to the baseline. All are built from the core, so this
# question has no side file:
#   - crude (WTI, real $/gal) lagged 1-12 weeks                    levels block
#   - this week's crude change and 12 lags, split into rises and falls
#   - the pump price's own changes over the previous 4 weeks
#   - the error-correction gap: how far last week's pump price sat from the
#     baseline M1 line, y[t-1] - (a + b * crude[t-1]), with a and b fit on the
#     training weeks only
#
# HOW THE DYNAMIC MODELS ARE SCORED. They predict this week's CHANGE in the
# pump price and add it to last week's price. Last Monday's pump price is known
# on this Monday, so nothing looks ahead, but this is a different information
# set from the crude-only baseline. Even a random walk (this week = last week)
# beats the baseline by a wide margin. So every dynamic model is also compared
# with the random walk (D0): beating D0 is what shows that crude adds
# information.
#
# Methods follow the course labs. Forward stepwise selection, principal
# components regression and boosting are coded by hand (lm.fit, prcomp, rpart),
# so the script needs no packages beyond boot, glmnet, tree, randomForest and
# rpart. The SVM section runs only if e1071 is installed.
#
# Tuning respects time order. CV uses 10 contiguous blocks of training weeks
# (not random folds). Boosting and SVM use the last 20% of training weeks as a
# validation set. The test weeks (from TEST_START) are used only for scoring.
#
# Run top to bottom in a fresh R session with the project folder as the
# working directory (open ECON491_gas.Rproj first). Runtime is about 2-4 minutes.


# ---- 0. Setup ------------------------------------------------------------------

library(boot)          # tsboot(): block bootstrap (Lect10 lab uses boot)
library(glmnet)        # ridge and lasso
library(tree)          # regression trees
library(randomForest)  # bagging and random forests
library(rpart)         # small trees for hand-coded boosting
source("week_helpers.R")

dir.create(file.path("output", "figures"), recursive = TRUE, showWarnings = FALSE)
have_svm <- requireNamespace("e1071", quietly = TRUE)

K      <- 12    # weeks of crude lags
J      <- 4     # weeks of the pump price's own lagged changes
H      <- 26    # horizon (weeks) for the pass-through curves
R_BOOT <- 999   # bootstrap replications
BLOCK  <- 26    # bootstrap block length in weeks (half a year)
set.seed(491)   # every bootstrap and forest below is reproducible


# ---- 1. Data -------------------------------------------------------------------

core <- read_project_csv("data/core_weekly.csv")
core$wti_real_gal <- core$wti_real / 42          # real crude, $/gal (repo convention)

# The baseline's sample, taken before any filling, so we can score on exactly
# the same weeks.
core <- add_lags(core, "wti_real_gal", 1:4)
base_keep <- complete.cases(core[, c("gas_real", "diesel_real", "wti_real_gal",
                                     paste0("wti_real_gal_l", 1:4))])

# October 2025 CPI was never published (federal shutdown), so the core's real
# prices are NA for the 4 October 2025 weeks. Our lags reach up to 13 weeks
# back, so without a fix 8 more test weeks would drop out. Following the merge
# guidelines (fill in the model's script, say so), we fill the deflator for
# those weeks by log-linear interpolation between September and November 2025
# and rebuild the real prices there. The filled weeks are used ONLY as lagged
# inputs: they are never a training or test target (base_keep excludes them).
has_def <- !is.na(core$deflator)
fill_wk <- !has_def & core$week < max(core$week[has_def])   # interior gaps only
core$deflator[fill_wk] <- exp(approx(as.numeric(core$week[has_def]), log(core$deflator[has_def]),
                                     xout = as.numeric(core$week[fill_wk]))$y)
for (v in c("gas", "diesel", "wti", "brent")) {
  core[fill_wk, paste0(v, "_real")] <- core[fill_wk, paste0(v, "_nom")] / core$deflator[fill_wk]
}
core$wti_real_gal <- core$wti_real / 42
cat("Deflator filled (lag inputs only) for:", format(core$week[fill_wk]), "\n")

# Lags and changes are matched on dates, built before subsetting so early
# weeks can draw on weeks before the sample starts.
core <- add_lags(core, "wti_real_gal", 1:K)
core <- add_changes(core, "wti_real_gal")        # _d1, _up (rises), _dn (falls)
for (v in c("wti_real_gal_d1", "wti_real_gal_up", "wti_real_gal_dn")) {
  core <- add_lags(core, v, 1:K)
}

outcomes <- c(gas = "gas_real", diesel = "diesel_real")
for (y in outcomes) {
  core <- add_lags(core, y, 1)                   # last week's pump price
  core <- add_changes(core, y)                   # this week's change (the target)
  core <- add_lags(core, paste0(y, "_d1"), 1:J)  # the previous J weekly changes
}

lev_vars <- c("wti_real_gal",    paste0("wti_real_gal_l",    1:K))
sym_vars <- c("wti_real_gal_d1", paste0("wti_real_gal_d1_l", 1:K))
up_vars  <- c("wti_real_gal_up", paste0("wti_real_gal_up_l", 1:K))
dn_vars  <- c("wti_real_gal_dn", paste0("wti_real_gal_dn_l", 1:K))
own_vars <- function(y) c(paste0(y, "_l1"), paste0(y, "_d1"), paste0(y, "_d1_l", 1:J))

# Common sample: every variable for BOTH outcomes observed, so gas and diesel
# are compared on identical weeks (as in the baseline).
need <- c(outcomes, lev_vars, sym_vars, up_vars, dn_vars, unlist(lapply(outcomes, own_vars)))
df <- core[complete.cases(core[, need]) & base_keep, ]
train <- !is_test(df$week)
test  <-  is_test(df$week)

# The test weeks must be exactly the baseline's test weeks.
stopifnot(identical(df$week[test], core$week[base_keep & is_test(core$week)]))

cat("Sample:", format(min(df$week)), "to", format(max(df$week)),
    "| train weeks:", sum(train), "| test weeks:", sum(test),
    "| test starts:", format(TEST_START), "\n")

n_tr   <- sum(train)
foldid <- cut(seq_len(n_tr), breaks = 10, labels = FALSE)  # 10 contiguous blocks
val    <- seq_len(n_tr) > floor(0.8 * n_tr)                # last 20% of training weeks


# ---- 2. Helpers -------------------------------------------------------------------

mse <- function(e) mean(e^2)

# 90% block-bootstrap interval for 1 - MSE(model) / MSE(reference) on the test
# weeks. Blocks of 26 weeks keep the autocorrelation in the errors.
imp_ci <- function(e_mod, e_ref) {
  if (isTRUE(all.equal(e_mod, e_ref))) return(c(0, 0))
  st <- function(m) 1 - mean(m[, 1]) / mean(m[, 2])
  bt <- tsboot(cbind(e_mod^2, e_ref^2), st, R = R_BOOT, l = BLOCK, sim = "fixed")
  unname(quantile(bt$t, c(0.05, 0.95)))
}

results <- data.frame()   # standard format for build_final.R
detail  <- data.frame()   # extra columns: CIs, comparison with the random walk
preds   <- list(gas = list(), diesel = list())  # test-week level predictions by model
E_BASE  <- list()         # baseline M1 test errors, by outcome
E_RW    <- list()         # random-walk test errors, by outcome

# Scores one model. yhat_tr / yhat_te are LEVEL predictions ($/gal).
add_model <- function(o, label, block, yhat_tr, yhat_te, note = "") {
  y   <- outcomes[[o]]
  ytr <- df[train, y];  yte <- df[test, y]
  l1tr <- df[train, paste0(y, "_l1")]
  e_te <- yte - yhat_te
  dy_tr <- ytr - l1tr; dyhat_tr <- yhat_tr - l1tr
  ci_b  <- imp_ci(e_te, E_BASE[[o]])
  ci_rw <- imp_ci(e_te, E_RW[[o]])
  base_mse <- mse(E_BASE[[o]])
  results <<- rbind(results, data.frame(
    outcome = o, model = label,
    train_r2 = 1 - sum((ytr - yhat_tr)^2) / sum((ytr - mean(ytr))^2),
    test_mse = mse(e_te), test_rmse = sqrt(mse(e_te)),
    n_train = sum(train), n_test = sum(test),
    baseline_mse = base_mse, improvement = 1 - mse(e_te) / base_mse))
  detail <<- rbind(detail, data.frame(
    outcome = o, model = label, block = block,
    train_change_r2 = if (block == "levels") NA else   # R-squared of weekly changes
      1 - sum((dy_tr - dyhat_tr)^2) / sum((dy_tr - mean(dy_tr))^2),
    test_rmse = sqrt(mse(e_te)),
    rmse_over_mean_price = sqrt(mse(e_te)) / mean(yte),
    improvement = 1 - mse(e_te) / base_mse,
    improvement_lo90 = ci_b[1], improvement_hi90 = ci_b[2],
    improvement_vs_rw = 1 - mse(e_te) / mse(E_RW[[o]]),
    vs_rw_lo90 = ci_rw[1], vs_rw_hi90 = ci_rw[2],
    note = note))
  preds[[o]][[label]] <<- yhat_te
}

# Cumulative pump-price change per $1/gal permanent crude move, weeks 0..H,
# implied by the asymmetric ECM's coefficients (s = +1 rise, s = -1 fall).
# Built from deviations, so the intercept (drift) drops out.
irf_ecm <- function(cf, b_lr, s) {
  up <- cf[up_vars]; dn <- cf[dn_vars]
  ar <- cf[paste0("own_d1_l", 1:J)]; th <- cf[["gap_l1"]]
  dc <- c(s, rep(0, H))                  # crude moves by s in week 0, then stays
  dY <- numeric(H + 1); Y <- 0; C <- 0; path <- numeric(H + 1)
  for (t in 0:H) {
    eff <- 0
    for (k in 0:min(t, K)) {
      d <- dc[t - k + 1]
      if (d > 0) eff <- eff + up[[k + 1]] * d else if (d < 0) eff <- eff + dn[[k + 1]] * d
    }
    arp <- 0
    for (j in seq_len(min(t, J))) arp <- arp + ar[[j]] * dY[t - j + 1]
    dY[t + 1] <- eff + arp + th * (Y - b_lr * C)   # gap uses last week's Y and C
    Y <- Y + dY[t + 1]; C <- C + dc[t + 1]
    path[t + 1] <- Y / s
  }
  path
}

# Forward stepwise selection path (best subset over 31 candidates would mean
# 2^31, about 2 billion, models). Returns the chosen variables at each size.
fwd_path <- function(X, y) {
  X <- as.matrix(X); sel <- integer(0); rest <- seq_len(ncol(X)); path <- list()
  for (k in seq_len(ncol(X))) {
    rss <- vapply(rest, function(j)
      sum(lm.fit(cbind(1, X[, c(sel, j), drop = FALSE]), y)$residuals^2), 0)
    j <- rest[which.min(rss)]; sel <- c(sel, j); rest <- setdiff(rest, j)
    path[[k]] <- colnames(X)[sel]
  }
  path
}
ols_pred <- function(Xfit, yfit, Xnew, vars) {
  b <- lm.fit(cbind(1, as.matrix(Xfit[, vars, drop = FALSE])), yfit)$coefficients
  b[is.na(b)] <- 0
  drop(cbind(1, as.matrix(Xnew[, vars, drop = FALSE])) %*% b)
}

# Principal components regression on the first M components (scaled inputs).
pcr_pred <- function(Xfit, yfit, Xnew, M) {
  pc <- prcomp(Xfit, center = TRUE, scale. = TRUE)
  b  <- lm.fit(cbind(1, pc$x[, 1:M, drop = FALSE]), yfit)$coefficients
  list(fit  = drop(cbind(1, pc$x[, 1:M, drop = FALSE]) %*% b),
       pred = drop(cbind(1, predict(pc, Xnew)[, 1:M, drop = FALSE]) %*% b))
}

# Boosted regression trees (ISLR Algorithm 8.2): start at the mean, then add B
# small trees, each fit to the current residuals and shrunk by lambda. Tracks
# MSE on yval after every tree so B can be chosen on held-out weeks.
boost_run <- function(X, y, B, lambda = 0.01, depth = 2, Xnew = NULL, ynew = NULL) {
  dat  <- data.frame(X); f0 <- mean(y); r <- y - f0
  fnew <- if (!is.null(Xnew)) rep(f0, nrow(Xnew))
  path <- rep(NA_real_, B)
  ctrl <- rpart.control(maxdepth = depth, cp = 0, minsplit = 20, minbucket = 7,
                        xval = 0, maxcompete = 0, maxsurrogate = 0)
  Xnew <- if (!is.null(Xnew)) data.frame(Xnew)
  for (b in seq_len(B)) {
    dat$r_ <- r
    tb <- rpart(r_ ~ ., data = dat, control = ctrl)
    r  <- r - lambda * predict(tb, dat)
    if (!is.null(Xnew)) {
      fnew <- fnew + lambda * predict(tb, Xnew)
      if (!is.null(ynew)) path[b] <- mean((ynew - fnew)^2)
    }
  }
  list(fit = y - r, pred = fnew, path = path)
}

irf_store <- list(); lasso_store <- list(); rf_store <- list(); ecm_store <- list()


# ---- 3. Models, one outcome at a time ------------------------------------------------

for (o in names(outcomes)) {
  y   <- outcomes[[o]]
  yl1 <- paste0(y, "_l1")
  dy  <- df[[paste0(y, "_d1")]]; dy_tr <- dy[train]; dy_te <- dy[test]
  l1_tr <- df[train, yl1]; l1_te <- df[test, yl1]
  cat("\n==================", toupper(o), "==================\n")

  # -- Baseline M1 refit on this sample, and the random walk ----------------------
  m1 <- lm(as.formula(paste(y, "~ wti_real_gal")), data = df, subset = train)
  E_BASE[[o]] <- df[test, y] - predict(m1, df[test, ])
  E_RW[[o]]   <- df[test, y] - l1_te
  add_model(o, "PT P0: M1 refit on this sample", "levels",
            predict(m1, df[train, ]), predict(m1, df[test, ]))

  # -- Levels block: 12 weeks of crude lags, crude only --------------------------------
  p1 <- lm(as.formula(paste(y, "~", paste(lev_vars, collapse = " + "))),
           data = df, subset = train)
  add_model(o, "PT P1: crude levels, 12 lags", "levels",
            predict(p1, df[train, ]), predict(p1, df[test, ]),
            note = sprintf("long-run sum of crude coefs %.3f", sum(coef(p1)[-1])))

  # -- Dynamic block: predict this week's change, add to last week's price -----------
  b_lr <- unname(coef(m1)[2])
  gap  <- df[[yl1]] - (coef(m1)[1] + b_lr * df$wti_real_gal_l1)  # last week's distance from M1
  own  <- df[, paste0(y, "_d1_l", 1:J)]; names(own) <- paste0("own_d1_l", 1:J)

  X_sym  <- df[, sym_vars]
  X_asym <- df[, c(up_vars, dn_vars)]
  X_all  <- data.frame(X_asym, own, gap_l1 = gap)   # the full pass-through predictor set
  p      <- ncol(X_all)

  ols_dyn <- function(X) {
    d <- data.frame(dy = dy, X)
    f <- lm(dy ~ ., data = d, subset = train)
    list(fit = f, tr = predict(f, d[train, ]), te = predict(f, d[test, ]))
  }
  dyn_add <- function(label, dh_tr, dh_te, note = "")
    add_model(o, label, "dynamic", l1_tr + dh_tr, l1_te + dh_te, note)

  dyn_add("PT D0: random walk (last week's price)", 0 * dy_tr, 0 * dy_te)
  d1  <- ols_dyn(X_sym)
  dyn_add("PT D1: crude changes, 12 lags", d1$tr, d1$te)
  d2  <- ols_dyn(X_asym)
  dyn_add("PT D2: rises and falls split, 12 lags", d2$tr, d2$te)
  d3  <- ols_dyn(data.frame(X_asym, own))
  dyn_add("PT D3: D2 + 4 own-price lags", d3$tr, d3$te)
  d4s <- ols_dyn(data.frame(X_sym, own, gap_l1 = gap))
  dyn_add("PT D4s: symmetric ECM", d4s$tr, d4s$te)
  d4  <- ols_dyn(X_all)
  cf  <- coef(d4$fit)
  dyn_add("PT D4: asymmetric ECM (rockets and feathers)", d4$tr, d4$te,
          note = sprintf("gap coef %.3f per week", cf[["gap_l1"]]))
  ecm_store[[o]] <- list(fit = d4$fit, b_lr = b_lr)

  cat("\nD4 asymmetric ECM, training weeks (see NOTE ON INFERENCE in the baseline;\n",
      "the bootstrap below is the inference we rely on):\n")
  cat(sprintf("  same-week pass-through of a rise %.3f, of a fall %.3f ($ pump per $1/gal crude)\n",
              cf[[up_vars[1]]], cf[[dn_vars[1]]]))
  cat(sprintf("  sum over weeks 0-12: rises %.3f, falls %.3f\n",
              sum(cf[up_vars]), sum(cf[dn_vars])))
  cat(sprintf("  error correction: %.1f%% of last week's gap from the M1 line closes each week\n",
              -100 * cf[["gap_l1"]]))

  # -- Bootstrap: pass-through curves for rises vs falls ----------------------------
  irf_up <- irf_ecm(cf, b_lr, +1); irf_dn <- irf_ecm(cf, b_lr, -1)
  bmat <- as.matrix(data.frame(dy = dy_tr, X_all[train, ]))
  st <- function(m) {
    c_ <- coef(lm(dy ~ ., data = as.data.frame(m)))
    c(irf_ecm(c_, b_lr, +1), irf_ecm(c_, b_lr, -1))
  }
  set.seed(491)
  bt <- tsboot(bmat, st, R = R_BOOT, l = BLOCK, sim = "fixed")
  b_up <- bt$t[, 1:(H + 1)]; b_dn <- bt$t[, (H + 2):(2 * H + 2)]
  q_up <- apply(b_up, 2, quantile, c(0.05, 0.95))
  q_dn <- apply(b_dn, 2, quantile, c(0.05, 0.95))
  q_df <- apply(b_up - b_dn, 2, quantile, c(0.05, 0.95))
  irf_store[[o]] <- list(up = irf_up, dn = irf_dn, q_up = q_up, q_dn = q_dn, b = b_lr)

  half <- function(path) { h <- which(path >= 0.5 * b_lr)[1] - 1; if (is.na(h)) NA else h }
  cat(sprintf("\nPass-through of a $1/gal crude move (long-run M1 slope %.3f), 90%% block-bootstrap CIs:\n", b_lr))
  for (h in c(0, 1, 2, 4, 8, 13, 26)) {
    cat(sprintf("  week %2d: rise %.3f [%.3f, %.3f]  fall %.3f [%.3f, %.3f]  rise - fall %+.3f [%+.3f, %+.3f]\n",
                h, irf_up[h + 1], q_up[1, h + 1], q_up[2, h + 1],
                irf_dn[h + 1], q_dn[1, h + 1], q_dn[2, h + 1],
                irf_up[h + 1] - irf_dn[h + 1], q_df[1, h + 1], q_df[2, h + 1]))
  }
  cat(sprintf("  weeks to reach half the long-run pass-through: rise %s, fall %s\n",
              half(irf_up), half(irf_dn)))

  # -- ML block: all methods use the same 31 predictors (X_all) -------------------------
  Xtr <- X_all[train, ]; Xte <- X_all[test, ]
  xm_tr <- as.matrix(Xtr); xm_te <- as.matrix(Xte)

  # D5 forward stepwise, model size chosen by blocked 10-fold CV
  cv_fwd <- matrix(NA, 10, p)
  for (f in 1:10) {
    i_f <- foldid != f
    path <- fwd_path(Xtr[i_f, ], dy_tr[i_f])
    for (k in 1:p) {
      cv_fwd[f, k] <- mse(dy_tr[!i_f] - ols_pred(Xtr[i_f, ], dy_tr[i_f], Xtr[!i_f, ], path[[k]]))
    }
  }
  k_best <- which.min(colMeans(cv_fwd))
  vars_k <- fwd_path(Xtr, dy_tr)[[k_best]]
  dyn_add("PT D5: forward stepwise", ols_pred(Xtr, dy_tr, Xtr, vars_k),
          ols_pred(Xtr, dy_tr, Xte, vars_k),
          note = sprintf("%d of %d predictors: %s", k_best, p, paste(vars_k, collapse = " ")))

  # D6 ridge and D7 lasso, lambda by blocked 10-fold CV
  cv_r <- cv.glmnet(xm_tr, dy_tr, alpha = 0, foldid = foldid)
  dyn_add("PT D6: ridge", drop(predict(cv_r, xm_tr, s = "lambda.min")),
          drop(predict(cv_r, xm_te, s = "lambda.min")),
          note = sprintf("lambda %.5f", cv_r$lambda.min))
  cv_l <- cv.glmnet(xm_tr, dy_tr, alpha = 1, foldid = foldid)
  lc   <- as.matrix(coef(cv_l, s = "lambda.min"))[-1, 1]
  lasso_store[[o]] <- lc
  dyn_add("PT D7: lasso", drop(predict(cv_l, xm_tr, s = "lambda.min")),
          drop(predict(cv_l, xm_te, s = "lambda.min")),
          note = sprintf("lambda %.5f, %d of %d coefs nonzero", cv_l$lambda.min, sum(lc != 0), p))

  # D8 principal components regression, M by blocked 10-fold CV
  cv_pcr <- matrix(NA, 10, p)
  for (f in 1:10) {
    i_f <- foldid != f
    pc  <- prcomp(Xtr[i_f, ], center = TRUE, scale. = TRUE)
    Zf  <- pc$x; Zv <- predict(pc, Xtr[!i_f, ])
    for (M in 1:p) {
      b <- lm.fit(cbind(1, Zf[, 1:M, drop = FALSE]), dy_tr[i_f])$coefficients
      cv_pcr[f, M] <- mse(dy_tr[!i_f] - drop(cbind(1, Zv[, 1:M, drop = FALSE]) %*% b))
    }
  }
  M_best <- which.min(colMeans(cv_pcr))
  pcr <- pcr_pred(Xtr, dy_tr, Xte, M_best)
  dyn_add("PT D8: principal components regression", pcr$fit, pcr$pred,
          note = sprintf("%d of %d components", M_best, p))

  # D9 regression tree, pruned by blocked 10-fold CV
  tdat <- data.frame(dy = dy_tr, Xtr)
  t_full <- tree(dy ~ ., data = tdat)
  cvt <- cv.tree(t_full, rand = foldid)
  size_best <- cvt$size[which.min(cvt$dev)]
  if (size_best > 1) {
    t_best <- prune.tree(t_full, best = size_best)
    dyn_add("PT D9: pruned regression tree", predict(t_best, Xtr), predict(t_best, Xte),
            note = sprintf("%d leaves", size_best))
  } else {
    dyn_add("PT D9: pruned regression tree", rep(mean(dy_tr), n_tr),
            rep(mean(dy_tr), sum(test)), note = "CV pruned to the root (predicts the mean change)")
  }

  # D10 bagging (all predictors at every split) and D11 random forest (p/3)
  set.seed(491)
  bag <- randomForest(x = Xtr, y = dy_tr, mtry = p, ntree = 500)
  dyn_add("PT D10: bagging", predict(bag, Xtr), predict(bag, Xte), note = "500 trees, mtry 31")
  set.seed(491)
  rf <- randomForest(x = Xtr, y = dy_tr, mtry = floor(p / 3), ntree = 500, importance = TRUE)
  rf_store[[o]] <- rf
  dyn_add("PT D11: random forest", predict(rf, Xtr), predict(rf, Xte),
          note = sprintf("500 trees, mtry %d", floor(p / 3)))

  # D12 boosting: number of trees chosen on the last 20% of training weeks, refit on all
  tune_b <- boost_run(Xtr[!val, ], dy_tr[!val], B = 3000, Xnew = Xtr[val, ], ynew = dy_tr[val])
  B_best <- which.min(tune_b$path)
  bst <- boost_run(Xtr, dy_tr, B = B_best, Xnew = Xte)
  dyn_add("PT D12: boosting", bst$fit, bst$pred,
          note = sprintf("%d trees, depth 2, shrinkage 0.01", B_best))

  # D13 support vector machine (radial), cost and gamma chosen on the same validation weeks
  if (have_svm) {
    grid <- expand.grid(cost = c(0.1, 1, 10), gamma = c(0.005, 0.02, 0.1))
    grid$val_mse <- NA
    for (g in seq_len(nrow(grid))) {
      sv <- e1071::svm(x = xm_tr[!val, ], y = dy_tr[!val], type = "eps-regression",
                       kernel = "radial", cost = grid$cost[g], gamma = grid$gamma[g])
      grid$val_mse[g] <- mse(dy_tr[val] - predict(sv, xm_tr[val, ]))
    }
    gb <- grid[which.min(grid$val_mse), ]
    sv <- e1071::svm(x = xm_tr, y = dy_tr, type = "eps-regression", kernel = "radial",
                     cost = gb$cost, gamma = gb$gamma)
    dyn_add("PT D13: support vector machine (radial)", predict(sv, xm_tr), predict(sv, xm_te),
            note = sprintf("cost %g, gamma %g", gb$cost, gb$gamma))
  } else {
    cat("\nD13 SVM skipped: package e1071 is not installed.\n")
  }

  # D14 ensemble: average of the OLS ECM, lasso, random forest and boosting forecasts
  ens_labels <- c("PT D4: asymmetric ECM (rockets and feathers)", "PT D7: lasso",
                  "PT D11: random forest", "PT D12: boosting")
  ens_te <- Reduce(`+`, preds[[o]][ens_labels]) / length(ens_labels)
  ens_tr <- l1_tr + (d4$tr + drop(predict(cv_l, xm_tr, s = "lambda.min")) +
                     predict(rf, Xtr) + bst$fit) / 4
  dyn_add("PT D14: ensemble average (D4, D7, D11, D12)", ens_tr - l1_tr, ens_te - l1_te)
}


# ---- 4. Results tables ------------------------------------------------------------

results <- results[order(results$outcome != "gas"), ]; rownames(results) <- NULL
detail  <- detail[order(detail$outcome != "gas"), ];   rownames(detail)  <- NULL
write.csv(results, file.path("output", "passthrough_results.csv"), row.names = FALSE)
write.csv(detail,  file.path("output", "passthrough_detail.csv"),  row.names = FALSE)

# Pass-through curves (D4) with 90% bootstrap bands, weeks 0..H, for the write-up
curves <- do.call(rbind, lapply(names(outcomes), function(o) {
  s <- irf_store[[o]]
  data.frame(outcome = o, week = 0:H,
             rise = s$up, rise_lo90 = s$q_up[1, ], rise_hi90 = s$q_up[2, ],
             fall = s$dn, fall_lo90 = s$q_dn[1, ], fall_hi90 = s$q_dn[2, ],
             long_run = s$b)
}))
write.csv(curves, file.path("output", "passthrough_curves.csv"), row.names = FALSE)

show <- detail[, c("outcome", "model", "test_rmse", "improvement", "improvement_vs_rw",
                   "vs_rw_lo90", "vs_rw_hi90")]
cat("\n========== Pass-through results (test period from", format(TEST_START), ") ==========\n")
cat("improvement = 1 - MSE / MSE of baseline M1; improvement_vs_rw = same vs the random walk\n")
print(format(show, digits = 3), row.names = FALSE)


# ---- 5. Figures ----------------------------------------------------------------------

# 5a. Rockets and feathers: cumulative pass-through of a $1/gal crude rise vs fall
png(file.path("output", "figures", "passthrough_rockets_feathers.png"), width = 1100, height = 480)
par(mfrow = c(1, 2))
for (o in names(outcomes)) {
  s <- irf_store[[o]]; h <- 0:H
  plot(h, s$up, type = "n", ylim = c(0, max(s$q_up, s$q_dn, s$b) * 1.05),
       xlab = "Weeks after the crude move", ylab = "Cumulative pump change per $1/gal crude",
       main = paste(o, ": crude rises vs falls (D4, 90% block bootstrap)"))
  polygon(c(h, rev(h)), c(s$q_up[1, ], rev(s$q_up[2, ])), col = adjustcolor("red", 0.2), border = NA)
  polygon(c(h, rev(h)), c(s$q_dn[1, ], rev(s$q_dn[2, ])), col = adjustcolor("blue", 0.2), border = NA)
  lines(h, s$up, col = "red", lwd = 2); lines(h, s$dn, col = "blue", lwd = 2)
  abline(h = s$b, lty = 2)
  legend("bottomright", c("Crude rises", "Crude falls", "Long-run (M1 slope)"),
         col = c("red", "blue", "black"), lty = c(1, 1, 2), lwd = c(2, 2, 1), bty = "n")
}
par(mfrow = c(1, 1)); invisible(dev.off())

# 5b. Lasso coefficients on crude rises vs falls by lag
png(file.path("output", "figures", "passthrough_lasso_lags.png"), width = 1100, height = 480)
par(mfrow = c(1, 2))
for (o in names(outcomes)) {
  lc <- lasso_store[[o]]
  barplot(rbind(lc[up_vars], lc[dn_vars]), beside = TRUE, names.arg = 0:K,
          col = c("red", "blue"), xlab = "Lag (weeks)", ylab = "Lasso coefficient",
          main = paste(o, ": pass-through by lag (lasso)"))
  legend("topright", c("Crude rises", "Crude falls"), fill = c("red", "blue"), bty = "n")
}
par(mfrow = c(1, 1)); invisible(dev.off())

# 5c. Test-period improvement over the random walk, with 90% bootstrap intervals
png(file.path("output", "figures", "passthrough_vs_random_walk.png"), width = 1100, height = 650)
par(mfrow = c(1, 2), mar = c(5, 19, 4, 1))
for (o in names(outcomes)) {
  d <- detail[detail$outcome == o & detail$block == "dynamic" &
              !grepl("D0", detail$model), ]
  d <- d[nrow(d):1, ]
  x <- 100 * d$improvement_vs_rw
  lim <- range(0, 100 * d$vs_rw_lo90, 100 * d$vs_rw_hi90)
  bp <- barplot(x, horiz = TRUE, names.arg = sub("^PT ", "", d$model), las = 1,
                xlim = lim, col = ifelse(x > 0, "grey40", "grey80"), cex.names = 0.8,
                xlab = "Test MSE cut vs random walk (%)", main = paste(o, ": gain over last week's price"))
  arrows(100 * d$vs_rw_lo90, bp, 100 * d$vs_rw_hi90, bp, angle = 90, code = 3, length = 0.03)
  abline(v = 0)
}
par(mfrow = c(1, 1)); invisible(dev.off())

# 5d. Test period: actual vs baseline M1 vs the asymmetric ECM
png(file.path("output", "figures", "passthrough_pred_test.png"), width = 1100, height = 800)
par(mfrow = c(2, 1))
for (o in names(outcomes)) {
  wk <- df$week[test]; act <- df[test, outcomes[[o]]]
  p_m1 <- preds[[o]][["PT P0: M1 refit on this sample"]]
  p_d4 <- preds[[o]][["PT D4: asymmetric ECM (rockets and feathers)"]]
  plot(wk, act, type = "l", lwd = 2, ylim = range(act, p_m1, p_d4), xlab = "Week",
       ylab = "Real $/gal", main = paste(o, ": test weeks, actual vs baseline vs D4"))
  lines(wk, p_m1, col = "red"); lines(wk, p_d4, col = "blue")
  legend("topleft", c("Actual", "Baseline M1", "D4 asymmetric ECM (one week ahead)"),
         col = c("black", "red", "blue"), lwd = c(2, 1, 1), bty = "n")
}
par(mfrow = c(1, 1)); invisible(dev.off())

# 5e. Random forest variable importance
png(file.path("output", "figures", "passthrough_rf_importance.png"), width = 1100, height = 520)
par(mfrow = c(1, 2))
for (o in names(outcomes)) {
  imp <- importance(rf_store[[o]], type = 1)[, 1]
  imp <- sort(imp, decreasing = TRUE)[1:12]
  par(mar = c(5, 13, 4, 1))
  barplot(rev(imp), horiz = TRUE, las = 1, cex.names = 0.8, xlab = "% increase in MSE when permuted",
          main = paste(o, ": random forest importance (top 12)"))
}
par(mfrow = c(1, 1)); invisible(dev.off())

cat("\nSaved output/passthrough_results.csv, output/passthrough_detail.csv and figures in output/figures/\n")


# ---- 6. Summary ------------------------------------------------------------------------
# Numbers below are from the run on the current core_weekly.csv (sample
# 1994-04-25 to 2026-10-26: 1,252 training weeks, the baseline's 400 test weeks
# from 2019-01-07). RMSE in real $/gal; "vs RW" = cut in test MSE relative to
# the random walk, with 90% block-bootstrap intervals.
#
# More crude lags don't fix the baseline. Twelve weeks of crude levels (P1) cut
#   gas test MSE by 5% (CI 0% to 11%) and leave diesel 0.5% worse. Its
#   long-run sums (1.07 gas, 1.30 diesel) match the M1 slopes. Diesel's
#   post-2018 miss is a level shift, not a timing problem.
#
# Last week's price plus this week's crude moves predict the pump well. A random
#   walk (D0) already has RMSE $0.075 (gas) and $0.104 (diesel), vs $0.26 and
#   $0.76 for the baseline. Crude changes cut the random walk's test MSE by
#   about 58% for gas (D4, CI 53-61%) and 39% for diesel (CI 32-47%). Best
#   models: gas ensemble RMSE $0.047 (60% vs RW), diesel D3 / lasso $0.079
#   (41%). About half of a week's pump move is crude news; the rest is the
#   price's own momentum and things this question leaves out.
#
# Rockets and feathers. Diesel: a $1/gal crude rise adds $0.50 at the pump in
#   the same week, a fall takes off $0.31 (difference +0.19, CI +0.10 to
#   +0.29); after one week +0.17 (CI +0.06 to +0.33); no significant gap from
#   week 2 on. Gas: same-week 0.44 vs 0.36 (+0.08, CI -0.04 to +0.23), and
#   falls catch up within a week, so there is no significant asymmetry. Lasso
#   shows the mechanism: rises enter in week 0, falls are split between week
#   0 and week 1. Splitting rises and falls cuts test MSE by a further 1.5-2
#   points vs RW (D1 to D2, D4s to D4): small but in every comparison.
#
# Error correction. 4.7% (gas) and 2.3% (diesel) of last week's distance from
#   the M1 line closes each week (diesel half-life ~30 weeks). Out of sample
#   the gap term adds nothing for gas (D3 = D4) and hurts diesel (41.3% ->
#   39.2% vs RW): it pulls diesel back toward the 1994-2018 crude-pump relation,
#   which broke after 2021 (the baseline's finding).
#
# Machine learning. Lasso keeps 12 of 31 predictors and forward stepwise 7-8
#   (same-week rise and fall, last week's fall, last week's own change, the
#   gap); both match OLS out of sample. PCR picks all 31 components (= OLS):
#   weekly changes are barely correlated, so there is nothing to compress.
#   Trees: a single pruned tree is the worst dynamic model (gas 51%, diesel 31%
#   vs RW); bagging and random forests explain 92% of training-week changes
#   (OLS 54-59%) but are no better on the test weeks, and boosting is the
#   same. So pass-through is linear. The ensemble average is best for gas by a
#   hair. SVM: run with e1071 installed.

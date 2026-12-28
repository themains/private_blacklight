# Run after the restricted-data rebuild, with the same data-directory argument.
# Rscript --vanilla tests/check_placebo_panel.R [data-directory]
suppressPackageStartupMessages(library(data.table))
args <- commandArgs(trailingOnly = TRUE)
DATA_DIR <- if (length(args)) args[1] else "data"
for (module in c("01_constants", "02_helpers", "03_import", "09_blocking", "10_validity"))
    source(paste0("scripts/R/", module, ".R"))

visits <- visit_panel()
profile <- fread(file.path(DATA_DIR, "yg", "profile.csv"), select = c("caseid", "birthyr"))
profile[, agegroup_lab := agegroup_from_birthyr(birthyr)]
people <- merge(profile, visits[, .(tt_visits = sum(visits)), by = caseid], by = "caseid")
u <- placebo_inputs(visits, people)
scripts <- fread(FP_DOMAIN_SCRIPTS)
pairs <- fread(FP_BLOCKED_PAIRS)
stopifnot(!anyDuplicated(pairs, by = c("private_domain", "script_domain")))
blocked <- pairs[as.logical(blocked_C), unique(script_domain)]
results <- fread("data/blocking/placebo.csv")
stopifnot(identical(results$measure_key, GAP_MEASURES), all(results$n_attempted == 10000),
          all(results$n_draws == c(10000, 10000, 10000, 8192, 9992)),
          all(round(results$p_value, 3) == c(.054, .001, .370, .165, .511)))

# Cross-check the two blocking rules by counting exposure on surviving sites.
total <- function(domains) vapply(u, function(x) sum(x[domains], na.rm = TRUE), numeric(1))
ratio <- function(x) unname(x[2] / x[3])
ads <- merge(scripts[card_type == "ddg_join_ads"], pairs, by = c("private_domain", "script_domain"))
all_ads <- total(ads$private_domain)
by_site <- total(ads[!as.logical(blocked_C), private_domain])
by_host <- total(ads[!script_domain %in% blocked, private_domain])
stopifnot(all(round(vapply(list(all_ads, by_site, by_host), ratio, numeric(1)), 2) ==
              c(1.90, 1.26, 1.19)), round(100 * (1 - by_site[1] / all_ads[1]), 1) == 76.4,
          isTRUE(all.equal(ratio(by_host), results[measure_key == "ddg_join_ads", ratio_after])))

# Dividing by scanned visits alone preserves both groups in this panel.
bl <- fread("data/blacklight_domain.csv", select = c("filename", "ddg_join_ads"))
visits[, ads := bl$ddg_join_ads[match(private_domain, gsub("_", ".", bl$filename, fixed = TRUE))]]
exposure <- visits[, .(ads = sum(visits * ads, na.rm = TRUE),
                       scanned = sum(visits[!is.na(ads)])), by = caseid]
rates <- merge(people, exposure, by = "caseid")
rates[, `:=`(coverage = scanned / tt_visits, ddg_join_ads_zero = ads / tt_visits)]
direct_ratio <- rates[agegroup_lab == OLD_GROUP, mean(ads / scanned)] /
                rates[agegroup_lab == YOUNG_GROUP, mean(ads / scanned)]
stopifnot(round(direct_ratio, 2) == 1.83,
          isTRUE(all.equal(covered_ad_ratio(rates, people), direct_ratio)))

# For each selected cut, enumerate surviving sites directly. A recorder site
# counts once, even if two surviving hosts record it.
rec <- scripts[card_type == "session_recorders"]
fit <- placebo_card(rec, u, "flag")
sites <- rec$private_domain
hosts <- rec$script_domain
weights <- vapply(u, function(x) x[unique(sites)], numeric(uniqueN(sites)))
weights[is.na(weights)] <- 0
site_id <- match(sites, unique(sites))
base <- total(unique(sites))
real <- total(unique(sites[!hosts %in% blocked]))
observed <- log(ratio(real) / ratio(base))
target <- 1 - real[1] / base[1]
set.seed(BOOTSTRAP_SEED + match("session_recording", GAP_MEASURES))
draws <- replicate(PLACEBO_DRAWS, {
    perm <- sample(fit$univ)
    grid <- rbind(fit$base, fit$live(perm))
    row <- which.min(abs(1 - grid[, 1] / base[1] - target))
    kept <- unique(site_id[match(hosts, perm) >= row])
    direct <- colSums(weights[kept, , drop = FALSE])
    stopifnot(all((direct == 0) == (grid[row, ] == 0)), max(abs(direct - grid[row, ])) < 1e-12)
    direct
})
ok <- draws[2, ] > 0 & draws[3, ] > 0
shifts <- log((draws[2, ok] / draws[3, ok]) / ratio(base))
p <- (1 + sum(abs(shifts - median(shifts)) >= abs(observed - median(shifts)))) / (1 + sum(ok))
r <- results[measure_key == "session_recording"]
stopifnot(sum(ok) == r$n_draws, abs(p - r$p_value) < 1e-12,
          max(abs(quantile(shifts, c(.025, .5, .975)) -
                  c(r$placebo_lo, r$placebo_median, r$placebo_hi))) < 1e-12)
print(results[, .(measure, ratio_after, n_draws, p_value)])
cat("Session recording, positive in both groups:", sum(ok), " direct p =", p, "\n")

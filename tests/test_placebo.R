# Rscript --vanilla tests/test_placebo.R
suppressPackageStartupMessages(library(data.table))
DATA_DIR <- "data"
source("scripts/R/01_constants.R")
source("scripts/R/09_blocking.R")
source("scripts/R/10_validity.R")

# Sites b and c share a host. Site b has two responsible hosts. Site d's
# contribution is real, even though a tolerance would round it to zero.
sites <- data.table(private_domain = c("a", "b", "b", "c", "d"),
                    script_domain = c("h1", "h1", "h2", "h2", "h3"))
u <- list(all   = c(a = .14, b = .07, c = .2, d = 1e-18),
          old   = c(a = .10, b = .20, c = .3, d = 1e-18),
          young = c(a = .18, b = .03, c = .1, d = 0))

check_cuts <- function(sub, kind) {
    fit <- placebo_card(sub, u, kind)
    for (order in list(fit$univ, rev(fit$univ))) {
        curve <- rbind(fit$base, fit$live(order))
        for (k in 0:length(order)) {
            sites_left <- sub[!script_domain %in% order[seq_len(k)], private_domain]
            if (kind == "flag") sites_left <- unique(sites_left)
            expected <- vapply(u, function(x) sum(x[sites_left]), numeric(1))
            actual <- curve[k + 1L, ]
            stopifnot(all((actual == 0) == (expected == 0)),
                      all(abs(actual - expected) <= 1e-14 * expected))
        }
    }
}
for (kind in c("count", "flag")) {
    check_cuts(sites, kind)
    check_cuts(sites[script_domain == "h1"], kind)
}
stopifnot(is.na(log_age_ratio(c(1, 0, 1))), is.na(log_age_ratio(c(1, 1, 0))),
          is.na(log_age_ratio(c(0, 0, 0))), is.finite(log_age_ratio(c(1, 1, 1e-18))))

# Ratios use the mean of person rates, even when coverage differs within
# age groups. Matching must use IDs, not the row order of either table.
rates <- data.table(caseid = 1:3, coverage = c(.5, .25, 1), ddg_join_ads_zero = c(2, 3, 2))
people <- data.table(caseid = 3:1, agegroup_lab = c(YOUNG_GROUP, OLD_GROUP, OLD_GROUP))
stopifnot(covered_ad_ratio(rates, people) == 4)
cat("Direct sums match every cut for counts and flags. Age denominators checked.\n")

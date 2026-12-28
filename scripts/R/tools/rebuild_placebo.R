# From the project root, with the restricted panel and both blocking inputs:
# Rscript --vanilla scripts/R/tools/rebuild_placebo.R [data-directory]
suppressPackageStartupMessages(library(data.table))
args <- commandArgs(trailingOnly = TRUE)
DATA_DIR <- if (length(args)) args[1] else "data"
source("scripts/R/01_constants.R")
source("scripts/R/02_helpers.R")
source("scripts/R/03_import.R")
source("scripts/R/09_blocking.R")

visits <- build_visit_panel()
profile <- fread(file.path(DATA_DIR, "yg", "profile.csv"), select = c("caseid", "birthyr"))
profile[, agegroup_lab := agegroup_from_birthyr(birthyr)]
people <- merge(profile, visits[, .(tt_visits = sum(visits)), by = caseid], by = "caseid")
stopifnot(nrow(people) == 1134, !anyDuplicated(people$caseid),
          sum(people$tt_visits) == 4398822,
          sum(people$agegroup_lab == OLD_GROUP) == 257,
          sum(people$agegroup_lab == YOUNG_GROUP) == 106)

build_blocking_placebo(visits, people, "tables/blocking_placebo",
                       csv_path = "data/blocking/placebo.csv")

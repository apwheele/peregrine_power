library(tidyverse)
library(arrow)
library(here)
library(data.table)
library(staggeredpower)
library(doParallel)

# settings
start_year <- 2019                   # first year of the balanced panel
rollout_years <- 2021:2024           # years agencies can adopt Peregrine
k_values <- c(5, 10, 25)             # agencies adopting in each rollout year
effects <- c(0, 0.01, 0.03, 0.05)    # % increase in outcome (0 = false positive check)
n_reps <- 25                         # random rollouts per time unit x outcome x crime x K x effect
n_cores <- 10                        # parallel workers

# balanced panels from start_year on; time = year (yearly) or month counter (monthly)
yearly <- read_parquet(here("data", "agency_year_clearance.parquet")) |>
  filter(first_full_year <= start_year, year >= start_year) |>
  mutate(time = year)

monthly <- read_parquet(here("data", "agency_month_clearance.parquet")) |>
  filter(first_full_year <= start_year, year >= start_year) |>
  mutate(time = month_id)

# one row per simulation run
n_agencies <- yearly |>
  distinct(crime, agency_id) |>
  count(crime, name = "n_agencies")

jobs <- expand_grid(time_unit = c("year", "month"),
                    outcome = c("clear_share", "n_cleared"),
                    crime = unique(yearly$crime),
                    k = k_values,
                    effect = effects,
                    rep = 1:n_reps) |>
  left_join(n_agencies, by = "crime") |>
  # skip if fewer untreated agencies would be left than treated ones
  filter(k * length(rollout_years) <= n_agencies / 2) |>
  mutate(job = row_number())

# one simulation run: random rollout, inject effect, re-estimate with imputation estimator
run_one <- function(job) {
  set.seed(job$job)
  data.table::setDTthreads(1)

  df <- if (job$time_unit == "year") yearly else monthly
  df <- df |> filter(crime == job$crime)

  # randomly pick k agencies per rollout year; everyone else is never treated (NA)
  # monthly: each rollout year's k adopters share one random start month. giving each agency
  # its own month leaves single-agency adoption cohorts, which makes the imputation SEs too small
  treated <- sample(unique(df$agency_id), job$k * length(rollout_years))
  adopt_year <- rep(rollout_years, each = job$k)
  if (job$time_unit == "year") {
    adopt_time <- adopt_year
  } else {
    adopt_month <- rep(sample(1:12, length(rollout_years), replace = TRUE), each = job$k)
    adopt_time <- (adopt_year - 2015) * 12 + adopt_month
  }

  sim_df <- df |>
    left_join(tibble(agency_id = treated, adopt_time = adopt_time), by = "agency_id") |>
    mutate(treat = if_else(!is.na(adopt_time) & time >= adopt_time, 1, 0),
        rel_time = time - adopt_time,
        pop = 100000) |>       # constant so the Poisson draw for counts is on the count scale
    as.data.table()

  # clear_share: binomial draws out of denom; n_cleared: Poisson draws of the count
  is_share <- job$outcome == "clear_share"

  out <- run_power_analysis(
    data_clean = sim_df,
    unit_var = "agency_id",
    group_var = "adopt_time",
    time_var = "time",
    rel_pass_var = "rel_time",
    treat_ind_var = "treat",
    outcome = job$outcome,
    total_count_var = if (is_share) "denom" else NULL,
    pop_var = if (is_share) NULL else "pop",
    pta_type = "imputation",
    models_to_run = "imputation",
    percent_effect = 1 + job$effect,
    n_sims = 1,
    allow_unbalanced_panel = TRUE,
    noise_spec = list(engine = "iid", obs_model = if (is_share) "binomial" else "poisson"))

  out$final_power |>
    mutate(time_unit = job$time_unit, crime = job$crime, k = job$k,
        effect = job$effect, rep = job$rep)
}

cl <- makeCluster(n_cores)
registerDoParallel(cl)

results <- foreach(i = 1:nrow(jobs),
                   .packages = c("tidyverse", "data.table", "staggeredpower"),
                   .errorhandling = "pass") %dopar% {
  run_one(jobs[i, ])
}

stopCluster(cl)

# report and drop any failed runs
failed <- !sapply(results, is.data.frame)
message(sum(failed), " of ", length(results), " runs failed")
if (any(failed)) print(unique(sapply(results[failed], conditionMessage)))

results <- bind_rows(results[!failed])
write_parquet(results, here("output", "power_sim_results.parquet"))

# power = share of rollouts where the 95% CI excludes 0
power <- results |>
  group_by(time_unit, outcome, crime, k, effect) |>
  summarise(power = mean(abs(att / se) > 1.96),
      mean_att = mean(att),
      n_reps = n(),
      .groups = "drop")

write_csv(power, here("output", "power_sim_summary.csv"))

# power curves (adapted from the staggeredpower README), one plot per time unit x outcome
for (tu in c("year", "month")) {
  for (oc in c("clear_share", "n_cleared")) {
    power_plot <- ggplot(power |> filter(time_unit == tu, outcome == oc),
           aes(x = effect, y = power, color = factor(k))) +
      geom_line() +
      geom_point() +
      geom_hline(yintercept = 0.80, linetype = "dashed") +
      facet_wrap(~ crime) +
      scale_x_continuous(breaks = effects, labels = scales::percent) +
      scale_y_continuous(limits = c(0, 1)) +
      labs(title = paste0("Statistical Power by Effect Size (", oc, ", ", tu, "ly)"),
           x = "Simulated Increase",
           y = "Power",
           color = "Agencies per Rollout Year (K)") +
      theme_minimal()

    ggsave(here("output", paste0("power_curves_", tu, "_", oc, ".png")),
           power_plot, width = 10, height = 8)
  }
}

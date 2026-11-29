####################
# Power analysis for a staggered Peregrine rollout. Each run randomly picks K agencies
# per rollout year, adds an X% change to the outcome after adoption (increase for clearances,
# reduction for crime counts), re-estimates the
# effect with the imputation estimator, and checks whether the 95% CI excludes 0.
# ##################

# CRAN packages: install.packages(c("tidyverse", "arrow", "here", "data.table", "doParallel"))
library(tidyverse)
library(arrow)
library(here)
library(data.table)
library(staggeredpower)  # this is installed via github https://github.com/zjelveh/staggeredpower
library(doParallel)

# settings
start_year <- 2019                   # first year of the balanced panel
rollout_years <- 2021:2024           # years agencies can adopt Peregrine
k_values <- c(5, 10, 25)             # agencies adopting in each rollout year
effects <- c(0, 0.01, 0.03, 0.05)    # % change in outcome: increase for clearances, reduction for crime counts (0 = false positive check)
outcomes <- c("clear_share", "n_cleared", "n_offenses", "log_offenses")  # clearance share, cleared count, crime count, log(crime count + 1)
n_reps <- 100                        # random rollouts per time unit x outcome x crime x K x effect
n_cores <- 10                        # parallel workers

# balanced panels from start_year on; time = year (yearly) or month counter (monthly)
yearly <- read_parquet(here("data", "agency_year_clearance.parquet")) |>
  filter(first_full_year <= start_year, year >= start_year) |>
  mutate(time = year,
      n_offenses = as.numeric(n_offenses),  # stored as integer; staggeredpower would truncate the counterfactual
      log_offenses = log(n_offenses + 1))

monthly <- read_parquet(here("data", "agency_month_clearance.parquet")) |>
  filter(first_full_year <= start_year, year >= start_year) |>
  mutate(time = month_id,
      log_offenses = log(n_offenses + 1))

# one row per simulation run
n_agencies <- yearly |>
  distinct(crime, agency_id) |>
  count(crime, name = "n_agencies")

jobs <- expand_grid(time_unit = c("year", "month"),
                    outcome = outcomes,
                    crime = unique(yearly$crime),
                    k = k_values,
                    effect = effects,
                    rep = 1:n_reps) |>
  left_join(n_agencies, by = "crime") |>
  # skip if fewer untreated agencies would be left than treated ones
  filter(k * length(rollout_years) <= n_agencies / 2) |>
  # n_offenses and then log_offenses were added later; putting them last keeps the seeds of the earlier runs
  arrange(outcome %in% c("n_offenses", "log_offenses"), outcome == "log_offenses") |>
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

  # clear_share: binomial draws out of denom; n_cleared and n_offenses: Poisson draws of the count;
  # log_offenses: already log(x + 1), so staggeredpower adds log(percent_effect) with normal noise
  is_share <- job$outcome == "clear_share"
  is_log <- job$outcome == "log_offenses"
  is_crime <- job$outcome %in% c("n_offenses", "log_offenses")

  out <- run_power_analysis(
    data_clean = sim_df,
    unit_var = "agency_id",
    group_var = "adopt_time",
    time_var = "time",
    rel_pass_var = "rel_time",
    treat_ind_var = "treat",
    outcome = job$outcome,
    total_count_var = if (is_share) "denom" else NULL,
    pop_var = if (is_share || is_log) NULL else "pop",
    transform_outcome = if (is_log) "log" else NULL,
    pta_type = "imputation",
    models_to_run = "imputation",
    percent_effect = if (is_crime) 1 - job$effect else 1 + job$effect,  # crime goes down, clearances go up
    n_sims = 1,
    allow_unbalanced_panel = TRUE,
    noise_spec = list(engine = "iid",
                      obs_model = if (is_share) "binomial" else if (is_log) "gaussian" else "poisson"))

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

# readable names for plot titles and panels
outcome_labels <- c(clear_share = "Clearance Share", n_cleared = "Cleared Offenses", n_offenses = "Crime Counts",
                    log_offenses = "Log Crime Counts")
crime_labels <- c(agg_assault = "Agg. Assault", burglary = "Burglary", larceny = "Larceny",
                  mvt = "Motor Vehicle Theft", rape = "Rape", robbery = "Robbery",
                  simple_assault = "Simple Assault")

# power curves (adapted from the staggeredpower README), one plot per time unit x outcome
for (tu in c("year", "month")) {
  for (oc in outcomes) {
    # violent/property totals have their own figures below
    power_plot <- ggplot(power |> filter(time_unit == tu, outcome == oc, !crime %in% c("violent", "property")),
           aes(x = effect, y = power, color = factor(k))) +
      geom_line() +
      geom_point() +
      geom_hline(yintercept = 0.80, linetype = "dashed") +
      facet_wrap(~ crime, nrow = 2, labeller = as_labeller(crime_labels)) +  # 4 panels on top, 3 below
      scale_x_continuous(breaks = effects, labels = scales::percent) +
      scale_y_continuous(limits = c(0, 1)) +
      labs(title = paste0("Statistical Power by Effect Size, ", outcome_labels[[oc]], " (", tu, "ly)"),
           x = if (oc %in% c("n_offenses", "log_offenses")) "Simulated Reduction" else "Simulated Increase",
           y = "Power",
           color = "Agencies per Rollout Year (K)") +
      theme_bw() +
      theme(panel.border = element_rect(colour = "black", fill = NA),
            strip.background = element_rect(fill = "grey85", colour = "black"),
            strip.text = element_text(size = 11, face = "bold", colour = "black"),
            legend.position = "inside",          # legend in the empty bottom-right cell
            legend.position.inside = c(0.88, 0.25))

    ggsave(here("output", paste0("power_curves_", tu, "_", oc, ".png")),
           power_plot, width = 12, height = 7)
  }
}

# violent and property bins only, clearance share and crime counts, for the report
for (tu in c("year", "month")) {
  power_plot <- ggplot(power |>
                         filter(time_unit == tu, crime %in% c("violent", "property"),
                                outcome %in% c("clear_share", "log_offenses")) |>
                         mutate(outcome = if_else(outcome == "clear_share", "Clearance share (increase)",
                                                  "Log crime count (reduction)"),
                                crime = str_to_title(crime)),
         aes(x = effect, y = power, color = factor(k))) +
    geom_line() +
    geom_point() +
    geom_hline(yintercept = 0.80, linetype = "dashed") +
    facet_grid(outcome ~ crime) +
    scale_x_continuous(breaks = effects, labels = scales::percent) +
    scale_y_continuous(limits = c(0, 1)) +
    labs(title = paste0("Statistical Power by Effect Size, Violent and Property (", tu, "ly)"),
         x = "Simulated Effect",
         y = "Power",
         color = "Agencies per Rollout Year (K)") +
    theme_bw() +
    theme(panel.border = element_rect(colour = "black", fill = NA),
          strip.background = element_rect(fill = "grey85", colour = "black"),
          strip.text = element_text(size = 11, face = "bold", colour = "black"))

  ggsave(here("output", paste0("power_curves_", tu, "_violent_property.png")),
         power_plot, width = 8, height = 7)
}

# violent and property totals on their own, one plot per time unit x outcome
for (tu in c("year", "month")) {
  for (oc in outcomes) {
    power_plot <- ggplot(power |>
                           filter(time_unit == tu, outcome == oc, crime %in% c("violent", "property")) |>
                           mutate(crime = str_to_title(crime)),
           aes(x = effect, y = power, color = factor(k))) +
      geom_line() +
      geom_point() +
      geom_hline(yintercept = 0.80, linetype = "dashed") +
      facet_wrap(~ crime) +
      scale_x_continuous(breaks = effects, labels = scales::percent) +
      scale_y_continuous(limits = c(0, 1)) +
      labs(title = paste0("Statistical Power by Effect Size, ", outcome_labels[[oc]], " (", tu, "ly)"),
           x = if (oc %in% c("n_offenses", "log_offenses")) "Simulated Reduction" else "Simulated Increase",
           y = "Power",
           color = "Agencies per Rollout Year (K)") +
      theme_bw() +
      theme(panel.border = element_rect(colour = "black", fill = NA),
            strip.background = element_rect(fill = "grey85", colour = "black"),
            strip.text = element_text(size = 11, face = "bold", colour = "black"),
            legend.position = "bottom")

    ggsave(here("output", paste0("power_curves_", tu, "_", oc, "_violent_property.png")),
           power_plot, width = 8, height = 5)
  }
}

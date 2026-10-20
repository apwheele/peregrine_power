library(tidyverse)
library(arrow)
library(here)
library(data.table)
library(staggeredpower)

set.seed(1234)

# settings
start_year <- 2019                   # first year of the balanced panel
rollout_years <- 2021:2024           # years agencies can adopt Peregrine
k_values <- c(5, 10, 25)             # agencies adopting in each rollout year
effects <- c(0.01, 0.05, 0.10)       # % increase in clearance rate (0.10: 30% -> 33%)
n_reps <- 100                        # random rollouts per crime x K x effect

panel <- read_parquet(here("data", "agency_year_clearance.parquet"))

results <- list()
for (cr in unique(panel$crime)) {

  # balanced panel for this crime
  crime_df <- panel |>
    filter(crime == cr, first_full_year <= start_year, year >= start_year)
  agencies <- unique(crime_df$agency_id)

  for (k in k_values) {

    # skip if fewer untreated agencies would be left than treated ones
    if (k * length(rollout_years) > length(agencies) / 2) next

    for (x in effects) {
      for (i in 1:n_reps) {
        message(cr, " | K = ", k, " | effect = ", x, " | rep ", i)

        # randomly pick k agencies per rollout year; everyone else is never treated (NA)
        treated <- sample(agencies, k * length(rollout_years))
        cohorts <- tibble(agency_id = treated,
                          adopt_year = rep(rollout_years, each = k))

        sim_df <- crime_df |>
          left_join(cohorts, by = "agency_id") |>
          mutate(treat = if_else(!is.na(adopt_year) & year >= adopt_year, 1, 0),
              rel_year = year - adopt_year) |>
          as.data.table()

        # inject the effect into treated post-adoption years, re-estimate with CS
        out <- run_power_analysis(
          data_clean = sim_df,
          unit_var = "agency_id",
          group_var = "adopt_year",
          time_var = "year",
          rel_pass_var = "rel_year",
          treat_ind_var = "treat",
          outcome = "clear_share",
          total_count_var = "denom",
          pta_type = "cs",
          models_to_run = "cs",
          percent_effect = 1 + x,
          n_sims = 1,
          noise_spec = list(engine = "iid", obs_model = "binomial"))

        results[[length(results) + 1]] <- out$final_power |>
          mutate(crime = cr, k = k, effect = x, rep = i)
      }
    }
  }
}

results <- bind_rows(results)
write_parquet(results, here("output", "power_sim_results.parquet"))

# power = share of rollouts where the 95% CI excludes 0
power <- results |>
  group_by(crime, k, effect) |>
  summarise(power = mean(abs(att / se) > 1.96),
      mean_att = mean(att),
      n_reps = n(),
      .groups = "drop")

write_csv(power, here("output", "power_sim_summary.csv"))

# power curves (adapted from the staggeredpower README), one panel per crime
power_plot <- ggplot(power,
       aes(x = effect, y = power, color = factor(k))) +
  geom_line() +
  geom_point() +
  geom_hline(yintercept = 0.80, linetype = "dashed") +
  facet_wrap(~ crime) +
  scale_x_continuous(breaks = effects, labels = scales::percent) +
  scale_y_continuous(limits = c(0, 1)) +
  labs(title = "Statistical Power by Effect Size",
       x = "Increase in Clearance Share",
       y = "Power",
       color = "Agencies per Rollout Year (K)") +
  theme_minimal()


ggsave(here("output", "power_sim_curves.png"), power_plot, width = 10, height = 6)

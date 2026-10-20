library(tidyverse)
library(arrow)
library(here)

# minimum denominator (offenses - exceptionally cleared) and months reported needed in a year
min_denom <- 20
min_months <- 12

# offense codes to keep and their crime group
crime_groups <- c(
  "murder/nonnegligent manslaughter" = "homicide",
  "assault offenses - aggravated assault" = "agg_assault",
  "assault offenses - simple assault" = "simple_assault",
  "robbery" = "robbery",
  "burglary/breaking and entering" = "burglary",
  "motor vehicle theft" = "mvt",
  "larceny/theft offenses - all other larceny" = "larceny",
  "larceny/theft offenses - theft from motor vehicle" = "larceny",
  "larceny/theft offenses - theft from building" = "larceny",
  "larceny/theft offenses - theft of motor vehicle parts/accessories" = "larceny",
  "larceny/theft offenses - pocket-picking" = "larceny",
  "larceny/theft offenses - purse-snatching" = "larceny",
  "larceny/theft offenses - theft from coin-operated machine or device" = "larceny"
)

in_paths <- list.files(path = here("data", "offense_level_clearance"),
                         pattern = "\\parquet$",
                         full.names = TRUE)

# one year file at a time
panels <- list()
for (f in in_paths) {
  message("processing ", basename(f))
  df <- read_parquet(f, col_select = c(ori, state, incident_date, ucr_offense_code,
                                       cleared, exceptionally_cleared, days_to_clear)) |>
    mutate(year = year(incident_date),
        month = month(incident_date))

  # months with any reported offense
  months <- df |>
    group_by(ori, year) |>
    summarise(n_months = n_distinct(month), .groups = "drop")

  # selected crimes only
  panels[[f]] <- df |>
    mutate(crime = unname(crime_groups[ucr_offense_code])) |>
    filter(!is.na(crime)) |>
    group_by(ori, state, year, crime) |>
    summarise(n_offenses = n(),
        n_cleared = sum(cleared),
        n_exc_cleared = sum(exceptionally_cleared),
        avg_days_to_clear = mean(days_to_clear, na.rm = TRUE),
        .groups = "drop") |>
    inner_join(months, by = c("ori", "year"))
}

panel <- bind_rows(panels) |>
  mutate(denom = n_offenses - n_exc_cleared,
      clear_share = n_cleared / denom,
      agency_id = as.integer(factor(ori)))

# earliest year from which every year through 2024 meets the minimums
first_full_year <- function(years) {
  y <- 2024
  while (y %in% years) y <- y - 1
  if (y == 2024) return(NA)
  y + 1
}

first_full <- panel |>
  filter(denom >= min_denom, n_months >= min_months) |>
  group_by(ori, crime) |>
  summarise(first_full_year = first_full_year(year), .groups = "drop")

panel <- panel |>
  left_join(first_full, by = c("ori", "crime")) |>
  arrange(crime, agency_id, year)

write_parquet(panel, here("data", "agency_year_clearance.parquet"))

# balanced panel starting in year s: panel |> filter(first_full_year <= s, year >= s)
for (s in c(2015, 2017, 2019, 2021)) {
  print(s)
  print(first_full |> filter(first_full_year <= s) |> count(crime))
}

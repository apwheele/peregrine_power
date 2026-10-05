library(tidyverse)
library(arrow)
library(here)
library(data.table)

# paths for arrest data
arrest_paths <- list.files(path = here("data", "arrestee"),
                         pattern = "\\parquet$",
                         full.names = TRUE)

# paths for offense data
offense_paths <- list.files(path = here("data", "offense"),
                         pattern = "\\parquet$",
                         full.names = TRUE)

# paths for admin data
admin_paths <- list.files(path = here("data", "administrative"),
                         pattern = "\\parquet$",
                         full.names = TRUE)

# output folder, one parquet file per year (read back all years with open_dataset(out_dir))
out_dir <- here("data", "offense_level_clearance")
dir.create(out_dir, showWarnings = FALSE)

# process one year at a time to limit memory use
# (unique_incident_id is prefixed with the file year, so all joins are within a year)
for (yr in 2015:2024) {

  message("processing ", yr)
  yr_pattern <- paste0("_", yr, "\\.parquet$")

  # read in arrest data, keeping only needed cols, and format dates
  # then collapse instances with multiple arrests to the earliest one (done in arrow before collecting)
  adf <- open_dataset(arrest_paths[grepl(yr_pattern, arrest_paths)]) |>
    select(unique_incident_id, incident_date, arrest_date) |>
    # drop prior-year incidents carried in the 2015-2016 files (incident year != file year in id)
    filter(substr(incident_date, 1, 4) == substr(unique_incident_id, 1, 4)) |>
    mutate(incident_date = as.Date(incident_date),
        arrest_date = as.Date(arrest_date)) |>
    group_by(unique_incident_id) |>
    summarise(incident_date = min(incident_date),
        arrest_date = min(arrest_date)) |>
    collect()

  # make a days to clearance var
  adf <- adf |>
    mutate(days_to_clear = as.numeric(arrest_date - incident_date)) |>
    select(unique_incident_id, arrest_date, days_to_clear)

  # read in offense data, selecting necessary cols and formatting date before collecting
  odf <- open_dataset(offense_paths[grepl(yr_pattern, offense_paths)]) |>
    select(ori, incident_date, state, incident_number, ucr_offense_code,
        offense_attempted_or_completed, unique_incident_id) |>
    # drop prior-year incidents carried in the 2015-2016 files (incident year != file year in id)
    filter(substr(incident_date, 1, 4) == substr(unique_incident_id, 1, 4)) |>
    mutate(incident_date = as.Date(incident_date)) |>
    distinct(unique_incident_id, ucr_offense_code, .keep_all = TRUE) |>
    collect()

  # merge with arrests by incidentID
  # (data.table update join = left join by reference; adf is one row per incident)
  setDT(odf)
  setDT(adf)
  odf[adf, on = "unique_incident_id",
      `:=`(arrest_date = i.arrest_date, days_to_clear = i.days_to_clear)]
  offense_arrestee <- odf

  # read in admin data, filtering to relevant rows and cols before collecting
  mdf <- open_dataset(admin_paths[grepl(yr_pattern, admin_paths)]) |>
    select(unique_incident_id, incident_date, total_arrestee_segments,
        cleared_exceptionally, exceptional_clearance_date) |>
    filter(total_arrestee_segments == 0
      & cleared_exceptionally != "not applicable (not cleared exceptionally)") |>
    # drop prior-year incidents carried in the 2015-2016 files (incident year != file year in id)
    filter(substr(incident_date, 1, 4) == substr(unique_incident_id, 1, 4)) |>
    mutate(exceptional_clearance_date = as.Date(exceptional_clearance_date),
            incident_date = as.Date(incident_date)) |>
    distinct(unique_incident_id, .keep_all = TRUE) |>
    collect()

  # create days to clear, condense cols
  mdf <- mdf |>
    mutate(days_to_ex_clear = as.numeric(exceptional_clearance_date - incident_date)) |>
    select(unique_incident_id, exceptional_clearance_date, days_to_ex_clear)

  # merge with arrest/offense data on incidentID
  # then build cleared, excpetionally cleared, and any cleared indicators
  # (data.table update join = left join by reference; mdf is one row per incident)
  setDT(mdf)
  offense_arrestee[mdf, on = "unique_incident_id",
      `:=`(exceptional_clearance_date = i.exceptional_clearance_date,
           days_to_ex_clear = i.days_to_ex_clear)]
  offense_arrestee_admin <- offense_arrestee |>
    mutate(cleared = if_else(!is.na(arrest_date), 1, 0),
          exceptionally_cleared = if_else(!is.na(exceptional_clearance_date), 1, 0),
          any_clear = if_else((cleared == 1) | (exceptionally_cleared == 1), 1, 0))

  write_parquet(offense_arrestee_admin,
                file.path(out_dir, paste0("offense_level_clearance_", yr, ".parquet")))

  # free memory before the next year
  rm(adf, odf, offense_arrestee, mdf, offense_arrestee_admin)
  gc()
}

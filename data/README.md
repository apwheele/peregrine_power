# Data

The raw data is NIBRS 2015–2024 from Jacob Kaplan's concatenated files: https://jacobdkaplan.com/datasets/

The administrative, offense, and arrestee segments from 2015–2024 are needed for this analysis, put them in these folders:

```
data/
  administrative/   nibrs_administrative_segment_{year}.parquet
  offense/          nibrs_offense_segment_{year}.parquet
  arrestee/         nibrs_arrestee_segment_{year}.parquet
```

The rest of `data/` is built by the scripts:

- `offense_level_clearance/` — `clearances.py` (or `r_scripts/clearances.R`)
- `agency_year_clearance.parquet`, `agency_month_clearance.parquet` — `agency_year_panel.py` (or `r_scripts/agency_year_panel.R`)
import glob
import os

import pandas as pd

in_dir = "data/offense_level_clearance"
out_path = "data/agency_year_clearance.parquet"

cols = ["ori", "state", "incident_date", "cleared", "exceptionally_cleared", "days_to_clear"]

# aggregate one year file at a time for memory's sake
panels = []
for f in sorted(glob.glob(f"{in_dir}/*.parquet")):
    print(f"processing {os.path.basename(f)}")
    df = pd.read_parquet(f, columns=cols)
    df["year"] = pd.to_datetime(df["incident_date"]).dt.year

    panels.append(
        df.groupby(["ori", "state", "year"], as_index=False)
          .agg(n_offenses=("cleared", "size"),
               n_cleared=("cleared", "sum"),
               n_exc_cleared=("exceptionally_cleared", "sum"),
               avg_days_to_clear=("days_to_clear", "mean")))

panel = pd.concat(panels, ignore_index=True)

# clearance rate = cleared by arrest / (total offenses - exceptionally cleared offenses)
panel["clearance_rate"] = panel["n_cleared"] / (panel["n_offenses"] - panel["n_exc_cleared"])

panel.to_parquet(out_path, index=False)
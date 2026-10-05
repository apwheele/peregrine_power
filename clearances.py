from pathlib import Path

import pandas as pd
import pyarrow as pa
import pyarrow.parquet as pq

# project root (equivalent of here())
here = Path(__file__).resolve().parent

# paths for arrest data
arrest_paths = sorted(str(p) for p in (here / "data" / "arrestee").glob("*parquet"))

# paths for offense data
offense_paths = sorted(str(p) for p in (here / "data" / "offense").glob("*parquet"))

# paths for admin data
admin_paths = sorted(str(p) for p in (here / "data" / "administrative").glob("*parquet"))

# output folder, one parquet file per year
out_dir = here / "data" / "offense_level_clearance"
out_dir.mkdir(exist_ok=True)

DATE_COLS = ["incident_date", "arrest_date", "exceptional_clearance_date"]


def year_path(paths, yr):
    return next(p for p in paths if p.endswith(f"_{yr}.parquet"))


def same_year(df):
    # drop prior-year incidents carried in the 2015-2016 files (incident year != file year in id)
    return df[df["incident_date"].str[:4] == df["unique_incident_id"].str[:4]]


# process one year at a time to limit memory use
for yr in range(2015, 2025):

    print(f"processing {yr}")

    # read in arrest data, keeping only needed cols, and format dates
    # then collapse instances with multiple arrests to the earliest one
    adf = pd.read_parquet(year_path(arrest_paths, yr),
                          columns=["unique_incident_id", "incident_date", "arrest_date"])
    adf = same_year(adf)
    adf = adf.assign(incident_date=pd.to_datetime(adf["incident_date"]),
                     arrest_date=pd.to_datetime(adf["arrest_date"]))
    adf = (adf.groupby("unique_incident_id", as_index=False)
              .agg(incident_date=("incident_date", "min"),
                   arrest_date=("arrest_date", "min")))

    # make a days to clearance var
    adf["days_to_clear"] = (adf["arrest_date"] - adf["incident_date"]).dt.days.astype(float)
    adf = adf[["unique_incident_id", "arrest_date", "days_to_clear"]]

    # read in offense data
    odf = pd.read_parquet(year_path(offense_paths, yr),
                          columns=["ori", "incident_date", "state", "incident_number",
                                   "ucr_offense_code", "offense_attempted_or_completed",
                                   "unique_incident_id"])
    odf = same_year(odf)
    odf = odf.assign(incident_date=pd.to_datetime(odf["incident_date"]))
    odf = odf.drop_duplicates(subset=["unique_incident_id", "ucr_offense_code"])

    # merge with arrests by incidentID
    offense_arrestee = odf.merge(adf, on="unique_incident_id", how="left",
                                 validate="many_to_one")

    # read in admin data, filtering to relevant rows and cols
    mdf = pd.read_parquet(year_path(admin_paths, yr),
                          columns=["unique_incident_id", "incident_date",
                                   "total_arrestee_segments", "cleared_exceptionally",
                                   "exceptional_clearance_date"])
    mdf = mdf[(mdf["total_arrestee_segments"] == 0)
              & mdf["cleared_exceptionally"].notna()
              & (mdf["cleared_exceptionally"] != "not applicable (not cleared exceptionally)")]
    mdf = same_year(mdf)
    mdf = mdf.assign(exceptional_clearance_date=pd.to_datetime(mdf["exceptional_clearance_date"]),
                     incident_date=pd.to_datetime(mdf["incident_date"]))
    mdf = mdf.drop_duplicates(subset="unique_incident_id")

    # create days to clear, condense cols
    mdf["days_to_ex_clear"] = (mdf["exceptional_clearance_date"]
                               - mdf["incident_date"]).dt.days.astype(float)
    mdf = mdf[["unique_incident_id", "exceptional_clearance_date", "days_to_ex_clear"]]

    # merge with arrest/offense data on incidentID
    # then build cleared, excpetionally cleared, and any cleared indicators
    offense_arrestee_admin = offense_arrestee.merge(mdf, on="unique_incident_id", how="left",
                                                    validate="many_to_one")
    offense_arrestee_admin["cleared"] = offense_arrestee_admin["arrest_date"].notna().astype(float)
    offense_arrestee_admin["exceptionally_cleared"] = (
        offense_arrestee_admin["exceptional_clearance_date"].notna().astype(float))
    offense_arrestee_admin["any_clear"] = (
        (offense_arrestee_admin["cleared"] == 1)
        | (offense_arrestee_admin["exceptionally_cleared"] == 1)).astype(float)

    # write dates as date
    table = pa.Table.from_pandas(offense_arrestee_admin, preserve_index=False)
    for i, field in enumerate(table.schema):
        if field.name in DATE_COLS:
            table = table.set_column(i, field.name, table[field.name].cast(pa.date32()))
        elif pa.types.is_large_string(field.type):
            table = table.set_column(i, field.name, table[field.name].cast(pa.string()))
    pq.write_table(table, out_dir / f"offense_level_clearance_{yr}.parquet")

    # free memory
    del adf, odf, offense_arrestee, mdf, offense_arrestee_admin, table

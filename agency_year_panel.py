import glob

import pandas as pd

# minimum denominator (offenses - exceptionally cleared) and months reported needed in a year
MIN_DENOM = 20
MIN_MONTHS = 12

# minimum reporting volume in a year (all offense types) as a share of the agency's busiest year,
# to drop years when an agency was only partially reporting to NIBRS (e.g. NYPD before 2023)
MIN_VOLUME_SHARE = 0.25

# offense codes to keep and their crime group
CRIME_GROUPS = {
    "murder/nonnegligent manslaughter": "homicide",
    "sex offenses - rape": "rape",
    "sex offenses - sodomy": "rape",
    "sex offenses - sexual assault with an object": "rape",
    "assault offenses - aggravated assault": "agg_assault",
    "assault offenses - simple assault": "simple_assault",
    "robbery": "robbery",
    "burglary/breaking and entering": "burglary",
    "motor vehicle theft": "mvt",
    "larceny/theft offenses - all other larceny": "larceny",
    "larceny/theft offenses - theft from motor vehicle": "larceny",
    "larceny/theft offenses - theft from building": "larceny",
    "larceny/theft offenses - theft of motor vehicle parts/accessories": "larceny",
    "larceny/theft offenses - pocket-picking": "larceny",
    "larceny/theft offenses - purse-snatching": "larceny",
    "larceny/theft offenses - theft from coin-operated machine or device": "larceny",
}

# FBI violent and property bins (simple assault is in neither)
BINS = {
    "homicide": "violent",
    "rape": "violent",
    "robbery": "violent",
    "agg_assault": "violent",
    "burglary": "property",
    "larceny": "property",
    "mvt": "property",
}

cols = ["ori", "state", "incident_date", "ucr_offense_code",
        "cleared", "exceptionally_cleared", "days_to_clear"]

aggs = dict(n_offenses=("cleared", "size"),
            n_cleared=("cleared", "sum"),
            n_exc_cleared=("exceptionally_cleared", "sum"),
            avg_days_to_clear=("days_to_clear", "mean"))

# one year file at a time
panels = []
month_panels = []
for f in sorted(glob.glob("data/offense_level_clearance/*.parquet")):
    print(f)
    df = pd.read_parquet(f, columns=cols)
    df["year"] = pd.to_datetime(df["incident_date"]).dt.year
    df["month"] = pd.to_datetime(df["incident_date"]).dt.month

    # months with any reported offense, and total offenses reported (all offense types)
    months = df.groupby(["ori", "year"], as_index=False).agg(n_months=("month", "nunique"),
                                                            n_all_offenses=("month", "size"))

    # selected crimes only, plus a second copy labeled with the violent/property bin
    df["crime"] = df["ucr_offense_code"].map(CRIME_GROUPS)
    df = df.dropna(subset=["crime"])
    bins = df.assign(crime=df["crime"].map(BINS)).dropna(subset=["crime"])
    df = pd.concat([df, bins])

    agg = df.groupby(["ori", "state", "year", "crime"], as_index=False).agg(**aggs)
    panels.append(agg.merge(months, on=["ori", "year"]))

    month_panels.append(df.groupby(["ori", "year", "month", "crime"], as_index=False).agg(**aggs))

panel = pd.concat(panels)
panel["denom"] = panel["n_offenses"] - panel["n_exc_cleared"]
panel["clear_share"] = panel["n_cleared"] / panel["denom"]
panel["agency_id"] = panel.groupby("ori").ngroup() + 1
panel["volume_share"] = panel["n_all_offenses"] / panel.groupby("ori")["n_all_offenses"].transform("max")


# earliest year from which every year through 2024 meets the minimums
def first_full_year(years):
    years = set(years)
    y = 2024
    while y in years:
        y -= 1
    if y == 2024:
        return None
    return y + 1


ok = panel[(panel["denom"] >= MIN_DENOM) & (panel["n_months"] >= MIN_MONTHS)
           & (panel["volume_share"] >= MIN_VOLUME_SHARE)]
first_full = ok.groupby(["ori", "crime"])["year"].apply(first_full_year)
first_full = first_full.rename("first_full_year").reset_index()

panel = panel.merge(first_full, on=["ori", "crime"], how="left")
panel = panel.sort_values(["crime", "agency_id", "year"])
panel.to_parquet("data/agency_year_clearance.parquet", index=False)

# balanced panel starting in year s: panel[(panel["first_full_year"] <= s) & (panel["year"] >= s)]
for s in [2015, 2017, 2019, 2021]:
    print(s, first_full[first_full["first_full_year"] <= s].groupby("crime").size().to_dict())


# monthly panel: agency x crime pairs with a first_full_year, every month from that year on
# (months with no offenses are filled with zeros)
month_panel = pd.concat(month_panels)

all_months = pd.DataFrame([(y, m) for y in range(2015, 2025) for m in range(1, 13)],
                          columns=["year", "month"])
grid = first_full.dropna().merge(all_months, how="cross")
grid = grid[grid["year"] >= grid["first_full_year"]]
grid = grid.merge(panel[["ori", "state", "agency_id"]].drop_duplicates(), on="ori")

month_panel = grid.merge(month_panel, on=["ori", "year", "month", "crime"], how="left")
month_panel[["n_offenses", "n_cleared", "n_exc_cleared"]] = (
    month_panel[["n_offenses", "n_cleared", "n_exc_cleared"]].fillna(0))
month_panel["denom"] = month_panel["n_offenses"] - month_panel["n_exc_cleared"]
month_panel["clear_share"] = month_panel["n_cleared"] / month_panel["denom"]  # NaN if denom is 0
month_panel["month_id"] = (month_panel["year"] - 2015) * 12 + month_panel["month"]  # 1 = Jan 2015

month_panel = month_panel.sort_values(["crime", "agency_id", "month_id"])
month_panel.to_parquet("data/agency_month_clearance.parquet", index=False)

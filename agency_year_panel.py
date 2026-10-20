import glob

import pandas as pd

# minimum denominator (offenses - exceptionally cleared) and months reported needed in a year
MIN_DENOM = 20
MIN_MONTHS = 12

# offense codes to keep and their crime group
CRIME_GROUPS = {
    "murder/nonnegligent manslaughter": "homicide",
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

cols = ["ori", "state", "incident_date", "ucr_offense_code",
        "cleared", "exceptionally_cleared", "days_to_clear"]

# one year file at a time
panels = []
for f in sorted(glob.glob("data/offense_level_clearance/*.parquet")):
    print(f)
    df = pd.read_parquet(f, columns=cols)
    df["year"] = pd.to_datetime(df["incident_date"]).dt.year
    df["month"] = pd.to_datetime(df["incident_date"]).dt.month

    # months with any reported offense
    months = df.groupby(["ori", "year"], as_index=False)["month"].nunique()
    months = months.rename(columns={"month": "n_months"})

    # selected crimes only
    df["crime"] = df["ucr_offense_code"].map(CRIME_GROUPS)
    df = df.dropna(subset=["crime"])

    agg = df.groupby(["ori", "state", "year", "crime"], as_index=False).agg(
        n_offenses=("cleared", "size"),
        n_cleared=("cleared", "sum"),
        n_exc_cleared=("exceptionally_cleared", "sum"),
        avg_days_to_clear=("days_to_clear", "mean"))

    panels.append(agg.merge(months, on=["ori", "year"]))

panel = pd.concat(panels)
panel["denom"] = panel["n_offenses"] - panel["n_exc_cleared"]
panel["clear_share"] = panel["n_cleared"] / panel["denom"]
panel["agency_id"] = panel.groupby("ori").ngroup() + 1


# earliest year from which every year through 2024 meets the minimums
def first_full_year(years):
    years = set(years)
    y = 2024
    while y in years:
        y -= 1
    if y == 2024:
        return None
    return y + 1


ok = panel[(panel["denom"] >= MIN_DENOM) & (panel["n_months"] >= MIN_MONTHS)]
first_full = ok.groupby(["ori", "crime"])["year"].apply(first_full_year)
first_full = first_full.rename("first_full_year").reset_index()

panel = panel.merge(first_full, on=["ori", "crime"], how="left")
panel = panel.sort_values(["crime", "agency_id", "year"])
panel.to_parquet("data/agency_year_clearance.parquet", index=False)

# balanced panel starting in year s: panel[(panel["first_full_year"] <= s) & (panel["year"] >= s)]
for s in [2015, 2017, 2019, 2021]:
    print(s, first_full[first_full["first_full_year"] <= s].groupby("crime").size().to_dict())

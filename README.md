The ignored data folder houses the administrative, arrestee, and offense segments from nibrs 2015-2024.

The `clearances.py` file reads in the data year by year, and merges arrests, offenses, and administrative segments to create a cleared indicator, exceptionally cleared indicator, and a time to clearance variable. For offenses with multiple arrests, the first arrest is considered the cleared date.

`agency_year_panel.py` builds agency X year clearance rates by offense

`power_sim.R` uses `staggeredpower` to run power analyses on Peregrine adoption's effects on clearances and crime counts.

## Power Analysis Results

Peregrine adoption simulated power analysis. Staggered DiD, imputation estimator.

Power analyses investigated individual index crimes and violent/property bins, at the monthly/yearly level, in proportion of incidents cleared, raw N incidents cleared, raw N offenses (crime counts), and log(N offenses + 1) form. Clearance outcomes simulate an increase; crime counts simulate a reduction. This power analysis starts in 2019 in order to increase the N agencies that are usable in the data (~1500). Starting in 2015 would result in ~500 fewer agencies and likely harm statistical power more than extra time periods would help. The runs iterate over K-adopting agencies per year (5, 10, 25), and effect size in terms of percentage (1, 3, 5).


### Clearance share

Smallest effect size that is powered across models. Dash means none.


| Crime | Yearly K=5 | Yearly K=10 | Yearly K=25 | Monthly K=5 | Monthly K=10 | Monthly K=25 |
|---|---|---|---|---|---|---|
| Violent (all) | 5% | 5% | 3% | — | 5% | 3% |
| Aggravated assault | 5% | 5% | 3% | 5% | 5% | 3% |
| Robbery | — | — | — | — | — | — |
| Rape | — | — | — | — | — | — |
| Simple assault | 5% | 3% | 3% | 5% | 5% | 3% |
| Property (all) | — | — | — | — | — | — |
| Burglary | — | — | — | — | — | — |
| Larceny | — | — | — | — | — | — |
| Motor vehicle theft | — | — | — | — | — | — |

### Cleared offenses (count)

Smallest effect size that is powered across models. Dash means none.

| Crime | Yearly K=5 | Yearly K=10 | Yearly K=25 | Monthly K=5 | Monthly K=10 | Monthly K=25 |
|---|---|---|---|---|---|---|
| Violent (all) | — | — | 5% | — | — | 5% |
| Aggravated assault | — | — | 5% | — | — | 5% |
| Robbery | — | — | — | — | — | — |
| Rape | — | — | — | — | — | — |
| Simple assault | — | 5% | 3% | — | 5% | 5% |
| Property (all) | — | — | 3% | — | — | 3% |
| Burglary | — | — | — | — | — | — |
| Larceny | — | — | 5% | — | — | 5% |
| Motor vehicle theft | — | — | — | — | — | — |

### Offenses (crime count reduction)

Smallest effect size that is powered across models. Dash means none.

| Crime | Yearly K=5 | Yearly K=10 | Yearly K=25 | Monthly K=5 | Monthly K=10 | Monthly K=25 |
|---|---|---|---|---|---|---|
| Violent (all) | — | — | 5% | — | — | — |
| Aggravated assault | — | 5% | 5% | — | — | 5% |
| Robbery | — | — | — | — | — | — |
| Rape | — | 5% | 5% | — | — | 5% |
| Simple assault | — | 5% | 3% | — | 5% | 3% |
| Property (all) | — | — | — | — | — | — |
| Burglary | — | — | — | — | — | — |
| Larceny | — | — | — | — | — | — |
| Motor vehicle theft | — | — | — | — | — | — |

### Log offenses (log(crime count + 1) reduction)

Smallest effect size that is powered across models. Dash means none.

| Crime | Yearly K=5 | Yearly K=10 | Yearly K=25 | Monthly K=5 | Monthly K=10 | Monthly K=25 |
|---|---|---|---|---|---|---|
| Violent (all) | — | — | 5% | — | 5% | 3% |
| Aggravated assault | — | — | 5% | — | 5% | 3% |
| Robbery | — | — | 5% | — | 5% | 5% |
| Rape | — | — | 5% | — | 5% | 5% |
| Simple assault | — | — | 5% | 5% | 5% | 3% |
| Property (all) | — | — | 5% | 5% | 5% | 3% |
| Burglary | — | — | 5% | — | 5% | 3% |
| Larceny | — | — | 5% | 5% | 5% | 3% |
| Motor vehicle theft | — | — | — | — | 5% | 5% |

### Violent and property, yearly

![Power curves, violent and property, yearly](output/power_curves_year_violent_property.png)

### Violent and property, monthly

![Power curves, violent and property, monthly](output/power_curves_month_violent_property.png)

### Clearance share, yearly

![Power curves, clearance share, yearly](output/power_curves_year_clear_share.png)

### Clearance share, monthly

![Power curves, clearance share, monthly](output/power_curves_month_clear_share.png)

### Cleared offenses, yearly

![Power curves, cleared offenses, yearly](output/power_curves_year_n_cleared.png)

### Cleared offenses, monthly

![Power curves, cleared offenses, monthly](output/power_curves_month_n_cleared.png)

### Offenses, yearly

![Power curves, offenses, yearly](output/power_curves_year_n_offenses.png)

### Offenses, monthly

![Power curves, offenses, monthly](output/power_curves_month_n_offenses.png)

### Log offenses, yearly

![Power curves, log offenses, yearly](output/power_curves_year_log_offenses.png)

### Log offenses, monthly

![Power curves, log offenses, monthly](output/power_curves_month_log_offenses.png)

The ignored data folder houses the administrative, arrestee, and offense segments from nibrs 2015-2024.

The clearances.py file reads in the data year by year, and merges arrests, offenses, and administrative segments to create a cleared indicator, exceptionally cleared indicator, and a time to clearance variable. For offenses with multiple arrests, the first arrest is considered the cleared date.

agency_year_panel.py builds agency X year clearance rates by offense

power_sim.R conducts the K agencies power analysis at 1%, 5%, and 10% effect sizes across 5, 10, and 25 adopters per year, across crime types. Homicide is excluded because of its infrequent occurrence. There is a slim to non-existent chance that effects within homicide alone will be detectable.
The ignored data folder houses the administrative, arrestee, and offense segments from nibrs 2015-2024.

The clearances.py file reads in the data year by year, and merges arrests, offenses, and administrative segments to create a cleared indicator, exceptionally cleared indicator, and a time to clearance variable. For offenses with multiple arrests, the first arrest is considered the cleared date.

For futher analyses of clearance rate changes, exceptional clearances might need to be excluded entirely.
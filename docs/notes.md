# Notes

## Loading

- The load stops if the appointments or referrals extract is more than 10% smaller than the warehouse, or more than 1% of either is rejected.
- A patient who moves house or changes GP gets a new version, so old appointments keep the old details. The sample has only one patient file, so only the tests show this.

## Tests

They run at the end of `run-all.ps1`. They compare the waits and appointments with the monthly counts published with the data, and try repeat loads and loads that should fail.

## The result

- Of the 855 flagged waits, 262 got their first appointment after September 2025.
- The sample starts in July 2022, so part of the rise in long waits is the sample filling up.

## Options

You can add these to `run-all.ps1`:

- `-NightlyJob` creates the SQL Agent job that loads the warehouse at 02:00. The date is fixed, because the sample stops in March 2026.
- `-Server <name>` uses another server. The certificate isn't checked, so only use one you trust.

# Understanding usage estimates

Choose **Overview → Usage**, an account, a period and a series. The calendar presets use your Mac's time zone. A custom range includes both dates. Choosing a daily, weekly or monthly chart bucket takes the last observation per account in that bucket. Trend calculations always use the original samples in the selected period.

## Heatmap

Rows represent local weekdays, columns represent local hours. Hover or click for the selected cell total. For eligible series the app measures decreases in remaining capacity or increases in cumulative monthly API spend. It assigns each difference to the later observation's hour. Only adjacent observations for the same account, source, series, limit and reset can contribute. Pairs more than one hour apart, replenishments and known reset boundaries are excluded. A gray cell has no comparable data. The peak hour is the largest sum across weekdays.

Changes reflect polling, rounding and provider delays. A delayed charge can appear later than the request that incurred it. A percent change represents percentage points. Compare all combines eligible changes across accounts for the selected series. Select one account to see its pattern. Where a series contains only observations such as individual token snapshots, the display explicitly switches to reading frequency. Sample frequency is not a measure of consumption.

## Forecasts

Select a single account. The app fits a line to changes over elapsed time in the latest uninterrupted sequence. The hourly rate uses the fitted slope. The daily average scales observed net change to 24 hours. Projection starts at the last actual reading. It assumes the recent pace continues and excludes future top-ups, corrections and changes in demand.

- Quota estimates require a known upcoming reset, positive remaining capacity, three comparable observations over at least ten minutes and a latest reading within an hour. At most seven days of samples are considered. Remaining capacity is estimated for the earlier of 24 hours from now or reset. An exhaustion time appears only if it falls between now and reset.
- Monthly API cost estimates require at least three comparable readings spanning a day in the current UTC month. The latest must be no more than a day old. The projected total is also shown in Spending. A zero or declining slope suppresses the forecast.
- Sparse or changing data may leave a forecast unavailable. No historical usage is added to the database by the forecasting system.

The background SQLite reader scans the selected range and keeps the series names and observations for the chosen series. If a series is unavailable, the first name in alphabetical order becomes the fallback. A linked profile includes its own history and matching source observations. Switching series rereads the date range, so larger ranges take longer. A single large series can still use substantial memory.

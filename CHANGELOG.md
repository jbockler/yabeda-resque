## [Unreleased]
- **Breaking:** require resque 3.x; resque 2.x is no longer supported
- **Breaking:** `jobs_delayed` now requires resque-scheduler >= 5.0.1, loaded via `require "resque-scheduler"`. Otherwise the metric is no longer exported, so alerts on `resque_jobs_delayed` stop firing, and a warning is printed when Yabeda is configured
- **Breaking:** remove `Yabeda::Resque.count_all_scheduled_jobs_pipelined`; it moved upstream into resque-scheduler 5.0.1 as `Resque.count_all_scheduled_jobs`
- Add `Yabeda::Resque.ensure_supported_scheduler!` to fail at boot instead of only warning

## [1.3.0] - 2026-05-11
- Improve Performance of delayed job counting (#1, by @top-sigrid)

## [1.2.0] - 2025-05-16
- Add jobs_processing_oldest_age metric with unit as config option

## [1.1.0] - 2025-02-14
- Fix: queue_sizes metric not being exported

## [1.0.0] - 2025-02-14
- Add queue_size metric
- Add jobs_delayed metric for resque-scheduler

## [0.1.0] - 2025-02-13
- Add jobs_pending metric
- Add jobs_processed metric
- Add jobs_failed metric
- Add workers_total metric
- Add workers_working metric

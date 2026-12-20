## [Unreleased]
- Support resque 3.x (requirement widened to `>= 2, < 4`); no API or metric changes
- **Breaking:** the `jobs_delayed` metric requires resque-scheduler >= 5.0.1, loaded via `require "resque-scheduler"`; with an older or partly loaded resque-scheduler it is skipped and a warning is printed when Yabeda is configured
- **Breaking:** remove `Yabeda::Resque.count_all_scheduled_jobs_pipelined`; use resque-scheduler's `Resque.count_all_scheduled_jobs` instead
- Count delayed jobs with resque-scheduler's own `count_all_scheduled_jobs`, which is pipelined since 5.0.1
- Add `Yabeda::Resque.ensure_supported_scheduler!`, which raises `Yabeda::Resque::UnsupportedSchedulerError` for an unsupported resque-scheduler, for apps that prefer to fail at boot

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

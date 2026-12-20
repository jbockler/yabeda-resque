# frozen_string_literal: true

require_relative "resque/version"

require "yabeda"
require "resque"

module Yabeda
  module Resque
    class UnsupportedSchedulerError < StandardError; end

    # Older versions count delayed jobs with one sequential LLEN per timestamp,
    # which is too slow to run on every collect when there are many timestamps.
    MINIMUM_SCHEDULER_VERSION = "5.0.1"

    class << self
      DEFAULT_CONFIG = {
        jobs_processing_oldest_age_unit: nil
      }.freeze

      def monitor_delayed?
        defined?(::Resque::Scheduler)
      end

      # install! only warns about an unsupported resque-scheduler; call this to fail boot instead.
      def ensure_supported_scheduler!
        return unless monitor_delayed?

        unless defined?(::Resque::Scheduler::VERSION)
          raise UnsupportedSchedulerError,
            "the resque-scheduler version is unknown; load it with `require \"resque-scheduler\"`"
        end

        version = ::Resque::Scheduler::VERSION.to_s
        unless Gem::Version.correct?(version) && Gem::Version.new(version) >= Gem::Version.new(MINIMUM_SCHEDULER_VERSION)
          raise UnsupportedSchedulerError,
            "resque-scheduler >= #{MINIMUM_SCHEDULER_VERSION} is required, found #{version}"
        end

        unless ::Resque.respond_to?(:count_all_scheduled_jobs)
          raise UnsupportedSchedulerError,
            "Resque.count_all_scheduled_jobs is unavailable; load resque-scheduler with " \
            "`require \"resque-scheduler\"`, as `require \"resque/scheduler\"` alone does not add it"
        end
      end

      # @api private: public only because the Yabeda.configure block in install! calls it.
      def report_delayed_jobs?
        return false unless monitor_delayed?

        ensure_supported_scheduler!
        true
      rescue UnsupportedSchedulerError => e
        warn "yabeda-resque: not reporting resque_jobs_delayed: #{e.message}"
        false
      end

      def jobs_processing_oldest_age(config)
        oldest_timestamp = ::Resque.working.map { |worker| worker.job(false)["run_at"] }.min
        return 0 if oldest_timestamp.nil?
        age_in_seconds = (Time.now - Time.parse(oldest_timestamp)).to_i
        return 0 if age_in_seconds < 0

        unit = config[:jobs_processing_oldest_age_unit]
        case unit
        when :seconds
          age_in_seconds
        when :minutes
          age_in_seconds / 60.0
        when :hours
          age_in_seconds / 3600.0
        when :days
          age_in_seconds / 86_400.0
        else
          raise ArgumentError, "Unsupported time unit: #{unit.inspect}"
        end
      end

      def install!(**config)
        config = DEFAULT_CONFIG.merge(config)

        Yabeda.configure do
          # Decided here rather than at the top of install!, because this block may be
          # deferred until Yabeda.configure!, by which time resque-scheduler may have been loaded.
          report_delayed_jobs = ::Yabeda::Resque.report_delayed_jobs?

          group :resque do
            default_options = {aggregation: :most_recent}
            gauge :jobs_pending, **default_options, comment: "Number of pending jobs"
            gauge :jobs_processed, **default_options, comment: "Number of processed jobs"
            gauge :jobs_failed, **default_options, comment: "Number of failed jobs"

            if config[:jobs_processing_oldest_age_unit]
              gauge :jobs_processing_oldest_age, **default_options, comment: "How long the longest processing job has been running in #{config[:jobs_processing_oldest_age_unit]}"
            end

            gauge :queue_sizes, tags: %i[queue], **default_options, comment: "Number of jobs in a specific queue"

            gauge :workers_total, **default_options, comment: "Number of workers"
            gauge :workers_working, **default_options, comment: "Number of workers busy"

            if report_delayed_jobs
              gauge :jobs_delayed, **default_options, comment: "Number of delayed jobs"
            end
          end

          collect do
            resque_info = ::Resque.info
            resque.jobs_failed.set({}, resque_info[:failed])
            resque.jobs_pending.set({}, resque_info[:pending])
            resque.jobs_processed.set({}, resque_info[:processed])

            if config[:jobs_processing_oldest_age_unit]
              value = ::Yabeda::Resque.jobs_processing_oldest_age(config)
              resque.jobs_processing_oldest_age.set({}, value)
            end

            if report_delayed_jobs
              resque.jobs_delayed.set({}, ::Resque.count_all_scheduled_jobs)
            end

            ::Resque.queue_sizes.each do |queue, size|
              resque.queue_sizes.set({queue: queue}, size)
            end

            resque.workers_total.set({}, resque_info[:workers])
            resque.workers_working.set({}, resque_info[:working])
          end
        end
      end
    end
  end
end

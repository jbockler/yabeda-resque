# frozen_string_literal: true

RSpec.describe Yabeda::Resque do
  around(:each) do |example|
    Yabeda::Resque.install!
    Resque.redis = MockRedis.new
    # Resque::Stat memoizes its own data_store, so it would keep the previous
    # example's MockRedis unless it is re-pointed explicitly.
    Resque::Stat.data_store = Resque.redis
    original_inline = Resque.inline

    example.run

    Timecop.unfreeze
    Resque.inline = original_inline
  end

  it "has a version number" do
    expect(Yabeda::Resque::VERSION).not_to be nil
  end

  context "when job is enqueued" do
    it "increments enqueued job counter" do
      Resque.enqueue(DefaultJob)
      expect { Yabeda.collect! }.to \
        update_yabeda_gauge(Yabeda.resque.jobs_pending)
        .with(1)
    end

    it "increments queue size" do
      Resque.enqueue(DefaultJob)
      expect { Yabeda.collect! }.to \
        update_yabeda_gauge(Yabeda.resque.queue_sizes)
        .with_tags({queue: "default"})
        .with(1)
    end

    context "when other queue is used" do
      it "increments queue size for other queue" do
        Resque.enqueue_to(:other, DefaultJob)
        expect { Yabeda.collect! }.to \
          update_yabeda_gauge(Yabeda.resque.queue_sizes)
          .with_tags({queue: "other"})
          .with(1)
      end
    end
  end

  context "when job is processed" do
    it "increments successful job counter" do
      Resque::Stat.incr(:processed, 1)

      expect { Yabeda.collect! }.to \
        update_yabeda_gauge(Yabeda.resque.jobs_processed)
        .with(1)
    end
  end

  context "when a job is being worked on" do
    # Whole seconds: working_on records run_at with second precision, so a
    # fractional start_time would make the expected ages drift.
    let(:start_time) { Time.at(Time.now.to_i).utc }

    before(:each) do
      # Distinct queues on purpose: Worker#id is host:pid:queues, so identical
      # queues would collapse all three into a single registration.
      # Oldest in the middle: the worker set comes back in no guaranteed order,
      # and an oldest worker at either end would let .first or .last pass for .min.
      [0, 75, 60].each_with_index do |seconds_ago, index|
        Timecop.freeze(start_time - seconds_ago)
        worker = Resque::Worker.new("worker_#{index}")
        worker.register_worker
        worker.working_on(Resque::Job.new(:default, {"class" => "DefaultJob", "args" => []}))
      end
    end

    context "when configured to measure in seconds" do
      before(:each) do
        Yabeda::Resque.install!(jobs_processing_oldest_age_unit: :seconds)
      end

      it "increments the jobs_processing_oldest_age" do
        Timecop.freeze(start_time)
        expect { Yabeda.collect! }.to \
          update_yabeda_gauge(Yabeda.resque.jobs_processing_oldest_age)
          .with(75)

        Timecop.travel(15)
        expect { Yabeda.collect! }.to \
          update_yabeda_gauge(Yabeda.resque.jobs_processing_oldest_age)
          .with(90)
      end
    end

    context "when configured to measure in minutes" do
      before(:each) do
        Yabeda::Resque.install!(jobs_processing_oldest_age_unit: :minutes)
      end

      it "increments the jobs_processing_oldest_age" do
        Timecop.freeze(start_time)
        expect { Yabeda.collect! }.to \
          update_yabeda_gauge(Yabeda.resque.jobs_processing_oldest_age)
          .with(1.25)

        Timecop.travel(15)
        expect { Yabeda.collect! }.to \
          update_yabeda_gauge(Yabeda.resque.jobs_processing_oldest_age)
          .with(1.5)
      end
    end

    context "when configured to measure in hours" do
      before(:each) do
        Yabeda::Resque.install!(jobs_processing_oldest_age_unit: :hours)
      end

      it "increments the jobs_processing_oldest_age" do
        Timecop.freeze(start_time + 3600 - 75)
        expect { Yabeda.collect! }.to \
          update_yabeda_gauge(Yabeda.resque.jobs_processing_oldest_age).with(1)

        Timecop.travel(3600 * 1.5)
        expect { Yabeda.collect! }.to \
          update_yabeda_gauge(Yabeda.resque.jobs_processing_oldest_age)
          .with(2.5)
      end
    end

    context "when configured to measure in days" do
      before(:each) do
        Yabeda::Resque.install!(jobs_processing_oldest_age_unit: :days)
      end

      it "increments the jobs_processing_oldest_age" do
        # 1 day later, but ignore the 75 seconds to get clean values
        Timecop.freeze(Time.at(start_time + (24 * 60 * 60) - 75))
        expect { Yabeda.collect! }.to \
          update_yabeda_gauge(Yabeda.resque.jobs_processing_oldest_age)
          .with(1)

        Timecop.travel(24 * 60 * 60 * 1.5)
        expect { Yabeda.collect! }.to \
          update_yabeda_gauge(Yabeda.resque.jobs_processing_oldest_age)
          .with(2.5)
      end
    end
  end

  context "when a job fails" do
    it "increments failed job counter" do
      worker = Resque::Worker.new(:default)
      worker.register_worker
      Resque::Failure.create(
        exception: RuntimeError.new("I'm a failure"),
        worker: worker,
        queue: :default,
        payload: {"class" => "FailJob", "args" => []}
      )

      expect { Yabeda.collect! }.to \
        update_yabeda_gauge(Yabeda.resque.jobs_failed)
        .with(1)
    end
  end

  context "when a job is delayed" do
    it "increments delayed job counter" do
      Resque.enqueue_in(1, DefaultJob)
      expect { Yabeda.collect! }.to \
        update_yabeda_gauge(Yabeda.resque.jobs_delayed)
        .with(1)
    end

    it "counts delayed jobs across multiple timestamps" do
      Resque.enqueue_at(Time.now + 60, DefaultJob)
      Resque.enqueue_at(Time.now + 60, OtherQueueJob)
      Resque.enqueue_at(Time.now + 120, DefaultJob)
      expect { Yabeda.collect! }.to \
        update_yabeda_gauge(Yabeda.resque.jobs_delayed)
        .with(3)
    end

    it "reports 0 when no jobs are delayed" do
      expect { Yabeda.collect! }.to \
        update_yabeda_gauge(Yabeda.resque.jobs_delayed)
        .with(0)
    end
  end

  context "workers" do
    it "collects workers count" do
      Resque::Worker.new(:default).register_worker

      expect { Yabeda.collect! }.to \
        update_yabeda_gauge(Yabeda.resque.workers_total)
        .with(1)
        .and update_yabeda_gauge(Yabeda.resque.workers_working)
        .with(0)
    end
  end

  describe ".ensure_supported_scheduler!" do
    it "raises when resque-scheduler is older than 5.0.1" do
      stub_const("Resque::Scheduler::VERSION", "5.0.0")
      expect { Yabeda::Resque.ensure_supported_scheduler! }.to \
        raise_error(Yabeda::Resque::UnsupportedSchedulerError, /found 5\.0\.0/)
    end

    it "raises for prereleases of 5.0.1, which may predate pipelined counting" do
      stub_const("Resque::Scheduler::VERSION", "5.0.1.rc1")
      expect { Yabeda::Resque.ensure_supported_scheduler! }.to \
        raise_error(Yabeda::Resque::UnsupportedSchedulerError, /found 5\.0\.1\.rc1/)
    end

    it "accepts resque-scheduler 5.0.1" do
      stub_const("Resque::Scheduler::VERSION", "5.0.1")
      expect { Yabeda::Resque.ensure_supported_scheduler! }.not_to raise_error
    end

    it "accepts newer versions, compared as versions rather than strings" do
      stub_const("Resque::Scheduler::VERSION", "10.0.0")
      expect { Yabeda::Resque.ensure_supported_scheduler! }.not_to raise_error
    end

    it "raises instead of ArgumentError for a malformed version" do
      stub_const("Resque::Scheduler::VERSION", "unknown")
      expect { Yabeda::Resque.ensure_supported_scheduler! }.to \
        raise_error(Yabeda::Resque::UnsupportedSchedulerError, /found unknown/)
    end

    it "raises instead of NameError when Resque::Scheduler has no VERSION" do
      hide_const("Resque::Scheduler::VERSION")
      expect { Yabeda::Resque.ensure_supported_scheduler! }.to \
        raise_error(Yabeda::Resque::UnsupportedSchedulerError, /version is unknown/)
    end

    it "raises naming the missing method when Resque was not extended by resque-scheduler" do
      allow(Resque).to receive(:respond_to?).and_call_original
      allow(Resque).to receive(:respond_to?).with(:count_all_scheduled_jobs).and_return(false)
      expect { Yabeda::Resque.ensure_supported_scheduler! }.to \
        raise_error(Yabeda::Resque::UnsupportedSchedulerError, /count_all_scheduled_jobs is unavailable/)
    end

    it "passes when resque-scheduler is not loaded" do
      hide_const("Resque::Scheduler")
      expect { Yabeda::Resque.ensure_supported_scheduler! }.not_to raise_error
    end
  end

  describe ".install!" do
    # Starts from an unconfigured Yabeda, as a host app does, so the configure
    # block is deferred until Yabeda.configure! instead of running inside install!.
    around(:each) do |example|
      Yabeda.reset!
      Yabeda.register_adapter(:test, Yabeda::TestAdapter.instance)
      example.run
    ensure
      Yabeda.reset!
      Yabeda.register_adapter(:test, Yabeda::TestAdapter.instance)
      Yabeda.configure!
    end

    it "reports delayed jobs with a supported resque-scheduler" do
      Yabeda::Resque.install!
      Yabeda.configure!
      Resque.enqueue_in(60, DefaultJob)

      expect { Yabeda.collect! }.to \
        update_yabeda_gauge(Yabeda.resque.jobs_delayed).with(1)
    end

    context "with an unsupported resque-scheduler" do
      before(:each) { stub_const("Resque::Scheduler::VERSION", "5.0.0") }

      it "checks when Yabeda is configured, not when install! is called" do
        expect { Yabeda::Resque.install! }.not_to output.to_stderr
        expect { Yabeda.configure! }.to \
          output(/not reporting resque_jobs_delayed: .*found 5\.0\.0/).to_stderr
      end

      it "skips jobs_delayed and still reports the other metrics" do
        Yabeda::Resque.install!
        expect { Yabeda.configure! }.to output(/not reporting resque_jobs_delayed/).to_stderr
        Resque.enqueue(DefaultJob)

        expect(Yabeda.resque).not_to respond_to(:jobs_delayed)
        expect { Yabeda.collect! }.to \
          update_yabeda_gauge(Yabeda.resque.jobs_pending).with(1)
      end

      it "warns only once, at configure time, not on every collect" do
        Yabeda::Resque.install!
        expect { Yabeda.configure! }.to output.to_stderr

        expect { Yabeda.collect! }.not_to output.to_stderr
      end
    end

    it "skips jobs_delayed and never counts when Resque lacks count_all_scheduled_jobs" do
      allow(Resque).to receive(:respond_to?).and_call_original
      allow(Resque).to receive(:respond_to?).with(:count_all_scheduled_jobs).and_return(false)
      expect(Resque).not_to receive(:count_all_scheduled_jobs)
      Yabeda::Resque.install!

      expect { Yabeda.configure! }.to \
        output(/count_all_scheduled_jobs is unavailable/).to_stderr
      expect(Yabeda.resque).not_to respond_to(:jobs_delayed)
      expect { Yabeda.collect! }.to \
        update_yabeda_gauge(Yabeda.resque.jobs_pending).with(0)
    end

    it "skips the scheduler check when resque-scheduler is not loaded" do
      hide_const("Resque::Scheduler")
      expect(Resque).not_to receive(:count_all_scheduled_jobs)
      Yabeda::Resque.install!

      expect { Yabeda.configure! }.not_to output.to_stderr
      expect(Yabeda.resque).not_to respond_to(:jobs_delayed)
      expect { Yabeda.collect! }.to \
        update_yabeda_gauge(Yabeda.resque.jobs_pending).with(0)
    end
  end

  describe ".jobs_processing_oldest_age" do
    before(:each) do
      # A busy worker is required: with none, the method returns 0 before
      # reaching the unit lookup, and the example would pass either way.
      worker = Resque::Worker.new(:default)
      worker.register_worker
      worker.working_on(Resque::Job.new(:default, {"class" => "DefaultJob", "args" => []}))
    end

    it "raises an ArgumentError naming an unsupported unit" do
      expect { Yabeda::Resque.jobs_processing_oldest_age(jobs_processing_oldest_age_unit: :weeks) }.to \
        raise_error(ArgumentError, /Unsupported time unit: :weeks/)
    end
  end
end

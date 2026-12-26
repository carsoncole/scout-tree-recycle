class ApplicationJob < ActiveJob::Base
  # Automatically retry jobs that encountered a deadlock
  # retry_on ActiveRecord::Deadlocked

  # Most jobs are safe to ignore if the underlying records are no longer available
  # discard_on ActiveJob::DeserializationError

  # How many deliveries to insert into SQLite before releasing its write lock.
  # A whole batch in one transaction keeps the lock while Solid Queue dispatches
  # every row. Small slices leave room for the worker and for checkpoints.
  EMAIL_ENQUEUE_SLICE = 10

  # Pause between those slices in production, so a checkpoint can finish and a
  # web request can take the lock. Tests and development skip it.
  EMAIL_ENQUEUE_PAUSE = 1

  # Inserts deliveries in short transactions. Safe to run again after a
  # partial failure: a contact already marked sent is skipped at delivery.
  def deliver_all_later_in_slices(deliveries)
    deliveries.each_slice(EMAIL_ENQUEUE_SLICE).with_index do |slice, index|
      sleep(EMAIL_ENQUEUE_PAUSE) if index.positive? && Rails.env.production?
      ActionMailer.deliver_all_later(slice)
    end
  end

  around_perform do |_job, block|
    Setting.instance&.apply_phone_default_country!
    zone_name = Setting.instance&.time_zone
    zone = ActiveSupport::TimeZone[zone_name] if zone_name.present?
    zone ? Time.use_zone(zone, &block) : block.call
  end
end

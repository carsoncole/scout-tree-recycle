require "test_helper"

# Delivers one marketing email and then pauses, so a queued batch is spread
# out instead of hitting the mail provider all at once.
class MarketingMailDeliveryJobTest < ActiveJob::TestCase
  include ActionMailer::TestHelper

  setup do
    configure_email!
    @contact = contacts(:full)
  end

  test "delivers the email and then pauses for the configured interval" do
    Setting.instance.update!(email_send_interval: 0.5)

    sleeps = perform_and_capture_sleeps

    assert_equal [ 0.5 ], sleeps
  end

  test "does not pause when the interval is zero" do
    Setting.instance.update!(email_send_interval: 0)

    sleeps = perform_and_capture_sleeps

    assert_empty sleeps
  end

  test "does not pause when the stored interval is missing" do
    Setting.instance.update_columns(email_send_interval: nil)

    sleeps = perform_and_capture_sleeps

    assert_empty sleeps
  end

  test "only one outbound email runs at a time" do
    [ ActionMailer::MailDeliveryJob, MarketingMailDeliveryJob ].each do |job_class|
      assert_equal 1, job_class.concurrency_limit
      assert_equal "outbound_email", job_class.concurrency_key
      assert_equal(-1, job_class.priority)
    end
  end

  test "requeues when the SMTP connection times out" do
    assert_requeues_after_delivery_error Net::OpenTimeout.new("execution expired")
  end

  test "requeues when the SMTP server stops reading" do
    assert_requeues_after_delivery_error Net::ReadTimeout.new("execution expired")
  end

  test "the pause happens after delivery so the first email is not delayed" do
    Setting.instance.update!(email_send_interval: 0.5)

    events = []
    job = delivery_job
    intercept_sleep(job) { |_seconds| events << :sleep }
    with_test_delivery do
      assert_emails 1 do
        job.perform_now
      end
      events << :delivered
    end

    assert_equal [ :sleep, :delivered ], events
  end

  private

  # Performs the job with sleep intercepted so the test does not actually wait,
  # and returns the sleep durations that were requested.
  def perform_and_capture_sleeps
    sleeps = []
    job = delivery_job
    intercept_sleep(job) { |seconds| sleeps << seconds }
    with_test_delivery do
      assert_emails 1 do
        job.perform_now
      end
    end
    sleeps
  end

  # Replaces sleep on this one job instance so the test never really waits.
  def intercept_sleep(job, &block)
    job.define_singleton_method(:sleep, &block)
  end

  def assert_requeues_after_delivery_error(error)
    Setting.instance.update!(email_send_interval: 0)
    job = delivery_job
    intercept_sleep(job) { }

    Mail::Message.alias_method :deliver_without_timeout_stub, :deliver
    Mail::Message.define_method(:deliver) { raise error }
    assert_enqueued_jobs 1, only: MarketingMailDeliveryJob do
      job.perform_now
    end
  ensure
    if Mail::Message.method_defined?(:deliver_without_timeout_stub)
      Mail::Message.alias_method :deliver, :deliver_without_timeout_stub
      Mail::Message.remove_method :deliver_without_timeout_stub
    end
  end

  # Built the same way ActionMailer builds it for deliver_later, so this is the
  # exact object that gets enqueued by the marketing batch jobs.
  def delivery_job
    MarketingMailDeliveryJob.new(
      "MarketingMailer",
      "marketing_email_1",
      "deliver_now",
      params: { contact_id: @contact.id },
      args: []
    )
  end
end

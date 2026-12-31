require "test_helper"

class EventProgressTest < ActiveSupport::TestCase
  include Rails.application.routes.url_helpers

  setup do
    @setting = Setting.instance
    @progress = EventProgress.new(@setting)
  end

  test "steps are in event workflow order" do
    assert_equal %i[
      event_details reservations marketing_email_1 marketing_email_2
      pickup_reminder pickup_details pickups disable_reservations
    ], @progress.steps.map(&:key)
  end

  test "event details step reports missing required site and event details" do
    @setting.update!(site_url: nil)
    step = step_for(:event_details)

    assert_equal :incomplete, step.status
    assert_equal :attention, step.tone
    assert_equal "Needs details", step.status_label
    assert_includes step.summary, "Site URL"
    assert_includes step.actions.map { |item| item[:path] }, admin_settings_section_path("event")
    assert_includes step.actions.map { |item| item[:path] }, admin_settings_section_path("site_details")
  end

  test "reservation step checks whether the reservations site is enabled" do
    @setting.update!(is_reservations_open: true)
    step = step_for(:reservations)

    assert_equal :enabled, step.status
    assert_equal :complete, step.tone
    assert_equal "Enabled", step.status_label

    @setting.update!(is_reservations_open: false)
    step = EventProgress.new(@setting).steps.find { |item| item.key == :reservations }
    assert_equal :disabled, step.status
    assert_equal :pending, step.tone
  end

  test "marketing email steps use contact status methods and count sent progress" do
    Contact.update_all(marketing_1_email_sent_at: nil, marketing_2_email_sent_at: nil, is_unsubscribed_from_marketing: false)
    contacts(:full).update!(marketing_1_email_sent_at: Time.current)

    progress = EventProgress.new(@setting)
    email_1 = progress.steps.find { |item| item.key == :marketing_email_1 }
    email_2 = progress.steps.find { |item| item.key == :marketing_email_2 }

    assert_equal :in_progress, email_1.status
    assert_equal :in_progress, email_1.tone
    assert_equal "In progress", email_1.status_label
    assert_match(/of 3 sent/, email_1.summary)
    assert_equal :not_started, email_2.status
    assert_equal :pending, email_2.tone
  end

  test "pickup reminder step uses reservation status methods and count" do
    reservations(:routing_1).update_column(:pickup_reminder_email_sent_at, Time.current)
    step = EventProgress.new(@setting).steps.find { |item| item.key == :pickup_reminder }

    assert_equal :in_progress, step.status
    assert_equal :in_progress, step.tone
    assert_equal "In progress", step.status_label
    assert_match(/of #{Reservation.active.count} sent/, step.summary)
    assert_includes step.actions.map { |item| item[:path] }, pickup_reminder_email_admin_reservations_path
  end

  test "pickup reminder step waits until three days before pickups begin" do
    @setting.update!(event_pickup_start: 10.days.from_now)
    step = EventProgress.new(@setting).steps.find { |item| item.key == :pickup_reminder }

    assert_equal :scheduled, step.status
    assert_equal :pending, step.tone
    assert_not step.actionable?
    assert_match(/Opens .*3 days before pickups begin/, step.summary)
    assert_match(/3 days before pickups begin/, step.description)
    assert_includes step.actions.map { |item| item[:path] }, pickup_reminder_email_admin_reservations_path
  end

  test "pickup reminder step is active inside the three-day window" do
    @setting.update!(event_pickup_start: 2.days.from_now)
    step = EventProgress.new(@setting).steps.find { |item| item.key == :pickup_reminder }

    assert_equal :not_started, step.status
    assert step.actionable?
    assert_equal "Not started", step.status_label
    assert_match(/active reservations waiting/, step.summary)
    assert_match(/3 days before pickups begin/, step.description)
  end

  test "scheduled pickup reminder is not the next step" do
    @setting.update!(site_url: "https://example.com", event_pickup_start: 10.days.from_now)
    Contact.marketing_subscribed.with_marketable_email_domain.update_all(marketing_1_email_sent_at: Time.current, marketing_2_email_sent_at: Time.current)

    progress = EventProgress.new(@setting)
    reminder = progress.steps.find { |step| step.key == :pickup_reminder }

    assert_not_equal reminder, progress.next_step
    assert_equal reminder, progress.waiting_step
  end

  test "pickup details step reports missing portal password and setup items" do
    @setting.update!(driver_secret_key: nil)
    step = EventProgress.new(@setting).steps.find { |item| item.key == :pickup_details }

    assert_equal :incomplete, step.status
    assert_equal :attention, step.tone
    assert_includes step.summary, "Pickups Portal Password"
    assert_includes step.actions.map { |item| item[:path] }, admin_settings_section_path("pickups")

    @setting.update!(driver_secret_key: "secret")
    ready = EventProgress.new(@setting).steps.find { |item| item.key == :pickup_details }
    assert_equal :ready, ready.status
    assert_equal :complete, ready.tone

    Route.delete_all
    Zone.delete_all
    Driver.delete_all
    missing = EventProgress.new(@setting).steps.find { |item| item.key == :pickup_details }
    assert_equal :incomplete, missing.status
    assert_includes missing.summary, "Zone"
    assert_includes missing.actions.map { |item| item[:path] }, admin_zones_path
    assert_includes missing.actions.map { |item| item[:path] }, admin_routes_path
    assert_includes missing.actions.map { |item| item[:path] }, admin_drivers_path
  end

  test "pickups step checks whether pickups are enabled" do
    @setting.update!(is_pickups_site_enabled: true)
    step = EventProgress.new(@setting).steps.find { |item| item.key == :pickups }

    assert_equal :enabled, step.status
    assert_equal :complete, step.tone
    assert_equal "Enabled", step.status_label
  end

  test "disable reservations step shows open, close now, and closed states" do
    @setting.update!(is_reservations_open: true, event_pickup_start: 1.hour.from_now)
    step = EventProgress.new(@setting).steps.find { |item| item.key == :disable_reservations }
    assert_equal :open, step.status
    assert_equal :pending, step.tone
    assert_equal "Open", step.status_label

    @setting.update!(event_pickup_start: 1.hour.ago)
    step = EventProgress.new(@setting).steps.find { |item| item.key == :disable_reservations }
    assert_equal :due, step.status
    assert_equal :attention, step.tone
    assert_equal "Close now", step.status_label

    @setting.update!(is_reservations_open: false)
    step = EventProgress.new(@setting).steps.find { |item| item.key == :disable_reservations }
    assert_equal :closed, step.status
    assert_equal :complete, step.tone
    assert_equal "Closed", step.status_label
  end

  test "progress summary counts completed steps and identifies the next step" do
    @setting.update!(site_url: nil, is_reservations_open: false)
    progress = EventProgress.new(@setting)

    assert_equal progress.steps.count(&:complete?), progress.completed_count
    assert_equal 8, progress.total_count
    assert_equal progress.next_step, progress.steps.find { |step| !step.complete? }
    assert_includes 0..100, progress.progress_percent
  end

  test "all steps can be complete once pickups have commenced and reservations close" do
    @setting.update!(
      site_url: "https://example.com",
      driver_secret_key: "secret",
      is_pickups_site_enabled: true,
      event_pickup_start: 1.hour.ago,
      is_reservations_open: false
    )
    Contact.marketing_subscribed.with_marketable_email_domain.update_all(
      marketing_1_email_sent_at: Time.current,
      marketing_2_email_sent_at: Time.current
    )
    Reservation.active.update_all(pickup_reminder_email_sent_at: Time.current)

    progress = EventProgress.new(@setting)

    assert_equal progress.total_count, progress.completed_count
    assert_equal 100, progress.progress_percent
    assert_nil progress.next_step
  end

  private

  def step_for(key)
    @progress.steps.find { |step| step.key == key }
  end
end

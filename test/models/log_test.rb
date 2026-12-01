require "test_helper"

class LogTest < ActiveSupport::TestCase
  test "is valid" do
    assert logs(:one).valid?
  end

  test "can be associated with a contact" do
    contact = contacts(:full)
    log = Log.create!(message: "Marketing email sent", log_type: "email", contact: contact)

    assert_equal contact, log.contact
    assert_equal contact.id, log.contact_id
    assert_includes contact.logs, log
  end

  test "contact is optional" do
    log = Log.create!(message: "Something happened", log_type: "system", severity: "info")

    assert_nil log.contact
    assert_nil log.contact_id
    assert log.valid?
  end

  test "contact association is nullified when the contact is destroyed" do
    contact = contacts(:full)
    log = Log.create!(message: "Marketing email sent", log_type: "email", contact: contact)

    contact.destroy

    assert_nil log.reload.contact_id
    assert_nil log.reload.contact
    assert Log.exists?(log.id)
  end

  test "for_reservation returns only that reservation's logs and ignores blank ids" do
    reservation = reservations(:routing_1)

    reservation_logs = Log.for_reservation(reservation.id)

    assert_includes reservation_logs, logs(:reservation_status_change)
    assert_not_includes reservation_logs, logs(:one)
    assert_includes Log.for_reservation(nil), logs(:one)
    assert_includes Log.for_reservation(""), logs(:one)
  end

  test "recent_first orders the newest log first" do
    assert_equal logs(:pending_pickup_1_status_change), Log.recent_first.first
    assert_equal logs(:one), Log.recent_first.last
  end

  test "enqueues a notification when email is configured" do
    configure_email!

    assert_enqueued_jobs 1, only: LogNotificationJob do
      Log.create!(message: "Something happened", error_type: "TestError", severity: "error")
    end
  end

  test "enqueues a notification when the email feature is off but SMTP is configured" do
    configure_email!(enabled: false)

    assert_enqueued_jobs 1, only: LogNotificationJob do
      Log.create!(message: "Something happened", error_type: "TestError", severity: "error")
    end
  end

  test "does not enqueue a notification for non-error log types" do
    configure_email!

    assert_no_enqueued_jobs only: LogNotificationJob do
      Log.create!(log_type: "configuration", message: "Settings updated: default_city", severity: "info")
    end
  end

  test "does not enqueue a notification when email settings are incomplete" do
    configure_email!
    Setting.instance.update!(email_from_address: nil)

    assert_no_enqueued_jobs only: LogNotificationJob do
      Log.create!(message: "Something happened", error_type: "TestError", severity: "error")
    end
  end

  test "keeps the log when the notification cannot be enqueued" do
    configure_email!
    original_perform_later = LogNotificationJob.method(:perform_later)
    LogNotificationJob.define_singleton_method(:perform_later) { |**| raise "queue unavailable" }

    assert_difference -> { Log.count }, 1 do
      assert_nothing_raised do
        Log.create!(message: "Something happened", error_type: "TestError", severity: "error")
      end
    end
  ensure
    LogNotificationJob.define_singleton_method(:perform_later, original_perform_later) if original_perform_later
  end

  test "destroy_selected deletes only the selected logs and returns the count" do
    one = logs(:one)
    two = logs(:two)
    kept = logs(:reservation_status_change)

    assert_difference -> { Log.count }, -2 do
      assert_equal 2, Log.destroy_selected([ one.id.to_s, two.id, two.id.to_s ])
    end

    assert_not Log.exists?(one.id)
    assert_not Log.exists?(two.id)
    assert Log.exists?(kept.id)
  end

  test "destroy_selected ignores blank, non-numeric, and unknown ids" do
    assert_no_difference("Log.count") do
      assert_equal 0, Log.destroy_selected([ "", nil, "abc", "1 OR 1=1", [], 0, -1, 999_999 ])
    end
  end

  test "destroy_selected returns zero for empty input" do
    assert_equal 0, Log.destroy_selected([])
    assert_equal 0, Log.destroy_selected(nil)
  end
end

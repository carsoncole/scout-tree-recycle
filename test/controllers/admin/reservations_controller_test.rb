require "test_helper"

class Admin::ReservationsControllerTest < ActionDispatch::IntegrationTest
  test "should get index" do
    sign_in
    get admin_reservations_url
    assert_response :success
  end

  test "index table does not wrap cells so it scrolls horizontally" do
    sign_in
    get admin_reservations_url

    assert_response :success
    assert_select ".admin-table-wrap" do
      assert_select "tbody td" do |cells|
        assert cells.any?
        cells.each { |cell| assert_includes cell["class"], "whitespace-nowrap" }
      end
    end
  end

  test "pickup reminder page shows batch details" do
    Setting.instance.update!(email_batch_quantity: 2)
    sign_in

    get pickup_reminder_email_admin_reservations_url

    assert_response :success
    assert_select "section[aria-labelledby=pickup-reminder-email-title]" do
      assert_select "h2", text: "Pickup reminder email"
      assert_select "form[action=?]", send_pickup_reminder_emails_admin_reservations_path
      assert_match "#{Reservation.pickup_reminder_pending.count} emails remaining", response.body
      assert_match "Batch size:", response.body
    end
  end

  test "queues a batch of pickup reminder emails" do
    configure_email!
    sign_in
    count = Reservation.pickup_reminder_pending.count

    assert_enqueued_with(job: SendPickupReminderEmailsJob) do
      post send_pickup_reminder_emails_admin_reservations_url
    end

    assert_redirected_to admin_reservations_url
    assert_equal "#{Setting.instance.email_batch_size(count)} of #{count} pickup reminder emails queued to be sent.", flash[:notice]
  end

  test "does not queue pickup reminders when emailing is disabled" do
    Setting.instance.update!(is_emailing_enabled: false)
    sign_in

    assert_no_enqueued_jobs do
      post send_pickup_reminder_emails_admin_reservations_url
    end

    assert_redirected_to admin_reservations_url
    assert_equal "Emailing is disabled. Enable it in Settings before sending pickup reminder emails.", flash[:alert]
  end

  test "does not queue pickup reminders without eligible reservations" do
    configure_email!
    Reservation.pickup_reminder_pending.update_all(pickup_reminder_email_sent_at: Time.current)
    sign_in

    assert_no_enqueued_jobs do
      post send_pickup_reminder_emails_admin_reservations_url
    end

    assert_redirected_to admin_reservations_url
    assert_equal "No reservations are eligible for a pickup reminder email.", flash[:alert]
  end

  test "does not queue pickup reminders when the template is unpublished" do
    configure_email!
    reservation_email_templates(:pickup_reminder_email).unpublish!
    sign_in

    assert_no_enqueued_jobs do
      post send_pickup_reminder_emails_admin_reservations_url
    end

    assert_redirected_to admin_reservations_url
    assert_equal "Pickup reminder email is not published. Edit the template and publish it before sending.", flash[:alert]
  end

  test "show displays a status bar with every lifecycle step and the current one marked" do
    sign_in
    get admin_reservation_url(reservations(:pending_pickup_1))

    assert_response :success
    assert_select "#status-bar[role='progressbar'][data-status='pending_pickup'][aria-valuenow='3']"
    assert_select "#status-bar .admin-status-step", Reservation::STATUS_STEPS.size
    assert_select "#status-bar .admin-status-step[aria-current='step'][data-status='pending_pickup']", text: /Pending Pickup/
    assert_select "#status-bar .admin-status-step.is-done[data-status='routing']", text: /Routing/
    assert_select "#status-bar .admin-status-step:not(.is-done):not(.is-current)[data-status='picked_up']"
    assert_select "#status-bar .admin-status-step:not(.is-done):not(.is-current)[data-status='missing']"
    assert_select "#status-bar .admin-status-step:not(.is-done):not(.is-current)[data-status='cancelled']"
    assert_select "#status-bar .admin-status-step[data-status='routing'] svg"
  end

  test "show status bar marks nothing current when the status is outside the lifecycle steps" do
    reservation = reservations(:pending_pickup_1)
    reservation.update_column(:status, :reservation_form)
    sign_in

    get admin_reservation_url(reservation)

    assert_response :success
    assert_select "#status-bar[data-status='reservation_form'][aria-valuenow='0']"
    assert_select "#status-bar .admin-status-step.is-current", count: 0
    assert_select "#status-bar .admin-status-step.is-done", count: 0
  end

  test "show displays whether the pickup reminder was sent" do
    reservation = reservations(:pending_pickup_1)
    reservation.update_column(:pickup_reminder_email_sent_at, Time.current)
    sign_in

    get admin_reservation_url(reservation)

    assert_response :success
    assert_select ".admin-detail dt", text: "Pickup reminder email"
    assert_select ".admin-badge", text: /Sent/
  end

  test "sends a pickup reminder test email from the reservations panel" do
    configure_email!
    original_perform_deliveries = ActionMailer::Base.perform_deliveries
    ActionMailer::Base.perform_deliveries = false
    sign_in
    template = reservation_email_templates(:pickup_reminder_email)

    post send_test_admin_reservation_email_template_url(template), params: {
      email: "admin@example.com",
      source: "published",
      return_to: "reservations"
    }

    assert_redirected_to admin_reservations_url
    assert_equal "Test email sent to admin@example.com.", flash[:notice]
  ensure
    ActionMailer::Base.perform_deliveries = original_perform_deliveries
    ActionMailer::Base.delivery_method = :test
    ActionMailer::Base.smtp_settings = {}
  end

  test "queues a pickup reminder email from the reservation show page" do
    configure_email!
    original_perform_deliveries = ActionMailer::Base.perform_deliveries
    ActionMailer::Base.perform_deliveries = false
    sign_in
    reservation = reservations(:pending_pickup_not_routed)

    assert_enqueued_emails 1 do
      post send_pickup_reminder_email_admin_reservation_url(reservation)
    end

    assert_redirected_to admin_reservation_url(reservation)
    assert_equal "Pickup reminder email was queued for delivery to #{reservation.email}.", flash[:notice]
  ensure
    ActionMailer::Base.perform_deliveries = original_perform_deliveries
    ActionMailer::Base.delivery_method = :test
    ActionMailer::Base.smtp_settings = {}
  end

  test "does not queue a pickup reminder that was already sent" do
    configure_email!
    sign_in
    reservation = reservations(:pending_pickup_not_routed)
    reservation.update_column(:pickup_reminder_email_sent_at, Time.current)

    assert_no_enqueued_emails do
      post send_pickup_reminder_email_admin_reservation_url(reservation)
    end

    assert_redirected_to admin_reservation_url(reservation)
    assert_equal "Pickup reminder email was already sent to #{reservation.email}.", flash[:alert]
  end

  test "includes the live reservation notification container" do
    sign_in
    get admin_reservations_url

    assert_response :success
    assert_select "#admin-notifications[aria-live='polite']"
    assert_select "turbo-cable-stream-source", minimum: 2
  end

  test "should get index with closed reservations" do
    Setting.instance.update(is_reservations_open: false)
    sign_in
    get admin_reservations_url
    assert_equal "Reservations are CLOSED.", flash[:alert]
  end

  test "should search reservations by name, email, or address" do
    sign_in
    get admin_reservations_url(q: "Icky")
    assert_response :success
    assert_match "Icky Jones", response.body
    assert_no_match "John Doe", response.body
  end

  test "should filter reservations by status" do
    sign_in
    get admin_reservations_url(status: "picked_up")
    assert_response :success
    assert_match "Bob Jones", response.body
    assert_no_match "Icky Jones", response.body
  end

  test "should filter reservations that need an address review" do
    sign_in
    ungeocoded = reservations(:routing_1)
    ungeocoded.update_columns(address_match_status: "unavailable", latitude: nil, longitude: nil)
    routed = reservations(:pending_pickup_1)
    routed.update_columns(address_match_status: "unavailable")

    get admin_reservations_url(address_check: "needs_review")

    assert_response :success
    assert_match ungeocoded.name, response.body
    assert_match "Address needs review", response.body
    assert_no_match routed.name, response.body
    assert_no_match reservations(:picked_up_1).name, response.body
  end

  test "should combine search with a status filter" do
    sign_in
    get admin_reservations_url(q: "Jones", status: "pending_pickup")
    assert_response :success
    assert_match "Mary Jones", response.body
    assert_no_match "Bob Jones", response.body
    assert_no_match "Icky Jones", response.body
  end

  test "should ignore an unknown status filter" do
    sign_in
    get admin_reservations_url(status: "bogus")
    assert_response :success
    assert_match "Icky Jones", response.body
    assert_match "Bob Jones", response.body
  end

  test "should sort reservations by created date" do
    sign_in
    get admin_reservations_url(sort: "created_at", direction: "asc")
    assert_response :success
    # The oldest fixture (Form Minimum) renders before the next-oldest (Bob Jones).
    assert_match(/Form Minimum.*Bob Jones/m, response.body)
  end

  test "should get show" do
    sign_in
    get admin_reservation_url(reservations(:pending_pickup_1))
    assert_response :success
    assert_select "form[action=?] select[name=?]", assign_route_admin_reservation_path(reservations(:pending_pickup_1)), "reservation[route_id]"
    assert_select "input[type=checkbox][name=?]", "reservation[is_missing_tree_notifications_enabled]"
  end

  test "show displays address verification details and a re-verify button" do
    sign_in
    reservation = reservations(:routing_1)
    reservation.update_columns(
      address_match_status: "unavailable",
      latitude: nil,
      longitude: nil,
      address_match_score: 0.42,
      submitted_address: "123 Main Street, New York, NY, United States",
      formatted_address: "123 Main Street, New York, NY 10001, United States"
    )

    get admin_reservation_url(reservation)

    assert_response :success
    assert_select ".admin-badge", text: "Needs review"
    assert_match "Address needs review", response.body
    assert_match "123 Main Street, New York, NY, United States", response.body
    assert_match "123 Main Street, New York, NY 10001, United States", response.body
    assert_select "form[action=?] button", verify_address_admin_reservation_path(reservation), text: "Re-verify Address"
  end

  test "show marks cash or check reservations in the donations panel" do
    sign_in
    reservation = reservations(:picked_up_2)

    get admin_reservation_url(reservation)

    assert_response :success
    assert_select ".admin-badge", text: "Cash or check"
    assert_select "section", text: /Collect at pickup/ do |sections|
      assert sections.any? { |section| section.text.include?("Donations") }
    end
    assert_match "Cash or check donation", response.body
    assert_no_match(/No donations have been recorded/, response.body)
  end

  test "show donations panel omits the donation type and keeps the empty state for reservations without a donation type" do
    sign_in
    reservation = reservations(:pending_pickup_1)

    get admin_reservation_url(reservation)

    assert_response :success
    assert_select ".admin-badge", text: "Cash or check", count: 0
    assert_no_match(/Collect at pickup/, response.body)
    assert_match "No donations have been recorded for this reservation.", response.body
  end

  test "show hides the review alert after a failed check is geocoded" do
    sign_in
    reservation = reservations(:pending_pickup_1)
    reservation.update_columns(address_match_status: "unavailable")

    get admin_reservation_url(reservation)

    assert_response :success
    assert_select ".admin-badge", text: "Geocoded"
    assert_no_match "Address needs review", response.body
  end

  test "should re-verify an address against the pickup area" do
    sign_in
    configure_address_verification!
    reservation = reservations(:routing_1)

    with_stubbed_location_search([ verified_address_result ]) do
      post verify_address_admin_reservation_url(reservation)
    end

    assert_redirected_to admin_reservation_url(reservation)
    assert_equal "Address verified for the pickup area.", flash[:notice]
    reservation.reload
    assert reservation.address_match_verified?
    assert reservation.geocoded?
  end

  test "re-verifying an out-of-area address records a failure" do
    sign_in
    configure_address_verification!
    reservation = reservations(:routing_1)
    out_of_area = verified_address_result(
      locality: "Seattle",
      region: "Washington",
      region_code: "WA",
      region_name: "Washington"
    )

    with_stubbed_location_search([ out_of_area ]) do
      post verify_address_admin_reservation_url(reservation)
    end

    assert_redirected_to admin_reservation_url(reservation)
    assert_equal "Address could not be verified for the pickup area. It will need manual routing.", flash[:alert]
    reservation.reload
    assert reservation.address_match_unavailable?
    assert_nil reservation.latitude
  end

  test "does not re-verify when routing is disabled" do
    sign_in
    Setting.instance.update!(is_routing_enabled: false)
    reservation = reservations(:routing_1)

    with_stubbed_location_search([ verified_address_result ]) do
      post verify_address_admin_reservation_url(reservation)
    end

    assert_redirected_to admin_reservation_url(reservation)
    assert_equal "Address verification requires automatic routing and Places v2.", flash[:alert]
    assert_nil reservation.reload.address_match_status
  end

  test "should get show with the reservation's logs" do
    sign_in
    get admin_reservation_url(reservations(:routing_1))

    assert_response :success
    assert_match logs(:reservation_status_change).message, response.body
    assert_select "section h2", text: "Reservation logs"
    assert_select "a[href=?]", admin_log_path(logs(:reservation_status_change))
  end

  test "should link to all logs when the reservation has more than ten logs" do
    sign_in
    reservation = reservations(:routing_1)
    11.times { |i| reservation.logs.create!(log_type: "reservation", severity: "info", message: "Log entry #{i}") }

    get admin_reservation_url(reservation)

    assert_response :success
    assert_match "Log entry 10", response.body
    assert_no_match "Log entry 0", response.body
    assert_select "a[href=?]", admin_logs_path(reservation_id: reservation.id), text: "View all reservation logs"
  end

  test "should get edit" do
    sign_in
    get edit_admin_reservation_url(reservations(:pending_pickup_1))
    assert_response :success
  end

  test "should get update" do
    sign_in
    patch admin_reservation_url(reservations(:pending_pickup_1)), params: { reservation: { name: "New Name" } }
    assert_redirected_to admin_reservation_url(reservations(:pending_pickup_1))
    assert_equal "Reservation was successfully updated.", flash[:notice]
  end

  test "should redirect back to the show page after a status update" do
    sign_in
    reservation = reservations(:pending_pickup_1)

    patch admin_reservation_url(reservation),
          params: { reservation: { status: "cancelled" } },
          headers: { "HTTP_REFERER" => admin_reservation_url(reservation) }

    assert_redirected_to admin_reservation_url(reservation)
    assert_equal "cancelled", reservation.reload.status
    assert_equal "Reservation was successfully updated.", flash[:notice]
  end

  test "should redirect to the show page after an update from the edit page" do
    sign_in
    reservation = reservations(:pending_pickup_1)

    patch admin_reservation_url(reservation),
          params: { reservation: { name: "New Name" } },
          headers: { "HTTP_REFERER" => edit_admin_reservation_url(reservation) }

    assert_redirected_to admin_reservation_url(reservation)
    assert_equal "New Name", reservation.reload.name
  end

  test "should toggle automated missing tree notifications" do
    sign_in
    reservation = reservations(:pending_pickup_1)

    patch admin_reservation_url(reservation),
          params: { reservation: { is_missing_tree_notifications_enabled: "0" } },
          headers: { "HTTP_REFERER" => admin_reservation_url(reservation) }

    assert_redirected_to admin_reservation_url(reservation)
    assert_not reservation.reload.is_missing_tree_notifications_enabled?

    patch admin_reservation_url(reservation),
          params: { reservation: { is_missing_tree_notifications_enabled: "1" } },
          headers: { "HTTP_REFERER" => admin_reservation_url(reservation) }

    assert reservation.reload.is_missing_tree_notifications_enabled?
  end

  test "should get destroy" do
    sign_in
    delete admin_reservation_url(reservations(:pending_pickup_1))
    assert_redirected_to admin_reservations_url
    assert_equal "Reservation was successfully deleted.", flash[:notice]
  end

  test "should show a route reservation button" do
    sign_in
    reservation = reservations(:pending_pickup_1)
    get admin_reservation_url(reservation)

    assert_select "form[action=?] button", route_admin_reservation_path(reservation), text: "Route reservation"
  end

  test "should queue a reservation for routing" do
    sign_in
    Setting.instance.update(is_routing_enabled: true)
    reservation = reservations(:pending_pickup_1)

    assert_enqueued_with(job: RouteReservationJob, args: [ reservation.id ]) do
      post route_admin_reservation_url(reservation)
    end

    assert_redirected_to admin_reservation_url(reservation)
    assert_equal "Reservation was queued for routing.", flash[:notice]
  end

  test "should not queue a reservation for routing when routing is disabled" do
    sign_in
    Setting.instance.update(is_routing_enabled: false)
    reservation = reservations(:pending_pickup_1)

    assert_no_enqueued_jobs do
      post route_admin_reservation_url(reservation)
    end

    assert_redirected_to admin_reservation_url(reservation)
    assert_equal "Routing is disabled", flash[:alert]
  end

  test "should indicate when a route was manually assigned" do
    sign_in

    get admin_reservation_url(reservations(:picked_up_2))
    assert_select ".admin-badge", text: "Manually assigned"

    get admin_reservation_url(reservations(:pending_pickup_1))
    assert_select ".admin-badge", text: "Manually assigned", count: 0
  end

  test "should manually assign a route" do
    sign_in
    reservation = reservations(:pending_pickup_1)

    patch assign_route_admin_reservation_url(reservation), params: { reservation: { route_id: routes(:two).id } }

    assert_redirected_to admin_reservation_url(reservation)
    assert_equal "Reservation route was successfully updated.", flash[:notice]
    assert_equal routes(:two), reservation.reload.route
    assert reservation.is_manually_routed?
  end

  test "should clear a manually assigned route" do
    sign_in
    reservation = reservations(:pending_pickup_1)

    patch assign_route_admin_reservation_url(reservation), params: { reservation: { route_id: "" } }

    assert_redirected_to admin_reservation_url(reservation)
    assert_nil reservation.reload.route
    assert_equal "routing", reservation.status
  end

  test "geocode reports success only when coordinates are saved" do
    sign_in
    Setting.instance.update!(is_routing_enabled: true)
    configure_location_service!
    reservation = reservations(:routing_1)

    with_stubbed_geocoding do
      post geocode_admin_reservation_url(reservation)
    end

    assert_redirected_to admin_reservation_url(reservation)
    assert_equal "Reservation was successfully geocoded.", flash[:notice]
    assert reservation.reload.geocoded?
  end

  test "geocode reports a failure when the place index is blank" do
    sign_in
    Setting.instance.update!(is_routing_enabled: true)
    configure_location_service!
    Setting.instance.update!(aws_location_index_name: "")
    reservation = reservations(:routing_1)

    assert_difference -> { Log.where(log_type: "error", reservation_id: reservation.id).count }, 1 do
      post geocode_admin_reservation_url(reservation)
    end

    assert_redirected_to admin_reservation_url(reservation)
    assert_equal "Geocoding was not successful.", flash[:alert]
    assert_nil flash[:notice]
    assert_nil reservation.reload.latitude
    log = Log.where(log_type: "error", reservation_id: reservation.id).order(:created_at).last
    assert_equal ":index_name must not be blank", log.message
  end

  test "should route the address again after a manual route is removed" do
    sign_in
    Setting.instance.update(is_routing_enabled: true)
    configure_location_service!

    reservation = reservations(:routing_1)

    patch assign_route_admin_reservation_url(reservation), params: { reservation: { route_id: routes(:two).id } }
    assert reservation.reload.is_manually_routed?

    patch assign_route_admin_reservation_url(reservation), params: { reservation: { route_id: "" } }
    assert_nil reservation.reload.route
    assert_not reservation.is_manually_routed?

    clear_enqueued_jobs

    with_stubbed_geocoding do
      post route_admin_reservation_url(reservation)
      perform_enqueued_jobs
    end

    assert reservation.reload.route.present?
    assert_not reservation.is_manually_routed?
    assert reservation.was_automatically_routed?
  end

  test "should show send and resend buttons for each email type" do
    sign_in
    reservation = reservations(:pending_pickup_1)
    get admin_reservation_url(reservation)

    assert_select "form[action=?]", resend_email_admin_reservation_path(reservation), count: 4
    assert_select "input[name=kind][value=confirmation]"
    assert_select "input[name=kind][value=cancellation]"
    assert_select "input[name=kind][value=missing_tree]"
    assert_select "input[name=kind][value=donation_selection]"
    assert_select "button[data-turbo-confirm]" do |buttons|
      assert buttons.any? { |button| button["data-turbo-confirm"].include?("was already sent") }
    end
  end

  test "should resend the confirmation email" do
    sign_in
    Setting.instance.update(is_emailing_enabled: true)
    reservation = reservations(:pending_pickup_1)

    assert_enqueued_emails 1 do
      post resend_email_admin_reservation_url(reservation), params: { kind: "confirmation" }
    end

    assert_redirected_to admin_reservation_url(reservation)
    assert_equal "Confirmation email was queued for delivery to #{reservation.email}.", flash[:notice]
  end

  test "should resend the cancellation email" do
    sign_in
    Setting.instance.update(is_emailing_enabled: true)
    reservation = reservations(:cancelled_1)

    assert_enqueued_emails 1 do
      post resend_email_admin_reservation_url(reservation), params: { kind: "cancellation" }
    end

    assert_redirected_to admin_reservation_url(reservation)
    assert_equal "Cancellation email was queued for delivery to #{reservation.email}.", flash[:notice]
  end

  test "should resend the missing tree email" do
    sign_in
    Setting.instance.update(is_emailing_enabled: true)
    reservation = reservations(:missing_1)

    assert_enqueued_emails 1 do
      post resend_email_admin_reservation_url(reservation), params: { kind: "missing_tree" }
    end

    assert_redirected_to admin_reservation_url(reservation)
    assert_equal "Missing tree email was queued for delivery to #{reservation.email}.", flash[:notice]
  end

  test "should resend the donation selection email for a reservation in abandoned_donation_selection" do
    sign_in
    Setting.instance.update(is_emailing_enabled: true)
    reservation = create_donation_selection_reservation(
      email: "abandoned@example.org",
      created_at: (Reservation::DONATION_SELECTION_ABANDONED_AFTER + 1.hour).ago
    )

    assert_includes Reservation.abandoned_donation_selection, reservation

    assert_enqueued_emails 1 do
      post resend_email_admin_reservation_url(reservation), params: { kind: "donation_selection" }
    end

    assert_redirected_to admin_reservation_url(reservation)
    assert_equal "Donation selection email was queued for delivery to #{reservation.email}.", flash[:notice]
  end

  test "should not resend the donation selection email when reservation is too new" do
    sign_in
    Setting.instance.update(is_emailing_enabled: true)
    reservation = create_donation_selection_reservation(
      email: "fresh@example.org",
      created_at: (Reservation::DONATION_SELECTION_ABANDONED_AFTER - 1.minute).ago
    )

    assert_not_includes Reservation.abandoned_donation_selection, reservation

    assert_no_enqueued_emails do
      post resend_email_admin_reservation_url(reservation), params: { kind: "donation_selection" }
    end

    assert_redirected_to admin_reservation_url(reservation)
    assert_match(/Donation selection email can only be sent/, flash[:alert].to_s)
    assert_nil reservation.reload.donation_reminder_email_sent_at
  end

  test "should not resend the donation selection email when reservation is not in donation_selection" do
    sign_in
    Setting.instance.update(is_emailing_enabled: true)
    reservation = create_donation_selection_reservation(email: "routing@example.org", created_at: 1.day.ago, status: "routing")

    assert_not_includes Reservation.abandoned_donation_selection, reservation

    assert_no_enqueued_emails do
      post resend_email_admin_reservation_url(reservation), params: { kind: "donation_selection" }
    end

    assert_redirected_to admin_reservation_url(reservation)
    assert_match(/Donation selection email can only be sent/, flash[:alert].to_s)
  end

  test "should not resend the donation selection email when it was already sent" do
    sign_in
    Setting.instance.update(is_emailing_enabled: true)
    reservation = create_donation_selection_reservation(
      email: "sent@example.org",
      created_at: 1.day.ago,
      donation_reminder_email_sent_at: 1.hour.ago
    )

    assert_not_includes Reservation.abandoned_donation_selection, reservation

    assert_no_enqueued_emails do
      post resend_email_admin_reservation_url(reservation), params: { kind: "donation_selection" }
    end

    assert_redirected_to admin_reservation_url(reservation)
    assert_match(/Donation selection email can only be sent/, flash[:alert].to_s)
  end

  test "should not resend an unknown email type" do
    sign_in
    Setting.instance.update(is_emailing_enabled: true)
    reservation = reservations(:pending_pickup_1)

    assert_no_enqueued_emails do
      post resend_email_admin_reservation_url(reservation), params: { kind: "bogus" }
    end

    assert_redirected_to admin_reservation_url(reservation)
    assert_equal "Unknown email type.", flash[:alert]
  end

  test "should not resend an email when emailing is disabled" do
    sign_in
    Setting.instance.update(is_emailing_enabled: false)
    reservation = reservations(:pending_pickup_1)

    assert_no_enqueued_emails do
      post resend_email_admin_reservation_url(reservation), params: { kind: "confirmation" }
    end

    assert_redirected_to admin_reservation_url(reservation)
    assert_equal "Emailing is disabled. Enable it in Settings before sending emails.", flash[:alert]
  end

  # --- attention flash messages ---

  test "index warns about reservations abandoned at donation selection" do
    sign_in
    reservation = create_donation_selection_reservation(email: "abandoned@example.org", created_at: 7.hours.ago)

    get admin_reservations_url

    assert_response :success
    assert_equal reservation.status, "donation_selection"
    assert_not_nil flash[:warning]
    assert_includes flash[:warning], "not completed"
    assert_includes flash[:warning], "Donation step"
    assert_includes flash[:warning], "Donation Selection email"
    assert_includes flash[:warning], "complete their donation"
    assert_includes flash[:warning], admin_reservations_path(status: "donation_selection")
  end

  test "index does not warn about recent donation selection reservations" do
    sign_in
    create_donation_selection_reservation(email: "fresh@example.org", created_at: 5.hours.ago)

    get admin_reservations_url

    assert_response :success
    assert_nil flash[:warning]
  end

  test "index does not warn about abandoned donation selection reservations already sent the donation selection email" do
    sign_in
    create_donation_selection_reservation(email: "sent@example.org", created_at: 7.hours.ago, donation_reminder_email_sent_at: 1.hour.ago)

    get admin_reservations_url

    assert_response :success
    assert_nil flash[:warning]
  end

  test "index info-flags donation selection reservations with bogus email domains" do
    sign_in
    create_donation_selection_reservation(email: "tester@placeholder.example", created_at: 2.hours.ago)

    get admin_reservations_url

    assert_response :success
    assert_not_nil flash[:info]
    assert_includes flash[:info], "bogus email domain"
    assert_includes flash[:info], ".example"
    assert_includes flash[:info], ".test"
    assert_includes flash[:info], "did not go beyond the Donation step"
    assert_includes flash[:info], "safely deleted"
    assert_includes flash[:info], admin_reservations_path(status: "donation_selection")
  end

  test "index info-flags donation selection reservations with .test email domains" do
    sign_in
    create_donation_selection_reservation(email: "tester@placeholder.test", created_at: 2.hours.ago)

    get admin_reservations_url

    assert_response :success
    assert_not_nil flash[:info]
  end

  test "index does not info-flag recent bogus-email donation selection reservations" do
    sign_in
    create_donation_selection_reservation(email: "tester@placeholder.test", created_at: 30.minutes.ago)

    get admin_reservations_url

    assert_response :success
    assert_nil flash[:info]
  end

  test "index does not info-flag bogus-email reservations not in donation selection" do
    sign_in
    create_donation_selection_reservation(email: "tester@placeholder.test", created_at: 2.hours.ago, status: "routing")

    get admin_reservations_url

    assert_response :success
    assert_nil flash[:info]
  end

  test "attention flash message links are sanitized and rendered" do
    sign_in
    create_donation_selection_reservation(email: "tester@placeholder.test", created_at: 2.hours.ago)

    get admin_reservations_url

    assert_response :success
    assert_select "#flash .site-notice a[href='/admin/reservations?status=donation_selection']", text: "View reservations"
    assert_no_match "&lt;a href", response.body
  end

  test "warning flash renders with warning styling" do
    sign_in
    create_donation_selection_reservation(email: "abandoned@example.org", created_at: 7.hours.ago)

    get admin_reservations_url

    assert_response :success
    assert_select "#flash .site-notice.admin-notice--warning"
  end

  test "info flash renders with info styling and status role" do
    sign_in
    create_donation_selection_reservation(email: "tester@placeholder.test", created_at: 2.hours.ago)

    get admin_reservations_url

    assert_response :success
    assert_select "#flash .site-notice[role='status']"
    assert_select "#flash .site-notice.admin-notice--alert", count: 0
  end

  test "index has no attention flashes when nothing needs attention" do
    sign_in
    get admin_reservations_url

    assert_response :success
    assert_nil flash[:warning]
    assert_nil flash[:info]
  end

  # --- email sending buttons disabled for test emails (RFC 2606) ---

  test "index disables send donation selection email button with message for bogus email domains" do
    sign_in
    reservation = create_donation_selection_reservation(email: "tester@placeholder.test", created_at: 1.day.ago)

    get admin_reservations_url(status: "donation_selection")

    assert_response :success
    assert_select "form[action=?] button[disabled]", resend_email_admin_reservation_path(reservation) do |buttons|
      assert buttons.any? { |button| button.text.include?("Send donation selection email") }
    end
    assert_select "form[action=?] button[title=?]", resend_email_admin_reservation_path(reservation), Reservation::TEST_EMAIL_MESSAGE
    assert_includes CGI.unescapeHTML(response.body), Reservation::TEST_EMAIL_MESSAGE
  end

  test "index disables send donation selection email button for reserved example domains" do
    sign_in
    reservation = create_donation_selection_reservation(email: "tester@example.com", created_at: 1.day.ago)

    get admin_reservations_url(status: "donation_selection")

    assert_response :success
    assert_select "form[action=?] button[disabled]", resend_email_admin_reservation_path(reservation)
  end

  test "index hides send donation selection email button for reservations newer than DONATION_SELECTION_ABANDONED_AFTER" do
    sign_in
    reservation = create_donation_selection_reservation(
      email: "fresh@example.org",
      created_at: (Reservation::DONATION_SELECTION_ABANDONED_AFTER - 1.minute).ago
    )

    get admin_reservations_url(status: "donation_selection")

    assert_response :success
    assert_select "form[action=?]", resend_email_admin_reservation_path(reservation), count: 0
  end

  test "index shows send donation selection email button for reservations older than DONATION_SELECTION_ABANDONED_AFTER" do
    sign_in
    reservation = create_donation_selection_reservation(
      email: "abandoned@example.org",
      created_at: (Reservation::DONATION_SELECTION_ABANDONED_AFTER + 1.minute).ago
    )

    get admin_reservations_url(status: "donation_selection")

    assert_response :success
    assert_select "form[action=?] button", resend_email_admin_reservation_path(reservation) do |buttons|
      assert buttons.any? { |button| button.text.include?("Send donation selection email") }
    end
  end

  test "index keeps send donation selection email button enabled for real email domains" do
    sign_in
    reservation = create_donation_selection_reservation(email: "person@gmail.com", created_at: 1.day.ago)

    get admin_reservations_url(status: "donation_selection")

    assert_response :success
    assert_select "form[action=?] button:not([disabled])", resend_email_admin_reservation_path(reservation) do |buttons|
      assert buttons.any? { |button| button.text.include?("Send donation selection email") }
    end
    assert_select "form[action=?] button[title=?]", resend_email_admin_reservation_path(reservation), Reservation::TEST_EMAIL_MESSAGE, count: 0
  end

  test "show disables email sending buttons with message for bogus email domains" do
    sign_in
    reservation = reservations(:pending_pickup_1)
    reservation.update!(email: "mary.jones@placeholder.test")

    get admin_reservation_url(reservation)

    assert_response :success
    assert_select "form[action=?] button[disabled]", resend_email_admin_reservation_path(reservation)
    assert_select "form[action=?] button[title=?]", resend_email_admin_reservation_path(reservation), Reservation::TEST_EMAIL_MESSAGE
    assert_includes CGI.unescapeHTML(response.body), Reservation::TEST_EMAIL_MESSAGE
  end

  test "show keeps email sending buttons enabled for real email domains" do
    sign_in
    reservation = reservations(:pending_pickup_1)
    reservation.update!(email: "mary.jones@cityrecycling.org")

    get admin_reservation_url(reservation)

    assert_response :success
    assert_select "form[action=?] button:not([disabled])", resend_email_admin_reservation_path(reservation)
    assert_no_match Regexp.escape(Reservation::TEST_EMAIL_MESSAGE), response.body
  end

  private

  def create_donation_selection_reservation(email:, created_at:, status: "donation_selection", donation_reminder_email_sent_at: nil)
    reservation = Reservation.create!(
      name: "Test Person",
      street: "123 Main St",
      city: "Anytown",
      state: "CA",
      country: "United States",
      email: email,
      status: status
    )
    reservation.update_columns(
      created_at: created_at,
      updated_at: created_at,
      donation_reminder_email_sent_at: donation_reminder_email_sent_at
    )
    reservation
  end
end

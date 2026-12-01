require "application_system_test_case"

class Admin::ReservationsTest < ApplicationSystemTestCase
  setup do
    sign_in_as(users(:admin), true)
  end

  test "visiting root goes to admin reservations" do
    visit admin_root_url
    assert_text "Reservations"
  end

  test "visiting the index" do
    visit admin_reservations_url
    assert_selector "h1", text: "Reservations"
  end

  test "sending a batch of pickup reminder emails" do
    configure_email!
    count = Reservation.pickup_reminder_pending.count
    visit pickup_reminder_email_admin_reservations_url

    within "section", text: "Pickup reminder email" do
      assert_text "#{count} emails remaining"
      accept_confirm { click_button "Send Pickup Reminder Emails" }
    end

    assert_selector ".flash", text: "#{Setting.instance.email_batch_size(count)} of #{count} pickup reminder emails queued to be sent."
  end

  test "includes the live reservation notification container" do
    visit admin_reservations_url

    assert_selector "#admin-notifications[aria-live='polite']", visible: :all
  end

  test "pagination works" do
    visit admin_reservations_url
    assert_text "Showing 1 to #{ Reservation.count } of #{ Reservation.count } results"
  end

  # test that the filter buttons "All Reservations" and "Needs Routing (manual)" work
  test "index filters by status" do
    visit admin_reservations_url
    click_link "All Reservations"

    # Count the number ofreservations
    assert_equal 1, page.all("table").count
    reservation_count = page.all("table tbody tr").count
    assert_equal Reservation.count, reservation_count

    click_link "Needs Routing"

    assert_equal 1, page.all("table").count
    assert_selector "table tbody tr", count: 4
  end

  test "index filters by picked up status" do
    visit admin_reservations_url
    click_link "Picked Up"

    assert_text "Bob Jones"
    assert_no_text "Icky Jones"
  end

  test "index searches reservations" do
    visit admin_reservations_url
    fill_in "Search name, email, or address", with: "Icky"
    click_button "Search"

    assert_text "Icky Jones"
    assert_no_text "John Doe"

    fill_in "Search name, email, or address", with: "Bowling Green"
    click_button "Search"

    assert_text "John Doe"
    assert_no_text "Icky Jones"
  end

  test "index keeps the active status filter when searching" do
    visit admin_reservations_url(status: "pending_pickup")
    fill_in "Search name, email, or address", with: "Jones"
    click_button "Search"

    assert_text "Mary Jones"
    assert_no_text "Bob Jones"
  end

  test "index sorts by created date" do
    visit admin_reservations_url(sort: "created_at", direction: "asc")

    assert_selector "table tbody tr:first-child", text: "Form Minimum"
  end

  # test that the edit link works
  test "edit link works" do
    visit admin_reservations_url
    first_row = page.find("table tbody tr", text: "trellis.wilson@example.com")
    first_row.click_link("Edit")
    assert_selector "h1", text: "Edit Reservation"
    assert_field "Email", with: "trellis.wilson@example.com"
  end

  test "view link works" do
    visit admin_reservations_url
    first_row = page.find("table tbody tr", text: "steven.wonder@example.com")
    first_row.click_link("View")
    assert_selector "h1", text: "Reservation Details"
    assert_text "steven.wonder@example.com"
  end

  test "status bar marks the current lifecycle step" do
    reservation = reservations(:pending_pickup_1)
    visit admin_reservation_url(reservation)

    within "#status-bar" do
      assert_selector ".admin-status-step", count: 6
      assert_selector ".admin-status-step[aria-current='step']", text: "Pending Pickup"
      assert_selector ".admin-status-step.is-done", text: "Routing"
      assert_no_selector ".admin-status-step.is-done", text: "Picked Up"
    end

    within "section", text: "Status" do
      accept_confirm { select "Picked Up", from: "Update status" }
    end

    assert_selector ".flash", text: "Reservation was successfully updated."
    assert_selector "#status-bar .admin-status-step[aria-current='step']", text: "Picked Up"
    assert_equal "picked_up", reservation.reload.status
  end

  test "changing status requires confirmation" do
    reservation = reservations(:pending_pickup_1)
    visit admin_reservation_url(reservation)

    within "section", text: "Status" do
      message = dismiss_confirm { select "Missing", from: "Update status" }

      assert_match "Selecting Missing will generate a missing tree email and/or text message", message
    end

    assert_field "Update status", with: "pending_pickup"
    assert_equal "pending_pickup", reservation.reload.status
  end

  test "confirming a status change updates the status" do
    reservation = reservations(:pending_pickup_1)
    visit admin_reservation_url(reservation)

    within "section", text: "Status" do
      accept_confirm { select "Cancelled", from: "Update status" }
    end

    assert_selector ".flash", text: "Reservation was successfully updated."
    assert_current_path admin_reservation_path(reservation)
    assert_equal "cancelled", reservation.reload.status
  end

  test "toggling automated missing tree notifications" do
    reservation = reservations(:pending_pickup_1)
    visit admin_reservation_url(reservation)

    within "section", text: "Missing tree notifications" do
      find("#missing-tree-notifications-toggle").click
      assert_text "Notifications disabled"
    end

    assert_not reservation.reload.is_missing_tree_notifications_enabled?

    within "section", text: "Missing tree notifications" do
      find("#missing-tree-notifications-toggle").click
      assert_no_text "Notifications disabled"
    end

    assert reservation.reload.is_missing_tree_notifications_enabled?
  end

  test "resend email confirmation warns when the email was already sent" do
    reservation = reservations(:pending_pickup_1)
    reservation.update!(email: "mary.jones@cityrecycling.org")
    visit admin_reservation_url(reservation)

    within "section", text: "Email history" do
      message = dismiss_confirm { click_button "Resend" }
      assert_match "This confirmation email was already sent to #{reservation.email}", message
      assert_match "Are you sure you want to send it again?", message
    end

    assert_current_path admin_reservation_path(reservation)
  end

  test "resend email confirmation sends the email" do
    Setting.instance.update(is_emailing_enabled: true)
    reservation = reservations(:pending_pickup_1)
    reservation.update!(email: "mary.jones@cityrecycling.org")
    visit admin_reservation_url(reservation)

    within "section", text: "Email history" do
      accept_confirm { click_button "Resend" }
    end

    assert_selector ".flash", text: "Confirmation email was queued for delivery to #{reservation.email}."
  end

  test "send donation selection email button is disabled with message for bogus email domains" do
    reservation = Reservation.create!(
      name: "Bogus Person", street: "2 Main St", city: "Anytown", state: "CA", country: "United States",
      email: "bogus@placeholder.test", status: "donation_selection",
      created_at: (Reservation::DONATION_SELECTION_ABANDONED_AFTER + 1.hour).ago
    )

    visit admin_reservations_url

    within "tr", text: "Bogus Person" do
      button = find_button("Send donation selection email", disabled: true)
      assert_match(/Can't send emails to those bogus domains/, button["title"].to_s)
      assert_raises(Capybara::ElementNotFound) { find_button("Send donation selection email", disabled: false) }
    end

    visit admin_reservation_url(reservation)
    within "section", text: "Email history" do
      assert_selector "button[disabled][title=#{Reservation::TEST_EMAIL_MESSAGE.inspect}]"
      assert_no_selector "button:not([disabled])[data-turbo-confirm]"
    end
  end

  test "show page displays the reservation's logs" do
    reservation = reservations(:routing_1)
    visit admin_reservation_url(reservation)

    within "section", text: "Reservation logs" do
      assert_text "Reservation status changed: donation_selection → routing — Icky Jones (icky.jones@example.com)"
      find("a").click
    end

    assert_selector "h1", text: "Log Details"
  end

  test "show page links to all reservation logs when there are more than ten" do
    reservation = reservations(:routing_1)
    11.times { |i| reservation.logs.create!(log_type: "reservation", severity: "info", message: "System log entry #{i}") }

    visit admin_reservation_url(reservation)

    within "section", text: "Reservation logs" do
      assert_text "System log entry 10"
      assert_no_text "System log entry 0"
      click_link "View all reservation logs"
    end

    assert_current_path admin_logs_path(reservation_id: reservation)
    assert_selector "h1", text: "System Logs"
    assert_text "System log entry 10"
    click_link "Back to reservation"

    assert_current_path admin_reservation_path(reservation)
    assert_selector "h1", text: "Reservation Details"
  end

  test "reservations index shows attention flashes with working links to the donation selection filter" do
    abandoned = Reservation.create!(
      name: "Abandoned Person", street: "1 Main St", city: "Anytown", state: "CA", country: "United States",
      email: "abandoned@realmail.com", status: "donation_selection"
    )
    abandoned.update_columns(created_at: 7.hours.ago, updated_at: 7.hours.ago)

    bogus = Reservation.create!(
      name: "Bogus Person", street: "2 Main St", city: "Anytown", state: "CA", country: "United States",
      email: "bogus@placeholder.test", status: "donation_selection"
    )
    bogus.update_columns(created_at: 2.hours.ago, updated_at: 2.hours.ago)

    visit admin_reservations_url

    assert_selector "#flash .site-notice.admin-notice--warning", text: /not completed.*Donation step.*Donation Selection email.*complete their donation/m
    assert_selector "#flash .site-notice[role='status']", text: /bogus email domain.*safely deleted/m

    within "#flash" do
      all("a", text: "View reservations", minimum: 2).first.click
    end

    assert_selector "a.admin-filter[href*='status=donation_selection'].is-active", text: /Donation Selection/
    assert_selector "h1", text: "Reservations"
    assert_text "Abandoned Person"
  end
end

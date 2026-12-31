require "test_helper"
require "csv"
require "turbo/broadcastable/test_helper"

class ReservationTest < ActiveSupport::TestCase
  include Turbo::Broadcastable::TestHelper

  def setup
    @reservation = reservations(:reservation_form_minimum)
  end

  test "valid reservation" do
    assert @reservation.valid?
  end

  test "public token is stable and round-trips through find_by_public_token!" do
    token = @reservation.public_token

    assert_equal token, @reservation.reload.public_token
    assert_equal @reservation, Reservation.find_by_public_token!(token)
  end

  test "find_by_public_token! rejects guessable ids and invalid tokens" do
    assert_raises(ActiveRecord::RecordNotFound) { Reservation.find_by_public_token!(@reservation.id.to_s) }
    assert_raises(ActiveRecord::RecordNotFound) { Reservation.find_by_public_token!("not-a-real-token") }
  end

  test "needs_address_review includes unavailable and ungeocoded routing reservations" do
    unavailable = reservations(:routing_1)
    unavailable.update_columns(address_match_status: "unavailable", latitude: nil, longitude: nil)
    routed = reservations(:pending_pickup_1)
    routed.update_columns(address_match_status: "unavailable")

    reviewable = Reservation.needs_address_review

    assert unavailable.address_needs_review?
    assert_includes reviewable, unavailable
    assert_not routed.address_needs_review?
    assert_not_includes reviewable, routed
    assert_not_includes reviewable, reservations(:picked_up_1)
    assert_not_includes reviewable, reservations(:cancelled_1)
  end

  test "pickup reminder pending includes only active reservations without a reminder" do
    reminded = reservations(:routing_1)
    reminded.update_column(:pickup_reminder_email_sent_at, Time.current)

    eligible = Reservation.pickup_reminder_pending

    assert_includes eligible, reservations(:routing_2)
    assert_includes eligible, reservations(:pending_pickup_1)
    assert_not_includes eligible, reminded
    assert_not_includes eligible, reservations(:picked_up_1)
    assert_not_includes eligible, reservations(:cancelled_1)
    assert_not_includes eligible, reservations(:donation_1)
  end


  test "pickup reminder status tracks not started, in progress, sent, and no active reservations" do
    assert_equal :not_started, Reservation.pickup_reminder_status
    counts = Reservation.pickup_reminder_counts
    assert_equal Reservation.active.count, counts[:total]
    assert_equal counts[:total], counts[:sent] + counts[:pending]

    reservations(:routing_1).update_column(:pickup_reminder_email_sent_at, Time.current)
    assert_equal :in_progress, Reservation.pickup_reminder_status

    Reservation.active.update_all(pickup_reminder_email_sent_at: Time.current)
    assert_equal :sent, Reservation.pickup_reminder_status

    Reservation.active.update_all(status: Reservation.statuses[:cancelled])
    assert_equal :no_reservations, Reservation.pickup_reminder_status
  end

  test "donation received is true only when a paid donation exists" do
    reservation = reservations(:pending_pickup_no_mobile)
    assert_not reservation.donation_received?

    Donation.create!(reservation: reservation, amount: 100, payment_status: "paid", form: :online)
    assert reservation.reload.donation_received?

    assert_not ReservationEmailTemplate.sample_reservation.donation_received?
  end

  test "status steps list the operator lifecycle stages in order and are all valid statuses" do
    assert_equal %w[donation_selection routing pending_pickup picked_up missing cancelled], Reservation::STATUS_STEPS

    Reservation::STATUS_STEPS.each { |status| assert Reservation.statuses.key?(status) }
  end

  test "to_csv exports reservation data" do
    csv = Reservation.to_csv
    assert_includes csv, "email"
    assert_includes csv, reservations(:pending_pickup_1).email
  end

  test "to_csv is an exact copy of the reservations table plus the route" do
    reservation = reservations(:pending_pickup_1)
    csv = Reservation.to_csv

    headers = CSV.parse(csv, headers: true).headers
    assert_equal Reservation::EXPORT_FIELDS, headers
    assert_includes headers, "route"
    assert_not_includes headers, "stripe_charge_amount"
    assert_not_includes headers, "distance_to_route"
    assert_not_includes headers, "heard_about_source"
    assert_not_includes headers, "unit"
    assert_not_includes headers, "is_door_hanger"
    assert_includes headers, "is_missing_tree_notifications_enabled"

    rows = CSV.parse(csv, headers: true)
    assert_equal Reservation.count, rows.size

    row = rows.find { |r| r["id"] == reservation.id }
    assert_equal reservation.email, row["email"]
    assert_equal reservation.route_id.to_s, row["route_id"]
    assert_equal reservation.route.name, row["route"]
    assert_equal reservation.status, row["status"]
    assert_equal reservation.confirmed_reservation_email_sent_at.iso8601, row["confirmed_reservation_email_sent_at"]
    assert_equal reservation.created_at.iso8601, row["created_at"]
    assert_equal "true", row["is_missing_tree_notifications_enabled"]
  end

  test "validates name" do
    @reservation.name = nil
    assert_not @reservation.valid?
    assert_includes @reservation.errors[:name], "can't be blank"
  end

  test "validates street" do
    @reservation.street = nil
    assert_not @reservation.valid?
    assert_includes @reservation.errors[:street], "can't be blank"
  end

  test "validates email" do
    @reservation.email = nil
    assert_not @reservation.valid?
    assert_includes @reservation.errors[:email], "can't be blank"
  end

  test "city, state, and country are set from settings" do
    reservation = Reservation.new

    assert_equal "New York", reservation.city
    assert_equal "New York", reservation.state
    assert_equal "United States", reservation.country

    Setting.instance.update(default_country: "Canada")
    assert_equal "Canada", Reservation.new.country
  end

  test "changing the street on an incomplete reservation does not promote it to routing" do
    reservation = reservations(:donation_1)
    reservation.update!(street: "500 New Address Ave")

    assert reservation.reload.donation_selection?
    assert_nil reservation.route_id
  end

  test "changing the street resets geocoding and returns a completed reservation to routing" do
    reservation = reservations(:pending_pickup_1)
    reservation.update!(street: "500 New Address Ave")

    assert reservation.reload.routing?
    assert_nil reservation.route_id
    assert_nil reservation.latitude
  end

  test "short_address returns street and city" do
    assert_equal @reservation.street + ", " + @reservation.city + ", " + @reservation.state, @reservation.short_address
  end

  test "can be cancelled" do
    @reservation.cancelled!
    assert @reservation.cancelled?
  end

  test "can be picked up" do
    @reservation.picked_up!
    assert @reservation.picked_up?
  end

  test "schedules one delayed admin notification when created" do
    travel_to Time.zone.parse("2026-11-26 12:00") do
      assert_enqueued_with(job: AdminReservationNotificationJob, at: 10.seconds.from_now) do
        Reservation.create!(name: "Notification Test", street: "1 Main St", city: "New York", state: "NY",
                            country: "United States", email: "notification.test@example.com")
      end
    end
  end

  test "does not schedule an admin notification while importing" do
    assert_no_enqueued_jobs(only: AdminReservationNotificationJob) do
      Reservation.create!(name: "Import Notification Test", street: "1 Main St", city: "New York", state: "NY",
                          country: "United States", email: "import.notification.test@example.com", importing: true)
    end
  end

  test "does not schedule another admin notification when a route is assigned" do
    reservation = reservations(:routing_1)

    assert_no_enqueued_jobs(only: AdminReservationNotificationJob) do
      reservation.update!(route: routes(:one))
    end
  end

  test "logs a reservation activity when created" do
    assert_difference -> { Log.of_type("reservation").count }, 1 do
      Reservation.create!(name: "Log Test", street: "1 Main St", city: "New York", state: "NY",
                          country: "United States", email: "log.test@example.com")
    end

    log = Log.of_type("reservation").last
    assert_includes log.message, "Reservation created"
    assert_includes log.message, "log.test@example.com"
    assert_equal "Log Test", log.reservation.name
  end

  test "does not log a reservation activity while importing" do
    assert_no_difference -> { Log.of_type("reservation").count } do
      Reservation.create!(name: "Import Log Test", street: "1 Main St", city: "New York", state: "NY",
                          country: "United States", email: "import.log.test@example.com", importing: true)
    end
  end

  test "logs a reservation activity when the status changes" do
    reservation = reservations(:donation_1)

    assert_difference -> { Log.of_type("reservation").count }, 1 do
      reservation.routing!
    end

    log = Log.of_type("reservation").last
    assert_equal reservation, log.reservation
    assert_includes log.message, "donation_selection → routing"
  end

  test "logs a donation activity for cash or check donations" do
    reservation = reservations(:donation_1)

    assert_difference -> { Log.of_type("donation").count }, 1 do
      reservation.cash_or_check_donation!
    end

    log = Log.of_type("donation").last
    assert_equal reservation, log.reservation
    assert_includes log.message, "Cash or check donation made"
  end

  test "logs a reservation activity for other donation choice changes" do
    reservation = reservations(:donation_1)

    assert_difference -> { Log.of_type("reservation").count }, 1 do
      reservation.no_donation!
    end

    log = Log.of_type("reservation").last
    assert_equal reservation, log.reservation
    assert_includes log.message, "No donation"
  end

  test "invalid with duplicate email" do
    # Try to create second reservation with same email (routing_1 is existing)
    reservation = Reservation.new(email: "icky.jones@example.com")
    assert_not reservation.valid?
    assert_includes reservation.errors[:email], "has already been taken"
  end

  test "detroying reservation_form with same email " do
    reservation = reservations(:reservation_form_minimum)
    email = reservation.email
    assert reservation.reservation_form?

    new_reservation_with_same_email = Reservation.create(email: email, status: "reservation_form", name: "J Smith", street: "123 Main")

    assert_not Reservation.find_by(id: reservation.id)
  end

  test "detroying donation reservation with same email" do
    reservation = reservations(:donation_1)
    email = reservation.email
    assert reservation.donation_selection?

    new_reservation_with_same_email = Reservation.create(email: email, status: "donation_selection", name: "J Smith", street: "123 Main")

    assert_not Reservation.find_by(id: new_reservation_with_same_email.id)
  end

  test "detroying cancelled reservation with same email" do
    reservation = reservations(:cancelled_1)
    email = reservation.email
    assert reservation.cancelled?

    new_reservation_with_same_email = Reservation.create(email: email, status: "cancelled", name: "J Smith", street: "123 Main")

    assert_not Reservation.find_by(id: new_reservation_with_same_email.id)
  end

  test "destroying address verification reservation with same email" do
    reservation = reservations(:address_verification_1)
    email = reservation.email
    assert reservation.address_verification?

    new_reservation_with_same_email = Reservation.create(email: email, status: "address_verification", name: "J Smith", street: "123 Main")

    assert_not Reservation.find_by(id: new_reservation_with_same_email.id)
  end

  # remove existing contact (same email) when reservation becomes routing
  test "removing contact on routing" do
    reservation = Reservation.create(name: "Trip Wilson", street: "123 Main St", city: "Anytown", state: "CA", zip: "12345", country: "United States", status: "donation_selection", email: "trip.wilson@example.com")
    assert reservation.donation_selection?
    assert Contact.find_by(email: "trip.wilson@example.com")
    reservation.routing!
    assert reservation.routing?
    assert_not Contact.find_by(email: "trip.wilson@example.com")
  end

  test "preserves unsubscribed contact on routing" do
    contact = contacts(:full)
    contact.unsubscribe_from_marketing!
    reservation = Reservation.create(name: "Trip Wilson", street: "123 Main St", city: "Anytown", state: "CA", zip: "12345", country: "United States", status: "donation_selection", email: contact.email)

    reservation.routing!

    assert Contact.find_by(email: contact.email).is_unsubscribed_from_marketing?
  end

  test "normalizing of mobile number" do
    reservation = reservations(:routing_1)
    reservation.update(mobile: "1234567890")
    assert_equal "+11234567890", reservation.mobile

    reservation = reservations(:routing_1)
    reservation.update(mobile: "123-456-7890")
    assert_equal "+11234567890", reservation.mobile

    reservation = reservations(:routing_1)
    reservation.update(mobile: "(123) 456-7890")
    assert_equal "+11234567890", reservation.mobile

    reservation = reservations(:routing_1)
    reservation.update(mobile: "(123)456-7890")
    assert_equal "+11234567890", reservation.mobile

    reservation = reservations(:routing_1)
    reservation.update(mobile: "123.456.7890")
    assert_equal "+11234567890", reservation.mobile
  end

  test "downcasing of email" do
    reservation = reservations(:routing_1)
    reservation.update(email: "TEST@EXAMPLE.COM")
    assert_equal "test@example.com", reservation.email
  end

  test "migrating reservations" do
    # existing reservations
    assert Reservation.find_by(email: "form.minimum@example.com")
    assert Reservation.find_by(email: "john.doe@example.com")
    assert Reservation.find_by(email: "lisa.mills@example.com")
    assert Reservation.find_by(email: "mary.jones@example.com")
    assert Reservation.find_by(email: "bob.jones@example.com")
    assert Reservation.find_by(email: "bob.miurtha@example.com")
    assert Reservation.find_by(email: "bill.carson@example.com")

    Reservation.migrate_reservations!

    # should not be any reservations
    assert_not Reservation.find_by(email: "form.minimum@example.com")
    assert_not Reservation.find_by(email: "john.doe@example.com")
    assert_not Reservation.find_by(email: "lisa.mills@example.com")
    assert_not Reservation.find_by(email: "mary.jones@example.com")
    assert_not Reservation.find_by(email: "bob.jones@example.com")
    assert_not Reservation.find_by(email: "bob.miurtha@example.com")
    assert_not Reservation.find_by(email: "bill.carson@example.com")
    # should be 5 contacts based on their status
    assert_not Contact.find_by(email: "form.minimum@example.com") # reservation_form don't get migrated
    assert_not Contact.find_by(email: "john.doe@example.com") # address_verification don't get migrated
    assert_not Contact.find_by(email: "lisa.mills@example.com") # ddonation don't get migrated
    assert Contact.find_by(email: "mary.jones@example.com")
    assert Contact.find_by(email: "bob.jones@example.com")
    assert Contact.find_by(email: "bob.miurtha@example.com")
    assert Contact.find_by(email: "bill.carson@example.com")
  end

  test "migration removes contacts with same email" do
    assert Reservation.find_by(email: "bob.jones@example.com")
    current_reservation = Reservation.find_by(email: "bob.jones@example.com")
    current_reservation.update(name: "Bobby Jones")

    assert Contact.find_by(email: "bob.jones@example.com")
    contact = Contact.find_by(email: "bob.jones@example.com")

    Reservation.migrate_reservations!
    assert_not Reservation.find_by(email: "bob.jones@example.com")
    assert Contact.find_by(email: "bob.jones@example.com")
    assert_equal "Bobby Jones", Contact.find_by(email: "bob.jones@example.com").name
  end

  test "migration preserves marketing unsubscribe flag and timestamp" do
    reservation = reservations(:routing_1)
    contact = Contact.create!(name: "Prior", email: reservation.email, is_unsubscribed_from_marketing: true, unsubscribed_at: 1.week.ago)

    Reservation.migrate_reservations!

    migrated = Contact.find_by(email: reservation.email)
    assert migrated.is_unsubscribed_from_marketing?
    assert_equal contact.unsubscribed_at, migrated.unsubscribed_at
  end

  test "reset_geocoding! resets geocoding data AND routing data" do
    reservation = reservations(:pending_pickup_1)
    reservation.reset_geocoding!
    assert_nil reservation.latitude
    assert_nil reservation.longitude
    assert_nil reservation.route_id
    assert_not reservation.was_automatically_geocoded
    assert_not reservation.was_automatically_routed
    assert_not reservation.is_manually_routed
    assert_not reservation.is_manually_geocoded
  end

  test "reset_routing! resets routing data AND NOT geocoding data" do
    reservation = reservations(:pending_pickup_not_routed)
    reservation.latitude = 123
    reservation.longitude = 456
    reservation.was_automatically_geocoded = true
    reservation.reset_routing!
    assert_nil reservation.route_id
    assert_not reservation.was_automatically_routed
    assert_not reservation.is_manually_routed
    assert reservation.was_automatically_geocoded
    assert_not_nil reservation.latitude
    assert_not_nil reservation.longitude
  end

  test "routing reset when latitude is changed to nil" do
    reservation = reservations(:pending_pickup_1)
    reservation.update(latitude: "")
    assert reservation.routing?
    assert_nil reservation.latitude
    assert_nil reservation.longitude
    assert_nil reservation.route_id
    assert_not reservation.was_automatically_geocoded
  end

  test "routing reset when longitude is changed to nil" do
    reservation = reservations(:pending_pickup_1)
    reservation.update(longitude: "")
    assert reservation.routing?
    assert_nil reservation.latitude
    assert_nil reservation.longitude
    assert_nil reservation.route_id
    assert_not reservation.was_automatically_geocoded
  end

  test "manual routing set when when manually setting route and not affecting coordinates" do
    reservation = reservations(:pending_pickup_1)
    reservation.update(route_id: routes(:three).id)
    assert reservation.is_manually_routed
    assert_not reservation.was_automatically_routed
    assert reservation.latitude
    assert reservation.longitude
  end

  test "removing route removes is_manually_routed" do
    reservation = reservations(:pending_pickup_1)
    reservation.update(route_id: nil)
    assert_not reservation.is_manually_routed
  end

  test "status_higher_than? returns true if status is higher than the other status" do
    assert reservations(:pending_pickup_1).status_higher_than?("routing")
    assert_not reservations(:pending_pickup_1).status_higher_than?("picked_up")
  end

  test "status_lower_than? returns true if status is lower than the other status" do
    assert reservations(:pending_pickup_1).status_lower_than?("picked_up")
    assert_not reservations(:pending_pickup_1).status_lower_than?("routing")
  end

  test "scope routing_ready returns reservations that are ready for routing" do
    assert_equal 4, Reservation.routing_ready.count
  end

  test "search matches name, email, street, and city case-insensitively" do
    assert_includes Reservation.search("mary"), reservations(:pending_pickup_1)
    assert_includes Reservation.search("MARY.JONES@EXAMPLE.COM"), reservations(:pending_pickup_1)
    assert_includes Reservation.search("Broadway"), reservations(:pending_pickup_1)
    assert_includes Reservation.search("new york"), reservations(:pending_pickup_1)
    assert_empty Reservation.search("no-such-reservation")
  end

  test "search with a blank query returns all reservations" do
    assert_equal Reservation.all.count, Reservation.search("").count
    assert_equal Reservation.all.count, Reservation.search("   ").count
    assert_equal Reservation.all.count, Reservation.search(nil).count
  end

  test "search combines with other scopes" do
    assert_includes Reservation.pickup_overview.search("jones"), reservations(:pending_pickup_1)
    assert_includes Reservation.pickup_overview.search("jones"), reservations(:picked_up_1)
    assert_not_includes Reservation.pickup_overview.search("jones"), reservations(:cancelled_1)
    assert_empty Reservation.where(status: "picked_up").search("susan")
  end

  test "pending_pickups_by_route groups pending pickups by route in route-name order" do
    by_route = Reservation.pending_pickups_by_route

    assert_equal [ "Lower Manhattan", "Route 2" ], by_route.map { |route, _reservations| route&.name }

    groups = by_route.to_h { |route, reservations| [ route&.name, reservations ] }
    assert_equal [ "Mack Gilbert", "Mary Jones" ].sort, groups["Lower Manhattan"].map(&:name).sort
    assert_equal [ "Susan Banks" ], groups["Route 2"].map(&:name)
    assert_nil groups["Route 4"] # routes without pending pickups are omitted
    assert_nil groups[nil]
  end

  test "pending_pickups_by_route only includes pending pickups" do
    by_route = Reservation.pending_pickups_by_route
    statuses = by_route.flat_map { |_route, reservations| reservations.map(&:status) }.uniq

    assert_equal [ "pending_pickup" ], statuses
    assert_equal Reservation.pending_pickup.count,
                 by_route.sum { |_route, reservations| reservations.size }
  end

  test "ordered_by_street_address sorts by the street string" do
    route = routes(:one)
    [ "10 Winslow St", "7 Winslow St", "2 Winslow St", "1 Broadway" ].each_with_index do |street, i|
      Reservation.create!(
        name: "Address Order #{i}",
        email: "address.order#{i}@example.com",
        street: street,
        city: "New York", state: "NY", country: "United States",
        status: :pending_pickup,
        route: route
      )
    end

    streets = Reservation.pending_pickup.ordered_by_street_address.where(route: route).pluck(:street)

    assert_equal [ "1 Broadway", "10 Winslow St", "2 Winslow St", "7 Winslow St", "770 Broadway", "770 Broadway" ], streets
  end

  test "reset_geocoding and status to routing when address is changed" do
    reservation = reservations(:pending_pickup_1)
    reservation.update(street: "1 East 161st St")
    reservation.reload
    assert_equal "routing", reservation.status
    assert_nil reservation.latitude
    assert_nil reservation.longitude
  end

  test "changing the street of a cancelled reservation does not revive it" do
    reservation = reservations(:cancelled_1)

    assert_no_enqueued_jobs only: ActionMailer::MailDeliveryJob do
      reservation.update!(street: "1 East 161st St")
    end

    reservation.reload
    assert_equal "cancelled", reservation.status
    assert_equal "1 East 161st St", reservation.street
    assert_nil reservation.route_id
  end

  test "status changes to routing when route is removed" do
    reservation = reservations(:pending_pickup_1)
    reservation.route_id = nil
    reservation.save
    assert reservation.routing?
  end

  test "status changes to pending pickup when route is added" do
    reservation = reservations(:routing_1)
    reservation.route = routes(:one)
    reservation.save
    assert reservation.pending_pickup?
  end

  test "is_manually_geocoded when changing coordinates on pending pickup reservation" do
    reservation = reservations(:pending_pickup_1)
    reservation.update(latitude: 47.64011, longitude: -122.527945)
    assert reservation.is_manually_geocoded
    assert reservation.routing?
  end

  test "resetting to automatic geocoding when coordinates removed" do
    reservation = reservations(:pending_pickup_not_routed)
    assert reservation.is_manually_geocoded
    reservation.update(latitude: nil, longitude: nil)
    assert_not reservation.is_manually_geocoded
  end

  test "resend_email! enqueues the requested email" do
    Setting.instance.update(is_emailing_enabled: true)
    reservation = reservations(:pending_pickup_1)

    assert_enqueued_jobs 1, only: ActionMailer::MailDeliveryJob do
      reservation.resend_email!("confirmation")
    end
  end

  test "resend_email! raises for an unknown email kind" do
    assert_raises(ArgumentError) do
      reservations(:pending_pickup_1).resend_email!("unknown")
    end
  end

  test "for_admin_index filters by status and search and ignores an unknown status" do
    matches = Reservation.for_admin_index(sort: "name", direction: "asc", status: "picked_up", query: "jones")

    assert_includes matches, reservations(:picked_up_1)
    assert_not_includes matches, reservations(:pending_pickup_1)

    unknown_status = Reservation.for_admin_index(sort: "created_at", direction: "desc", status: "bogus")
    assert_includes unknown_status, reservations(:pending_pickup_1)
    assert_includes unknown_status, reservations(:picked_up_1)
  end

  test "for_admin_index falls back to newest first for an unknown sort" do
    sql = Reservation.for_admin_index(sort: "nope", direction: "asc").to_sql

    assert_match(/ORDER BY "reservations"\."created_at" DESC/, sql)
  end

  test "for_admin_index sorts by route name" do
    names = Reservation.for_admin_index(sort: "route", direction: "asc").map { |reservation| reservation.route.name }

    assert_equal names.sort, names
    assert_includes names, "Lower Manhattan"
  end

  # --- abandoned_donation_selection ---

  test "abandoned_donation_selection includes donation_selection reservations older than 6 hours with no donation selection email" do
    reservation = create_donation_selection_reservation(email: "abandoned@gmail.com", created_at: 7.hours.ago)

    assert_includes Reservation.abandoned_donation_selection, reservation
  end

  test "abandoned_donation_selection includes reservations created exactly 6 hours ago" do
    reservation = create_donation_selection_reservation(email: "abandoned-edge@gmail.com", created_at: 6.hours.ago)

    assert_includes Reservation.abandoned_donation_selection, reservation
  end

  test "abandoned_donation_selection excludes reservations created less than 6 hours ago" do
    reservation = create_donation_selection_reservation(email: "fresh@example.org", created_at: 5.hours.ago)

    assert_not_includes Reservation.abandoned_donation_selection, reservation
  end

  test "abandoned_donation_selection excludes reservations that have been sent the donation selection email" do
    reservation = create_donation_selection_reservation(
      email: "sent@example.org", created_at: 7.hours.ago, donation_reminder_email_sent_at: 1.hour.ago
    )

    assert_not_includes Reservation.abandoned_donation_selection, reservation
  end

  test "abandoned_donation_selection excludes reservations with a bogus email domain" do
    reservation = create_donation_selection_reservation(email: "abandoned@example.com", created_at: 7.hours.ago)

    assert reservation.test_email?
    assert_not_includes Reservation.abandoned_donation_selection, reservation
  end

  test "abandoned_donation_selection excludes reservations with a bogus email domain case-insensitively and on subdomains" do
    reservation = create_donation_selection_reservation(email: "Abandoned@Mail.Example.org", created_at: 7.hours.ago)

    assert_not_includes Reservation.abandoned_donation_selection, reservation
  end

  test "abandoned_donation_selection excludes reservations not in donation_selection" do
    reservation = create_donation_selection_reservation(email: "routing@example.org", created_at: 7.hours.ago, status: "routing")

    assert_not_includes Reservation.abandoned_donation_selection, reservation
  end

  test "abandoned_donation_selection accepts a custom min_age" do
    reservation = create_donation_selection_reservation(email: "custom-age@gmail.com", created_at: 3.hours.ago)

    assert_not_includes Reservation.abandoned_donation_selection, reservation
    assert_includes Reservation.abandoned_donation_selection(2.hours), reservation
  end

  test "abandoned_donation_selection default min_age is 6 hours" do
    assert_equal 6.hours, Reservation::DONATION_SELECTION_ABANDONED_AFTER
  end

  # --- bogus_email_donation_selection ---

  test "bogus_email_donation_selection includes 1-hour-old donation_selection reservations with .example domains" do
    reservation = create_donation_selection_reservation(email: "tester@placeholder.example", created_at: 2.hours.ago)

    assert_includes Reservation.bogus_email_donation_selection, reservation
  end

  test "bogus_email_donation_selection includes 1-hour-old donation_selection reservations with .test domains" do
    reservation = create_donation_selection_reservation(email: "tester@placeholder.test", created_at: 2.hours.ago)

    assert_includes Reservation.bogus_email_donation_selection, reservation
  end

  test "bogus_email_donation_selection includes reservations created exactly 1 hour ago" do
    reservation = create_donation_selection_reservation(email: "edge@placeholder.test", created_at: 1.hour.ago)

    assert_includes Reservation.bogus_email_donation_selection, reservation
  end

  test "bogus_email_donation_selection includes reserved example.com/org/net domains" do
    %w[example.com example.org example.net].each_with_index do |domain, index|
      reservation = create_donation_selection_reservation(email: "tester#{index}@#{domain}", created_at: 2.hours.ago)

      assert_includes Reservation.bogus_email_donation_selection, reservation
    end
  end

  test "bogus_email_donation_selection matches domain case-insensitively" do
    reservation = create_donation_selection_reservation(email: "Tester@Placeholder.TEST", created_at: 2.hours.ago)

    assert_includes Reservation.bogus_email_donation_selection, reservation
  end

  test "bogus_email_donation_selection excludes reservations created less than 1 hour ago" do
    reservation = create_donation_selection_reservation(email: "fresh@placeholder.test", created_at: 30.minutes.ago)

    assert_not_includes Reservation.bogus_email_donation_selection, reservation
  end

  test "bogus_email_donation_selection excludes real email domains" do
    reservation = create_donation_selection_reservation(email: "person@gmail.com", created_at: 2.hours.ago)

    assert_not_includes Reservation.bogus_email_donation_selection, reservation
  end

  test "bogus_email_donation_selection does not match domains merely containing a reserved name" do
    reservation = create_donation_selection_reservation(email: "person@notexample.com", created_at: 2.hours.ago)

    assert_not_includes Reservation.bogus_email_donation_selection, reservation
  end

  test "bogus_email_donation_selection excludes reservations not in donation_selection" do
    reservation = create_donation_selection_reservation(email: "tester@placeholder.test", created_at: 2.hours.ago, status: "routing")

    assert_not_includes Reservation.bogus_email_donation_selection, reservation
  end

  test "bogus_email_donation_selection accepts a custom min_age" do
    reservation = create_donation_selection_reservation(email: "tester@placeholder.test", created_at: 45.minutes.ago)

    assert_not_includes Reservation.bogus_email_donation_selection, reservation
    assert_includes Reservation.bogus_email_donation_selection(30.minutes), reservation
  end

  test "bogus_email_donation_selection default min_age is 1 hour" do
    assert_equal 1.hour, Reservation::BOGUS_EMAIL_DONATION_SELECTION_AFTER
  end

  # --- test_email? (RFC 2606 reserved test domains) ---

  test "test_email? is true for reserved example domains in BOGUS_EMAIL_DOMAINS" do
    Reservation::BOGUS_EMAIL_DOMAINS.each do |domain|
      reservation = Reservation.new(email: "person@#{domain}")

      assert reservation.test_email?, "expected person@#{domain} to be a test email"
    end
  end

  test "test_email? is true for reserved example.com/org/net domains" do
    %w[example.com example.org example.net].each do |domain|
      assert Reservation.new(email: "person@#{domain}").test_email?
    end
  end

  test "test_email? is true for reserved .test and .example TLDs" do
    assert Reservation.new(email: "person@placeholder.test").test_email?
    assert Reservation.new(email: "person@placeholder.example").test_email?
  end

  test "test_email? is true for subdomains of reserved domains" do
    assert Reservation.new(email: "person@sub.example.com").test_email?
    assert Reservation.new(email: "person@mail.placeholder.test").test_email?
  end

  test "test_email? matches domains case-insensitively" do
    assert Reservation.new(email: "Person@EXAMPLE.COM").test_email?
    assert Reservation.new(email: "PERSON@Placeholder.TEST").test_email?
  end

  test "test_email? ignores surrounding whitespace" do
    assert Reservation.new(email: "  person@example.com  ").test_email?
  end

  test "test_email? is false for real email domains" do
    assert_not Reservation.new(email: "person@gmail.com").test_email?
    assert_not Reservation.new(email: "person@cityrecycling.org").test_email?
    assert_not Reservation.new(email: "person@scouts.example.co").test_email?
  end

  test "test_email? does not match domains merely containing a reserved name" do
    assert_not Reservation.new(email: "person@notexample.com").test_email?
    assert_not Reservation.new(email: "person@example.com.evil.com").test_email?
    assert_not Reservation.new(email: "person@example.testing").test_email?
    assert_not Reservation.new(email: "person@tester.com").test_email?
    assert_not Reservation.new(email: "person@example.test.com").test_email?
  end

  test "test_email? is false for blank or missing email" do
    assert_not Reservation.new(email: nil).test_email?
    assert_not Reservation.new(email: "").test_email?
    assert_not Reservation.new(email: "   ").test_email?
    assert_not Reservation.new.test_email?
  end

  test "test_email? is false for values without an @ separator" do
    assert_not Reservation.new(email: "example").test_email?
    assert_not Reservation.new(email: "example.com").test_email?
    assert_not Reservation.new(email: "person@").test_email?
  end

  test "test_email? is available as bogus_email?" do
    assert Reservation.new(email: "person@example.com").bogus_email?
    assert_not Reservation.new(email: "person@gmail.com").bogus_email?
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

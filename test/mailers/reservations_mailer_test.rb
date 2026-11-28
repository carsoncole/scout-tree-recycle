require "test_helper"

class ReservationsMailerTest < ActionMailer::TestCase
  setup do
    Setting.instance.update(is_emailing_enabled: true)
  end

  test "sends confirmation email once completed reservation is created" do
    assert_emails 0 do
      @reservation = reservations(:address_verification_1)
    end

    assert_emails 0 do
      @reservation.donation!
    end

    assert_emails 1 do
      @reservation.routing!
    end

    assert @reservation.reload.confirmed_reservation_email_sent_at.present?
  end

  test "confirmation email" do
    Setting.instance.update(is_emailing_enabled: true)
    reservation = reservations(:pending_pickup_1)
    reservation.update_column(:confirmed_reservation_email_sent_at, nil)
    email = ReservationsMailer.with(reservation_id: reservation.id).new_reservation_email

    assert_emails 1 do
      email.deliver_now
    end
    assert_equal [ reservation.email ], email.to
    assert_equal [ "example@example.com" ], email.from
    assert_equal "Your tree pickup is confirmed", email.subject
    body = readable_mail_body(email)
    assert_match "Tree pick-up scheduled", body
    assert_match Setting.instance.organization_name, body
    assert_match "3:00pm", body
    assert_match "$#{Setting.instance.suggested_donation_amount}", body
    assert_includes body, "/reservations/#{reservation.public_token}/edit"
    assert_includes body, "/reservations/#{reservation.public_token}/donations/new"
    assert_no_match "FIX", body
    assert_no_match "8am", body
    assert_inline_email_image email, "fleur-de-lis-2024-logo-4c-bc-icon.png"
  end

  test "sends cancellation reservation email once cancelled" do
    assert_emails 0 do
      @reservation = reservations(:routing_1)
    end

    assert_emails 1 do
      @reservation.cancelled!
    end

    assert @reservation.reload.cancelled_reservation_email_sent_at.present?
  end

  test "cancelled reservation email" do
    reservation = reservations(:pending_pickup_1)
    email = ReservationsMailer.with(reservation_id: reservation.id).cancelled_reservation_email
    assert_emails 1 do
      email.deliver_now
    end
    assert_equal [ reservation.email ], email.to
    assert_equal [ "example@example.com" ], email.from
    assert_equal "Your tree pickup reservation has been cancelled", email.subject
    body = readable_mail_body(email)
    assert_match "Tree pick-up cancelled", body
    assert_match Setting.instance.organization_name, body
    assert_inline_email_image email, "fleur-de-lis-2024-logo-4c-bc-icon.png"
  end

  test "delivery is logged as reservation email activity with the subject" do
    reservation = reservations(:pending_pickup_1)
    reservation.update_column(:confirmed_reservation_email_sent_at, nil)

    assert_difference -> { Log.of_type("email").count }, 1 do
      ReservationsMailer.with(reservation_id: reservation.id).new_reservation_email.deliver_now
    end

    log = Log.of_type("email").last
    assert_equal reservation, log.reservation
    assert_includes log.message, "Email sent to #{reservation.email}"
    assert_includes log.message, "Your tree pickup is confirmed"
  end

  test "suppressed deliveries are not logged or archived" do
    reservation = reservations(:pending_pickup_1) # already sent, so delivery is suppressed

    assert_no_difference -> { Log.of_type("email").count } do
      assert_no_difference -> { Mails::OutboundEmail.count } do
        ReservationsMailer.with(reservation_id: reservation.id).new_reservation_email.deliver_now
      end
    end
  end

  test "donation receipt is sent and archived once the paid donation has a reservation" do
    reservation = reservations(:donation_1)
    donation = Donation.create!(
      stripe_payment_intent_id: "pi_receipt_log_once",
      amount: 25,
      email: reservation.email,
      customer_name: reservation.name
    )

    assert_no_difference -> { Mails::OutboundEmail.count } do
      assert_no_emails do
        perform_enqueued_jobs do
          donation.update!(payment_status: "succeeded", status: "complete")
        end
      end
    end

    assert_difference -> { Mails::OutboundEmail.where(action: "donation_receipt_email").count }, 1 do
      assert_difference -> { Log.of_type("email").where("message LIKE ?", "%Thank you for your donation").count }, 1 do
        assert_emails 1 do
          perform_enqueued_jobs do
            donation.update!(reservation: reservation, payment_status: "paid")
          end
        end
      end
    end

    assert donation.reload.receipt_email_sent_at.present?
    email = ActionMailer::Base.deliveries.last
    assert_equal [ reservation.email ], email.to
    assert_equal "Thank you for your donation", email.subject
  end

  test "not sending more than one confirmation email" do
    Setting.instance.update(is_routing_enabled: true)
    configure_location_service!
    reservation = reservations(:address_verification_1)

    with_stubbed_geocoding do
      assert_emails 1 do
        perform_enqueued_jobs do
          reservation.routing!
        end
      end
    end

    assert reservation.reload.confirmed_reservation_email_sent_at.present?
    assert reservation.pending_pickup?
    assert_emails 0 do
      reservation.routing!
    end
  end

  test "confirmation email sent when status is changed to routing" do
    reservation = reservations(:donation_1)
    assert_emails 1 do
      reservation.routing!
    end
    email = ActionMailer::Base.deliveries.last
    assert_equal [ reservation.email ], email.to
    assert_equal [ "example@example.com" ], email.from
    assert_equal "Your tree pickup is confirmed", email.subject
    assert_match "Tree pick-up scheduled", email.body.encoded
  end

  test "cancelled reservation email sent when status is changed to cancelled" do
    reservation = reservations(:pending_pickup_1)
    assert_emails 1 do
      reservation.cancelled!
    end
    email = ActionMailer::Base.deliveries.last
    assert_equal [ reservation.email ], email.to
    assert_equal [ "example@example.com" ], email.from
    assert_equal "Your tree pickup reservation has been cancelled", email.subject
    assert_match "Tree pick-up cancelled", email.body.encoded
  end

  test "not sending more than one cancellation email" do
    reservation = reservations(:pending_pickup_1)
    assert_emails 1 do
      perform_enqueued_jobs do
        reservation.cancelled!
      end
    end
    assert reservation.reload.cancelled_reservation_email_sent_at.present?
    assert reservation.cancelled?
    assert_emails 0 do
      reservation.pending_pickup!
      reservation.cancelled!
    end
  end

  test "force resends a confirmation email that was already sent" do
    reservation = reservations(:pending_pickup_1)
    original_sent_at = reservation.confirmed_reservation_email_sent_at
    email = ReservationsMailer.with(reservation_id: reservation.id).new_reservation_email(force: true)

    assert_emails 1 do
      email.deliver_now
    end

    assert_equal "Your tree pickup is confirmed", email.subject
    assert_operator reservation.reload.confirmed_reservation_email_sent_at, :>, original_sent_at
  end

  test "force resends a cancellation email that was already sent" do
    reservation = reservations(:cancelled_1)
    original_sent_at = reservation.cancelled_reservation_email_sent_at
    email = ReservationsMailer.with(reservation_id: reservation.id).cancelled_reservation_email(force: true)

    assert_emails 1 do
      email.deliver_now
    end

    assert_equal "Your tree pickup reservation has been cancelled", email.subject
    assert_operator reservation.reload.cancelled_reservation_email_sent_at, :>, original_sent_at
  end

  test "force resends a missing tree email as a follow-up" do
    reservation = reservations(:missing_1)
    reservation.update_column(:missing_tree_email_sent_at, 1.day.ago)
    email = ReservationsMailer.with(reservation_id: reservation.id).missing_tree_email(force: true)

    assert_emails 1 do
      email.deliver_now
    end

    assert_equal "Follow-up: We still cannot find your tree", email.subject
    assert reservation.reload.missing_tree_email_sent_at.present?
  end

  test "resend_email! delivers a confirmation email that was already sent" do
    reservation = reservations(:pending_pickup_1)
    original_sent_at = reservation.confirmed_reservation_email_sent_at

    assert_emails 1 do
      perform_enqueued_jobs { reservation.resend_email!("confirmation") }
    end

    assert_operator reservation.reload.confirmed_reservation_email_sent_at, :>, original_sent_at
  end

  test "mailers for all statuses" do
    reservation = Reservation.new(status: :reservation_form, email: "test99@example.com", name: "Test User", street: "123 Main St", city: "Anytown", state: "CA", zip: "12345", mobile: "123-456-7890", pickup_notes: "Pickup notes")

    assert_emails 0 do
      reservation.save!
    end

    assert_emails 0 do
      reservation.address_verification!
    end

    assert_emails 0 do
      reservation.donation!
    end

    assert_emails 1 do
      reservation.routing!
      assert_equal ActionMailer::Base.deliveries.last.subject, "Your tree pickup is confirmed"
    end

    assert_emails 0 do
      reservation.pending_pickup!
    end

    assert_emails 0 do
      reservation.picked_up!
    end

    assert_emails 0 do
      reservation.missing!
    end

    assert_emails 1 do
      reservation.cancelled!
      assert_equal ActionMailer::Base.deliveries.last.subject, "Your tree pickup reservation has been cancelled"
    end
  end

  private

  def readable_mail_body(email)
    [ email.text_part, email.html_part ].compact.map { |part| part.body.decoded }.join("\n").presence || email.body.decoded
  end

  def assert_inline_email_image(email, filename)
    html = email.html_part.body.decoded
    image = email.attachments[filename]

    assert image, "expected an inline attachment named #{filename}"
    assert image.inline?
    assert_includes html, %(src="#{image.url}")
    assert_includes html, %(width="#{ReservationEmailTemplate::LOGO_WIDTH}")
    assert_no_match(/data:image/, html)
  end
end

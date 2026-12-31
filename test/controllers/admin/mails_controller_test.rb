require "test_helper"

class Admin::MailsControllerTest < ActionDispatch::IntegrationTest
  setup do
    configure_email!
  end

  test "signed out visitors are sent to sign in" do
    get admin_mail_received_emails_url
    assert_redirected_to new_admin_session_url
  end

  test "a signed-in user can open the inbox" do
    sign_in(users(:user))
    get admin_mail_received_emails_url
    assert_response :success
    assert_match "No received emails.", response.body
    assert_select "#mail_unread_count .admin-nav-badge", count: 0
  end

  test "the inbox links a reservation and a contact when they are present" do
    sign_in
    reservation = reservations(:picked_up_1)
    contact = contacts(:name_and_email)
    both = receive_from(reservation.email)
    reservation_only = receive_from(reservations(:reservation_form_minimum).email)
    contact_only = receive_from(contacts(:full).email)
    neither = receive_from("stranger@example.com")

    get admin_mail_received_emails_url
    assert_response :success

    assert_select row_selector(both) do
      assert_select "a[href=?]", admin_reservation_path(reservation), text: "Reservation"
      assert_select "a[href=?]", admin_contact_path(contact), text: "Contact"
    end
    assert_select row_selector(reservation_only) do
      assert_select "a", text: "Reservation"
      assert_select "a", text: "Contact", count: 0
    end
    assert_select row_selector(contact_only) do
      assert_select "a", text: "Contact"
      assert_select "a", text: "Reservation", count: 0
    end
    assert_select row_selector(neither) do
      assert_select "a", text: "Reservation", count: 0
      assert_select "a", text: "Contact", count: 0
      assert_select "td", text: /\A\s*—\s*\z/
    end
  end

  test "the inbox shows the To address linked to the message" do
    sign_in
    received = receive_from("sender@example.com")

    get admin_mail_received_emails_url
    assert_response :success

    assert_select "th", text: "To"
    assert_select row_selector(received) do
      assert_select "td a[href=?]", admin_mail_received_email_path(received), text: "support@example.com"
    end
  end

  test "the inbox shows a dash when the To address is blank" do
    sign_in
    received = receive_from("sender@example.com")
    received.update!(to_addresses: "")

    get admin_mail_received_emails_url
    assert_response :success

    assert_select row_selector(received) do
      assert_select "td", text: /\A\s*—\s*\z/
      assert_select "a", text: "support@example.com", count: 0
    end
  end

  test "a received reply shows the outbound message it replies to" do
    sign_in
    parent = Mails::OutboundEmail.create!(
      message_id: "sent-parent@example.com",
      from_address: "example@example.com",
      to_addresses: "sender@example.com",
      subject: "Earlier note",
      sent_at: Time.current
    )
    received = receive_from("sender@example.com", in_reply_to: "<sent-parent@example.com>")

    get admin_mail_received_email_url(received)
    assert_response :success

    assert_select ".admin-detail-label", text: "In reply to"
    assert_select "a[href=?]", admin_mail_outbound_email_path(parent), text: "Earlier note"
  end

  test "a received reply shows a received message parent and reply chain" do
    sign_in
    parent = receive_from("sender@example.com", message_id: "<received-parent@example.com>", subject: "Original question")
    reply = receive_from(
      "sender@example.com",
      in_reply_to: "<received-parent@example.com>",
      references: "<received-parent@example.com>",
      subject: "Re: Original question"
    )

    get admin_mail_received_email_url(reply)
    assert_response :success
    assert_select "a[href=?]", admin_mail_received_email_path(parent), text: "Original question"

    get admin_mail_received_email_url(parent)
    assert_response :success
    assert_select ".admin-detail-label", text: "Replies"
    assert_select "a[href=?]", admin_mail_received_email_path(reply), text: "Re: Original question"
  end

  test "a received reply can find its parent through References" do
    sign_in
    parent = Mails::OutboundEmail.create!(
      message_id: "referenced-parent@example.com",
      from_address: "example@example.com",
      to_addresses: "sender@example.com",
      subject: "Earlier note",
      sent_at: Time.current
    )
    received = receive_from(
      "sender@example.com",
      references: "<older-thread@example.com> <referenced-parent@example.com>"
    )

    get admin_mail_received_email_url(received)
    assert_response :success
    assert_select "a[href=?]", admin_mail_outbound_email_path(parent), text: "Earlier note"
  end

  test "opening a message marks it read and the inbox checkbox sets both states" do
    sign_in
    received = receive_from("reader@example.com")

    get admin_mail_received_emails_url
    assert_response :success
    assert_select "#mail_unread_count .admin-nav-badge", text: "1"
    assert_select "tr.admin-mail-unread .admin-unread-dot"
    assert_select "input[type=checkbox][name=is_read][checked]", count: 0
    assert_select "button", text: "Mark unread", count: 0

    patch read_admin_mail_received_email_url(received), params: { is_read: "1" }, as: :turbo_stream
    assert_response :success
    assert received.reload.is_read
    assert_no_match "admin-mail-unread", response.body
    assert_match "checked", response.body

    get admin_mail_received_email_url(received)
    assert_response :success
    assert received.reload.is_read

    get admin_mail_received_emails_url
    assert_select "#mail_unread_count .admin-nav-badge", count: 0
    assert_select "tr.admin-mail-unread", count: 0
    assert_select "input[type=checkbox][name=is_read][checked]"

    patch read_admin_mail_received_email_url(received), as: :turbo_stream
    assert_response :success
    assert_not received.reload.is_read
    assert_match "admin-mail-unread", response.body
    assert_match "mail_unread_count", response.body

    received.mark_read!
    patch read_admin_mail_received_email_url(received), params: { is_read: "0" }
    assert_redirected_to admin_mail_received_emails_url
    assert_not received.reload.is_read
    assert_equal "Marked as unread.", flash[:notice]

    patch read_admin_mail_received_email_url(received), params: { is_read: "1" }
    assert_redirected_to admin_mail_received_emails_url
    assert received.reload.is_read
    assert_equal "Marked as read.", flash[:notice]
  end

  test "the nav unread count only includes configured recipient addresses" do
    sign_in
    Setting.instance.update!(nav_unread_email_addresses: "orders@example.com")

    receive_from("one@example.com", to: "support@example.com")
    receive_from("two@example.com", to: "orders@example.com")

    get admin_mail_received_emails_url

    assert_response :success
    assert_select "#mail_unread_count .admin-nav-badge", text: "1"
  end

  test "the nav unread count includes every address when none are configured" do
    sign_in
    Setting.instance.update!(nav_unread_email_addresses: "")

    receive_from("one@example.com", to: "support@example.com")
    receive_from("two@example.com", to: "orders@example.com")

    get admin_mail_received_emails_url

    assert_response :success
    assert_select "#mail_unread_count .admin-nav-badge", text: "2"
  end

  test "compose stores a full outbox row linked to the reservation" do
    sign_in
    reservation = reservations(:reservation_form_minimum)

    assert_difference -> { Mails::OutboundEmail.count }, 1 do
      with_test_delivery do
        post admin_mail_outbound_emails_url, params: {
          to: reservation.email,
          subject: "Pickup update",
          body: "We will be there Saturday.",
          file: "ignored.txt"
        }
      end
    end

    outbound = Mails::OutboundEmail.order(:id).last
    assert_redirected_to admin_mail_outbound_email_url(outbound)
    assert_includes outbound.body, "We will be there Saturday."
    assert outbound.full_copy
    assert_equal reservation.id, outbound.reservation_id
    assert_empty ActionMailer::Base.deliveries.last.attachments
  end

  test "compose refuses incomplete messages" do
    sign_in

    assert_no_difference -> { Mails::OutboundEmail.count } do
      with_test_delivery do
        post admin_mail_outbound_emails_url, params: { to: "not-an-email", subject: "", body: "" }
      end
    end

    assert_response :unprocessable_entity
    assert_match "Enter a recipient, subject, and message.", response.body
  end

  test "a reply stores the body and threading headers" do
    sign_in
    received = receive_from(reservations(:reservation_form_minimum).email)

    assert_difference -> { Mails::OutboundEmail.count }, 1 do
      with_test_delivery do
        post admin_mail_received_email_replies_url(received), params: { body: "Glad to help." }
      end
    end

    outbound = Mails::OutboundEmail.order(:id).last
    assert_redirected_to admin_mail_outbound_email_url(outbound)
    assert_includes outbound.body, "Glad to help."
    assert_equal received.id, outbound.received_email_id
    assert_equal received.message_id, outbound.in_reply_to
    assert_includes outbound.references_header, received.message_id
    assert_empty ActionMailer::Base.deliveries.last.attachments
  end

  test "update sets and clears reservation and contact links" do
    sign_in
    received = receive_from("stranger@example.com")

    patch admin_mail_received_email_url(received), params: {
      reservation_email: reservations(:reservation_form_minimum).email,
      contact_email: contacts(:full).email,
      reservation_id: reservations(:picked_up_1).id,
      contact_id: contacts(:name_and_email).id
    }

    received.reload
    assert_redirected_to admin_mail_received_email_url(received)
    assert_equal reservations(:reservation_form_minimum).id, received.reservation_id
    assert_equal contacts(:full).id, received.contact_id

    patch admin_mail_received_email_url(received), params: {
      reservation_email: "",
      contact_email: ""
    }
    received.reload
    assert_nil received.reservation_id
    assert_nil received.contact_id

    patch admin_mail_received_email_url(received), params: {
      reservation_email: "nobody@example.com",
      contact_email: contacts(:full).email
    }
    received.reload
    assert_nil received.reservation_id
    assert_equal contacts(:full).id, received.contact_id
    assert_match "No reservation matches nobody@example.com.", flash[:alert]
  end

  test "the outbox does not render a template body" do
    sign_in
    with_test_delivery do
      SettingsMailer.test_email("person@example.com").deliver_now
    end
    outbound = Mails::OutboundEmail.order(:id).last

    get admin_mail_outbound_email_url(outbound)
    assert_response :success
    assert_match "This send was recorded without the message body.", response.body
    assert_no_match(/This is a test message/, response.body)
    assert_no_match(/Email settings are working/, response.body)

    get admin_mail_received_emails_url
    assert_response :success
    assert_no_match(/This is a test message/, response.body)
    assert_no_match(/Email settings are working/, response.body)
  end

  test "destroy removes a received email" do
    sign_in
    received = receive_from("delete-me@example.com")

    assert_difference -> { Mails::ReceivedEmail.count }, -1 do
      delete admin_mail_received_email_url(received)
    end

    assert_redirected_to admin_mail_received_emails_url
    assert_equal "Email deleted.", flash[:notice]
  end

  test "destroy removes an outbound email" do
    sign_in
    with_test_delivery do
      SettingsMailer.test_email("person@example.com").deliver_now
    end
    outbound = Mails::OutboundEmail.order(:id).last

    assert_difference -> { Mails::OutboundEmail.count }, -1 do
      delete admin_mail_outbound_email_url(outbound)
    end

    assert_redirected_to admin_mail_outbound_emails_url
    assert_equal "Email deleted.", flash[:notice]
  end

  private

  def row_selector(email)
    "##{ActionView::RecordIdentifier.dom_id(email)}"
  end

  def receive_from(from, to: "support@example.com", message_id: nil, in_reply_to: nil, references: nil, subject: "Question")
    mail = Mail.new do
      from from
      to to
      subject subject
      body "Hello there"
    end
    mail.message_id = message_id if message_id
    mail.in_reply_to = in_reply_to if in_reply_to
    mail.references = references if references
    inbound = ActionMailbox::InboundEmail.create_and_extract_message_id!(mail.to_s, status: :processing)
    ApplicationMailbox.route inbound
    Mails::ReceivedEmail.find_by!(inbound_email: inbound)
  end
end

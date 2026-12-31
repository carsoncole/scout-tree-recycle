require "test_helper"

class Mails::ReceivedEmailTest < ActiveSupport::TestCase
  test "a direct message links the contact and the latest reservation" do
    older = reservations(:picked_up_1)
    newer = reservations(:reservation_form_minimum)
    newer.update_columns(email: older.email, created_at: older.created_at + 1.day)

    received = receive_from(older.email, message_id: "direct-1@example.com")

    assert_equal contacts(:name_and_email).id, received.contact_id
    assert_equal newer.id, received.reservation_id
    assert_equal "Received", received.type_label
    assert_not_includes Mails::ReceivedEmail.column_names, "body"
  end

  test "a reply copies the outbound links instead of a newer reservation" do
    older = reservations(:picked_up_1)
    newer = reservations(:reservation_form_minimum)
    newer.update_columns(email: older.email, created_at: older.created_at + 1.day)
    Mails::OutboundEmail.create!(
      message_id: "sent-parent@example.com",
      from_address: "example@example.com",
      to_addresses: older.email,
      subject: "Earlier note",
      sent_at: Time.current,
      full_copy: true,
      body: "Earlier",
      reservation: older,
      contact: nil
    )

    received = receive_from(
      older.email,
      message_id: "inbound-reply@example.com",
      in_reply_to: "<sent-parent@example.com>"
    )

    assert_equal older.id, received.reservation_id
    assert_nil received.contact_id
    assert_equal "Reply", received.type_label
    assert_equal "sent-parent@example.com", received.in_reply_to
  end

  test "a reply with no parent links falls back to the address" do
    older = reservations(:picked_up_1)
    Mails::OutboundEmail.create!(
      message_id: "unlinked-parent@example.com",
      from_address: "example@example.com",
      to_addresses: older.email,
      subject: "Earlier note",
      sent_at: Time.current,
      full_copy: false,
      reservation: nil,
      contact: nil
    )

    received = receive_from(
      older.email,
      message_id: "fallback-reply@example.com",
      in_reply_to: "<unlinked-parent@example.com>"
    )

    assert_equal older.id, received.reservation_id
    assert_equal contacts(:name_and_email).id, received.contact_id
  end

  test "a reply without In-Reply-To finds its parent through References" do
    parent = Mails::OutboundEmail.create!(
      message_id: "referenced-parent@example.com",
      from_address: "example@example.com",
      to_addresses: "trip.wilson@example.com",
      subject: "Earlier note",
      sent_at: Time.current,
      full_copy: true,
      reservation: reservations(:picked_up_1)
    )

    received = receive_from(
      "trip.wilson@example.com",
      message_id: "references-reply@example.com",
      references: "<older-thread@example.com> <referenced-parent@example.com>"
    )

    assert received.reply?
    assert_equal "Reply", received.type_label
    assert_equal "<older-thread@example.com> <referenced-parent@example.com>", received.references_header
    assert_equal parent, received.parent_email
    assert_equal parent.reservation_id, received.reservation_id
  end

  test "a reply to a received email links to that message" do
    parent = receive_from("trip.wilson@example.com", message_id: "received-parent@example.com")
    parent.update!(reservation: reservations(:reservation_form_minimum), contact: contacts(:full))

    received = receive_from(
      "trip.wilson@example.com",
      message_id: "received-reply@example.com",
      in_reply_to: "<received-parent@example.com>"
    )

    assert_equal parent, received.parent_email
    assert_nil received.parent_outbound
    assert_equal parent.reservation_id, received.reservation_id
    assert_equal parent.contact_id, received.contact_id
    assert_includes parent.reply_emails, received
  end

  test "message id matching ignores case" do
    parent = Mails::OutboundEmail.create!(
      message_id: "Mixed-Case-Parent@Example.com",
      from_address: "example@example.com",
      to_addresses: "trip.wilson@example.com",
      subject: "Earlier note",
      sent_at: Time.current,
      full_copy: false
    )

    received = receive_from(
      "trip.wilson@example.com",
      message_id: "case-reply@example.com",
      in_reply_to: "<mixed-case-parent@example.com>"
    )

    assert_equal parent, received.parent_email
    assert_includes parent.reply_emails, received
  end

  test "recording the same inbound email twice keeps one row" do
    received = receive_from("trip.wilson@example.com", message_id: "once@example.com")

    assert_no_difference -> { Mails::ReceivedEmail.count } do
      again = Mails::ReceivedEmail.record_inbound!(received.inbound_email)
      assert_equal received.id, again.id
    end
  end

  test "html-only mail is shown as text" do
    mail = Mail.new do
      from "trip.wilson@example.com"
      to "support@example.com"
      subject "Html"
      message_id "<html-only@example.com>"
      content_type "text/html; charset=UTF-8"
      body "<p>Hello <script>alert(1)</script>there</p>"
    end
    inbound = ActionMailbox::InboundEmail.create_and_extract_message_id!(mail.to_s, status: :processing)
    received = Mails::ReceivedEmail.record_inbound!(inbound)

    assert_includes received.display_body, "Hello"
    assert_includes received.display_body, "there"
    assert_not_includes received.display_body, "<script>"
    assert_not_includes received.display_body, "<p>"
  end

  test "a new message stays unread until it is opened, then can be marked unread" do
    received = receive_from("trip.wilson@example.com", message_id: "unread-state@example.com")
    assert_not received.is_read

    streams = capture_turbo_stream_broadcasts(Mails::ReceivedEmail::STREAM) do
      received.mark_read!
    end

    assert received.reload.is_read
    targets = streams.map { |stream| stream["target"] }
    assert_includes targets, "mail_unread_count"
    assert_includes targets, ActionView::RecordIdentifier.dom_id(received)

    assert_no_changes -> { received.reload.updated_at } do
      received.mark_read!
    end

    streams = capture_turbo_stream_broadcasts(Mails::ReceivedEmail::STREAM) do
      received.mark_unread!
    end

    assert_not received.reload.is_read
    assert_includes streams.map { |stream| stream["target"] }, ActionView::RecordIdentifier.dom_id(received)
  end

  test "recording a message broadcasts the inbox row and the unread count" do
    streams = capture_turbo_stream_broadcasts(Mails::ReceivedEmail::STREAM) do
      receive_from("trip.wilson@example.com", message_id: "unread-broadcast@example.com")
    end

    actions = streams.map { |stream| [ stream["action"], stream["target"] ] }
    assert_includes actions, [ "replace", "mail_unread_count" ]
    assert_includes actions, [ "prepend", "received_email_rows" ]
    assert_includes actions, [ "remove", "received_emails_empty" ]
  end

  test "the nav unread count only includes mail sent to the configured addresses" do
    Setting.instance.update!(nav_unread_email_addresses: "orders@example.com\nSUPPORT@example.com")

    receive_from("one@example.com", message_id: "nav-other@example.com", to: "newsletter@example.com")
    matching = receive_from("two@example.com", message_id: "nav-match@example.com", to: "Orders@Example.com")
    receive_from("three@example.com", message_id: "nav-second-match@example.com", to: "support@example.com")

    assert_equal 2, Mails::ReceivedEmail.unread_count_for_nav

    matching.mark_read!

    assert_equal 1, Mails::ReceivedEmail.unread_count_for_nav
  end

  test "the nav unread count matches one address inside a multi-recipient To header" do
    Setting.instance.update!(nav_unread_email_addresses: "orders@example.com")
    receive_from("one@example.com", message_id: "nav-multi@example.com", to: "support@example.com, orders@example.com")

    assert_equal 1, Mails::ReceivedEmail.unread_count_for_nav
  end

  test "the nav unread count includes every address when none are configured" do
    Setting.instance.update!(nav_unread_email_addresses: "")

    receive_from("one@example.com", message_id: "nav-all-1@example.com", to: "support@example.com")
    receive_from("two@example.com", message_id: "nav-all-2@example.com", to: "orders@example.com")

    assert_equal 2, Mails::ReceivedEmail.unread_count_for_nav
  end

  private

  def receive_from(from, message_id:, in_reply_to: nil, references: nil, to: "support@example.com")
    mail = Mail.new do
      from from
      to to
      subject "Question"
      body "Hello there"
      message_id "<#{message_id}>"
    end
    mail.in_reply_to = in_reply_to if in_reply_to
    mail.references = references if references
    inbound = ActionMailbox::InboundEmail.create_and_extract_message_id!(mail.to_s, status: :processing)
    Mails::ReceivedEmail.record_inbound!(inbound)
  end
end

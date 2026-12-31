module Mails
  class ReceivedEmail < ApplicationRecord
    include Mails::Linkable
    include Mails::Threadable

    belongs_to :inbound_email, class_name: "ActionMailbox::InboundEmail"
    belongs_to :reservation, optional: true
    belongs_to :contact, optional: true
    has_many :outbound_emails, class_name: "Mails::OutboundEmail", dependent: :nullify

    # Signed-in admin pages subscribe to this stream for the nav badge and inbox.
    STREAM = "mails_received"

    scope :recent_first, -> { order(received_at: :desc, id: :desc) }
    scope :unread, -> { where(is_read: false) }
    scope :for_to_address, ->(address) { address.present? ? where(to_addresses: address) : all }

    # Matches messages whose To header contains any of the given addresses.
    # A message can be addressed to more than one recipient, so the stored
    # comma-separated value is split and compared address by address.
    scope :to_any_address, ->(addresses) {
      normalized = Array(addresses).map { |address| address.to_s.strip.downcase }.reject(&:blank?).uniq

      if normalized.empty?
        all
      else
        placeholders = Array.new(normalized.size, "?").join(", ")
        where(
          "EXISTS (SELECT 1 FROM unnest(string_to_array(lower(#{quoted_table_name}.to_addresses), ',')) AS to_address " \
          "WHERE btrim(to_address) IN (#{placeholders}))",
          *normalized
        )
      end
    }

    def self.to_addresses_present
      pluck(:to_addresses).flat_map { |value| value.to_s.split(",").map(&:strip) }.reject(&:blank?).uniq.sort
    end

    # Count shown in the main navigation. When settings name one or more
    # addresses, only unread mail sent to those addresses is counted.
    def self.unread_count_for_nav
      addresses = Array(Setting.instance&.nav_unread_email_address_list)
      addresses.any? ? unread.to_any_address(addresses).count : unread.count
    end

    after_commit :broadcast_new_received_email, on: :create
    after_commit :broadcast_read_state, on: :update

    def self.record_inbound!(inbound_email)
      return if inbound_email.blank?

      existing = find_by(inbound_email_id: inbound_email.id)
      return existing if existing

      mail = inbound_email.mail
      create!(
        inbound_email: inbound_email,
        message_id: Mails::MessageId.normalize(mail.message_id) || inbound_email.message_id,
        from_address: Mails::AddressLink.normalize(Array(mail.from).first),
        to_addresses: Array(mail.to).compact.join(", "),
        subject: mail.subject,
        in_reply_to: Mails::MessageId.normalize(mail.in_reply_to),
        references_header: Mails::MessageId.bracket_list(mail.references).presence,
        received_at: mail.date || inbound_email.created_at || Time.current,
        **links_for(mail)
      )
    rescue ActiveRecord::RecordNotUnique
      find_by(inbound_email_id: inbound_email.id)
    end

    def self.links_for(mail)
      parent = Mails::Threading.find_parent(in_reply_to: mail.in_reply_to, references: mail.references)
      if parent && (parent.reservation_id.present? || parent.contact_id.present?)
        { reservation_id: parent.reservation_id, contact_id: parent.contact_id }
      else
        Mails::AddressLink.link_for(Array(mail.from).first)
      end
    end

    def self.parent_outbound_for(mail)
      parent = Mails::Threading.find_parent(in_reply_to: mail.in_reply_to, references: mail.references)
      parent if parent.is_a?(Mails::OutboundEmail)
    end

    def corresponded_at
      received_at
    end

    def correspondent
      from_address
    end

    def type_label
      reply? ? "Reply" : "Received"
    end

    def reply?
      in_reply_to.present? || references_header.present?
    end

    # Opening the message page marks it read. The inbox can set it back.
    def mark_read!
      update!(is_read: true) unless is_read?
    end

    def mark_unread!
      update!(is_read: false) if is_read?
    end

    def parent_outbound
      parent = parent_email
      parent if parent.is_a?(Mails::OutboundEmail)
    end

    def reply_emails
      sent = outbound_emails.to_a
      received = Mails::Threading.received_replies_to(message_id).reject { |email| email.id == id }
      (sent + received).uniq.sort_by { |email| email.corresponded_at || Time.zone.at(0) }
    end

    def reply_address
      mail = inbound_email.mail
      Array(mail.reply_to).presence&.first || Array(mail.from).first || from_address
    rescue StandardError
      from_address
    end

    # Text for display. HTML is reduced to text so the admin page never
    # renders the sender's markup.
    def display_body
      mail = inbound_email.mail
      text = if (part = mail.text_part)
        part.decoded
      elsif (part = mail.html_part)
        strip_html(part.decoded)
      elsif mail.mime_type.to_s.downcase == "text/html"
        strip_html(mail.decoded)
      else
        mail.decoded
      end
      text.to_s
    rescue StandardError
      ""
    end

    private

    def broadcast_new_received_email
      broadcast_unread_count
      broadcast_prepend_to STREAM,
        target: "received_email_rows",
        partial: "admin/mails/received_emails/row",
        locals: { email: self }
      broadcast_remove_to STREAM, target: "received_emails_empty"
    rescue StandardError => error
      Rails.logger.error("Received email broadcast failed: #{error.message}")
    end

    def broadcast_read_state
      return unless saved_change_to_is_read?

      broadcast_unread_count
      broadcast_replace_to STREAM,
        target: self,
        partial: "admin/mails/received_emails/row",
        locals: { email: self }
    rescue StandardError => error
      Rails.logger.error("Received email broadcast failed: #{error.message}")
    end

    def broadcast_unread_count
      broadcast_replace_to STREAM,
        target: "mail_unread_count",
        partial: "admin/mails/unread_count",
        locals: { count: self.class.unread_count_for_nav }
    end

    def strip_html(html)
      ActionController::Base.helpers.strip_tags(html.to_s)
    end
  end
end

module Mails
  # Finds the earlier message an email replies to. In-Reply-To wins over
  # References, and the closest reference is tried first. Matching ignores
  # case because mail servers sometimes normalize Message-ID casing.
  module Threading
    module_function

    def find_parent(in_reply_to: nil, references: nil, excluding: nil)
      parent_message_ids(in_reply_to: in_reply_to, references: references).each do |token|
        parent = find_by_message_id(token, excluding: excluding)
        return parent if parent
      end
      nil
    end

    def find_by_message_id(token, excluding: nil)
      normalized = Mails::MessageId.normalize(token)
      return if normalized.blank?

      [ Mails::OutboundEmail, Mails::ReceivedEmail ].each do |klass|
        scope = klass.where("LOWER(message_id) = ?", normalized.downcase)
        if excluding.is_a?(klass) && excluding.persisted?
          scope = scope.where.not(id: excluding.id)
        end
        match = scope.order(id: :desc).first
        return match if match
      end

      nil
    end

    def parent_message_ids(in_reply_to: nil, references: nil)
      ids = []
      ids << Mails::MessageId.normalize(in_reply_to)
      ids.concat(Mails::MessageId.ids(references).reverse)
      ids.compact_blank.uniq
    end

    # Received messages whose In-Reply-To or References point at the given
    # message. Used to show replies on the parent's page.
    def received_replies_to(message_id)
      token = Mails::MessageId.normalize(message_id)
      return [] if token.blank?

      pattern = "%#{ActiveRecord::Base.sanitize_sql_like(token)}%"
      candidates = Mails::ReceivedEmail.where(
        "LOWER(in_reply_to) = :token OR references_header ILIKE :pattern",
        token: token.downcase,
        pattern: pattern
      ).to_a

      candidates.select do |email|
        next false if email.message_id.present? && email.message_id.casecmp?(token)

        email.in_reply_to.to_s.casecmp?(token) ||
          Mails::MessageId.ids(email.references_header).any? { |id| id.casecmp?(token) }
      end
    end
  end
end

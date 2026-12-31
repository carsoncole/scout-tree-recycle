module Mails
  # Shared reply threading for archived mail. Both directions of the archive
  # store the standard In-Reply-To and References headers, so a message can
  # find its parent whether that parent was received or sent.
  module Threadable
    extend ActiveSupport::Concern

    def parent_email
      Mails::Threading.find_parent(
        in_reply_to: in_reply_to,
        references: references_header,
        excluding: self
      )
    end

    def parent_message_ids
      Mails::Threading.parent_message_ids(in_reply_to: in_reply_to, references: references_header)
    end
  end
end

class AddReferencesHeaderToMailsReceivedEmails < ActiveRecord::Migration[8.1]
  def change
    add_column :mails_received_emails, :references_header, :text
  end
end

class AddNavUnreadEmailAddressesToSettings < ActiveRecord::Migration[8.1]
  def change
    add_column :settings, :nav_unread_email_addresses, :text
  end
end

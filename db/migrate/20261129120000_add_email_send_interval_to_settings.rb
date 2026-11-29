class AddEmailSendIntervalToSettings < ActiveRecord::Migration[8.1]
  def change
    add_column :settings, :email_send_interval, :decimal, precision: 6, scale: 2, default: 0.5
  end
end

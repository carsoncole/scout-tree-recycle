class AddDonationReminderEmailSentAtToReservations < ActiveRecord::Migration[8.1]
  def change
    add_column :reservations, :donation_reminder_email_sent_at, :datetime
  end
end

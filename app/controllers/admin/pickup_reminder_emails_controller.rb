class Admin::PickupReminderEmailsController < Admin::BaseController
  def index
    @pickup_reminder_count = Reservation.pickup_reminder_pending.count
    @pickup_reminder_template = ReservationEmailTemplate.find_by(name: "pickup_reminder_email")
    setting = Setting.instance
    @emailing_enabled = setting.is_emailing_enabled?
    @email_batch_quantity = setting.email_batch_quantity
    @pickup_reminder_batch_size = setting.email_batch_size(@pickup_reminder_count)
  end
end

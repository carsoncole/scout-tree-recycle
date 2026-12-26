class SendPickupReminderEmailsJob < ApplicationJob
  queue_as :default

  # The queue database has one writer. Wait out a lock, then try the whole
  # batch again. Reservations already marked sent are skipped when delivered.
  retry_on ActiveRecord::StatementTimeout, wait: 30.seconds, attempts: 8

  def perform
    setting = Setting.instance
    return unless setting&.is_emailing_enabled?
    return unless setting.email_configured?
    return unless ReservationEmailTemplate.published.exists?(name: "pickup_reminder_email")

    reservations = Reservation.pickup_reminder_pending.order(:email).limit(setting.email_batch_quantity)
    deliveries = reservations.map do |reservation|
      ReservationsMailer.with(reservation_id: reservation.id).pickup_reminder_email
    end
    deliver_all_later_in_slices(deliveries)
  end
end

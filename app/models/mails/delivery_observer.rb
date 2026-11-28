module Mails
  # Records a successful delivery. Recording errors are logged and swallowed
  # so a bookkeeping failure cannot fail the send.
  #
  # Mail still notifies observers when perform_deliveries is false. Those
  # calls are suppressed sends, and archiving them makes correspondence
  # show an email that was never handed to the delivery service.
  class DeliveryObserver
    def self.delivered_email(mail)
      return unless mail.perform_deliveries

      Mails::OutboundEmail.record_delivery!(mail)
    rescue StandardError => error
      Rails.logger.error("Outbound email could not be recorded: #{error.class}: #{error.message}")
    end
  end
end

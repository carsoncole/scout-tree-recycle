class SendMarketingEmail1Job < ApplicationJob
  queue_as :default

  # The queue database has one writer. Wait out a lock, then try the whole
  # batch again. Contacts already marked sent are skipped when delivered.
  retry_on ActiveRecord::StatementTimeout, wait: 30.seconds, attempts: 8

  def perform(*args)
    setting = Setting.instance
    return unless setting&.is_emailing_enabled?
    return unless setting.email_configured?
    return unless MarketingEmailTemplate.published.exists?(name: "marketing_email_1")

    contacts = Contact.marketing_subscribed.with_marketable_email_domain.where(marketing_1_email_sent_at: nil).order(:email).limit(setting.email_batch_quantity)
    deliveries = contacts.map { |contact| MarketingMailer.with(contact_id: contact.id).marketing_email_1 }
    deliver_all_later_in_slices(deliveries)
  end
end

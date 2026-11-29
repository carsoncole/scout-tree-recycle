# Delivers a single marketing email, then pauses before releasing the worker so a
# batch is spread out instead of hitting the mail provider all at once. The
# interval comes from Settings and is read on every send, so changes apply to the
# rest of a batch that is already queued. An interval of 0 disables the pause.
class MarketingMailDeliveryJob < ActionMailer::MailDeliveryJob
  around_perform do |_job, block|
    block.call
    interval = Setting.instance&.email_send_interval.to_f
    sleep(interval) if interval.positive?
  end
end

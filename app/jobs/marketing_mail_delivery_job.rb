# Delivers one marketing email, then waits for Pause Between Marketing Emails
# before the worker can take another. The wait is the setting value in
# seconds. Zero sends the next email without waiting. Every outbound email
# shares one Solid Queue slot, so a second email cannot start during the wait.
class MarketingMailDeliveryJob < ActionMailer::MailDeliveryJob
  # Connection and timeout failures are retried with a growing wait. The
  # mailer skips a contact already marked sent, so a retry after a recorded
  # delivery does not send again.
  RETRYABLE_DELIVERY_ERRORS = [
    Timeout::Error,
    SocketError,
    EOFError,
    Errno::ECONNRESET,
    Errno::ECONNREFUSED,
    Errno::ECONNABORTED,
    Errno::EHOSTUNREACH,
    Errno::ENETUNREACH,
    Errno::ETIMEDOUT,
    Errno::EPIPE,
    Net::SMTPServerBusy,
    OpenSSL::SSL::SSLError
  ].freeze

  retry_on(*RETRYABLE_DELIVERY_ERRORS, wait: :polynomially_longer, attempts: 8)

  around_perform do |job, block|
    block.call
    pause = job.pause_seconds
    sleep(pause) if pause.positive?
  end

  def pause_seconds
    Setting.instance&.email_send_interval.to_f
  end
end

# One email at a time, ahead of other background work, so the marketing pause
# is the time from one send to the next. The slot covers a slow SMTP session
# and is released when the job finishes, which is after the pause. The
# subclass is set explicitly because it is already loaded above.
[ ActionMailer::MailDeliveryJob, MarketingMailDeliveryJob ].each do |job_class|
  job_class.limits_concurrency to: 1, key: "outbound_email", duration: 10.minutes
  job_class.queue_with_priority(-1)
end

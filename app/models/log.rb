class Log < ApplicationRecord
  TYPES = %w[error sms email configuration system reservation donation job].freeze

  belongs_to :reservation, optional: true
  belongs_to :contact, optional: true

  attribute :environment, :string, default: Rails.env
  attribute :severity, :string, default: "info"
  attribute :log_type, :string, default: "error"

  validates :log_type, inclusion: { in: TYPES }

  scope :of_type, ->(type) { where(log_type: type) if type.present? }
  scope :for_reservation, ->(reservation_id) { where(reservation_id:) if reservation_id.present? }
  scope :recent_first, -> { order(created_at: :desc) }

  attr_accessor :skip_notification

  after_create :notify_admins!, unless: :skip_notification

  # Bulk-delete selected logs. Blank or non-numeric ids are ignored.
  # Returns the number of logs removed.
  def self.destroy_selected(ids)
    ids = Array(ids).flatten.map { |id| id.to_s.strip }.select { |id| id.match?(/\A\d+\z/) }.uniq
    return 0 if ids.empty?

    where(id: ids).delete_all
  end

  def self.type_options
    TYPES.map { |type| [ type.humanize, type ] }
  end

  private

  def notify_admins!
    setting = Setting.instance
    return unless log_type == "error"
    return unless setting&.email_configured?
    return unless User.where(is_emailed_error_logs: true).exists?

    LogNotificationJob.perform_later(log_id: id)
  rescue StandardError => e
    # A notification problem must not fail the Log write (which can itself be
    # happening while another error is being reported).
    Rails.logger.error("Log notification could not be enqueued: #{e.class}: #{e.message}")
  end
end

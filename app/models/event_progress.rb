# Builds the ordered checklist for running a tree recycling event. Each step
# delegates its status to the model that owns the underlying data (Setting,
# Contact, or Reservation) and adds the links an organizer needs to act.
class EventProgress
  Step = Struct.new(
    :key, :title, :description, :status, :tone, :status_label, :summary, :actions, :available,
    keyword_init: true
  ) do
    def complete?
      tone == :complete
    end

    def actionable?
      !complete? && available != false
    end
  end

  def initialize(setting = Setting.instance)
    @setting = setting
  end

  def steps
    @steps ||= [
      event_details_step,
      reservations_step,
      marketing_email_step(1),
      marketing_email_step(2),
      pickup_reminder_step,
      pickup_details_step,
      pickups_step,
      disable_reservations_step
    ]
  end

  def completed_count
    steps.count(&:complete?)
  end

  def total_count
    steps.size
  end

  def progress_percent
    return 0 if total_count.zero?

    (completed_count.to_f / total_count * 100).round
  end

  # First step that still needs attention and is available to act on.
  def next_step
    steps.find(&:actionable?)
  end

  # First incomplete step that is waiting for its scheduled window.
  def waiting_step
    steps.find { |step| !step.complete? && !step.actionable? }
  end

  private

  def event_details_step
    missing = @setting.missing_event_site_details
    status = @setting.event_details_status
    complete = status == :complete
    labels = missing.map { |item| item[:label] }

    build_step(
      key: :event_details,
      title: "Confirm new event details",
      description: "Confirm the minimum required site and event details before taking reservations.",
      status: status,
      tone: complete ? :complete : :attention,
      status_label: complete ? "Ready" : "Needs details",
      summary: complete ? "Required site and event details are complete." : "Missing: #{labels.to_sentence}.",
      actions: [
        action("Edit event details", admin_settings_section_path("event")),
        action("Edit site details", admin_settings_section_path("site_details")),
        action("Edit organization", admin_settings_section_path("organization"))
      ]
    )
  end

  def reservations_step
    status = @setting.reservations_status
    enabled = status == :enabled
    closed_after_pickups = !enabled && @setting.pickups_commenced?

    build_step(
      key: :reservations,
      title: "Enable reservations",
      description: "Open the reservations site so families can reserve a tree pickup.",
      status: status,
      tone: enabled || closed_after_pickups ? :complete : :pending,
      status_label: reservations_status_label(enabled, closed_after_pickups),
      summary: reservations_summary(enabled, closed_after_pickups),
      actions: [
        action("Manage reservations", admin_settings_section_path("event")),
        action("View reservations site", root_path, external: true)
      ]
    )
  end

  def marketing_email_step(number)
    status = Contact.marketing_email_status(number)
    counts = Contact.marketing_email_counts(number)
    total = counts[:total]
    sent = counts[:sent]
    pending = counts[:pending]

    summary = if total.zero?
      "No subscribed contacts with a mailable address."
    elsif pending.zero?
      "#{sent} of #{total} contacts emailed."
    elsif sent.positive?
      "#{sent} of #{total} sent — #{pending} remaining."
    else
      "#{total} contacts waiting to be emailed."
    end

    build_step(
      key: number == 1 ? :marketing_email_1 : :marketing_email_2,
      title: "Send marketing email #{number}",
      description: number == 1 ? "Announce the event to contacts." : "Send the deadline reminder to contacts.",
      status: status,
      tone: marketing_status_tone(status),
      status_label: marketing_status_label(status),
      summary: summary,
      actions: [
        action("Open marketing email #{number}", admin_marketing_index_path),
        action("Email settings", admin_settings_section_path("email"))
      ]
    )
  end

  def pickup_reminder_step
    status = Reservation.pickup_reminder_status
    counts = Reservation.pickup_reminder_counts
    total = counts[:total]
    sent = counts[:sent]
    pending = counts[:pending]
    actions = [
      action("Open pickup reminder emails", pickup_reminder_email_admin_reservations_path),
      action("View reservations", admin_reservations_path)
    ]

    if status == :not_started && !@setting.pickup_reminder_active? && !@setting.pickups_commenced?
      starts_at = @setting.pickup_reminder_send_starts_at
      scheduled_summary = if starts_at
        "Opens 3 days before pickups begin on #{starts_at.in_time_zone.strftime('%b %-d, %-l:%M %p')}. #{total} active reservations are waiting."
      else
        "Set the event pickup start time to schedule pickup reminders 3 days before pickups begin."
      end

      return build_step(
        key: :pickup_reminder,
        title: "Send pickup reminder email",
        description: "Remind active reservation holders about pickup details and tree preparation #{Setting::PICKUP_REMINDER_LEAD_DAYS} days before pickups begin.",
        status: :scheduled,
        tone: :pending,
        status_label: starts_at ? "Opens #{starts_at.in_time_zone.strftime('%b %-d')}" : "Not scheduled",
        summary: scheduled_summary,
        actions: actions,
        available: false
      )
    end

    summary = if total.zero?
      "No active reservations are waiting for a pickup reminder."
    elsif pending.zero?
      "#{sent} of #{total} active reservations reminded."
    elsif sent.positive?
      "#{sent} of #{total} sent — #{pending} remaining."
    else
      "#{total} active reservations waiting for a reminder."
    end

    build_step(
      key: :pickup_reminder,
      title: "Send pickup reminder email",
      description: "Remind active reservation holders about pickup details and tree preparation #{Setting::PICKUP_REMINDER_LEAD_DAYS} days before pickups begin.",
      status: status,
      tone: reminder_status_tone(status),
      status_label: reminder_status_label(status),
      summary: summary,
      actions: actions
    )
  end

  def pickup_details_step
    missing = @setting.missing_pickup_details
    status = @setting.pickup_details_status
    ready = status == :ready

    pickup_detail_paths = {
      driver_secret_key: admin_settings_section_path("pickups"),
      zones: admin_zones_path,
      routes: admin_routes_path,
      drivers: admin_drivers_path
    }

    actions = missing.map do |item|
      action("Add #{item[:label]}", pickup_detail_paths.fetch(item[:key]))
    end
    actions << action("Open pickups settings", admin_settings_section_path("pickups"))

    build_step(
      key: :pickup_details,
      title: "Confirm pickup site details",
      description: "Confirm the portal password, plus at least one zone, route, and driver.",
      status: status,
      tone: ready ? :complete : :attention,
      status_label: ready ? "Ready" : "Needs details",
      summary: ready ? "Pickup site details are ready for drivers." : "Missing: #{missing.map { |item| item[:label] }.to_sentence}.",
      actions: actions
    )
  end

  def pickups_step
    status = @setting.pickups_status
    enabled = status == :enabled

    build_step(
      key: :pickups,
      title: "Enable pickups",
      description: "Turn on the driver pickups portal for pickup day.",
      status: status,
      tone: enabled ? :complete : :pending,
      status_label: enabled ? "Enabled" : "Disabled",
      summary: enabled ? "The pickups portal is live for drivers." : "The pickups portal is currently disabled.",
      actions: [
        action("Manage pickups portal", admin_settings_section_path("pickups")),
        action("Open pickups portal", pickups_root_path, external: true)
      ]
    )
  end

  def disable_reservations_step
    status = @setting.disable_reservations_status
    open_to_close = status == :due

    summary = case status
    when :closed
      "Reservations are disabled."
    when :due
      "Pickups have commenced. Disable reservations so new signups stop."
    else
      "Reservations are open. Disable them once pickups begin."
    end

    build_step(
      key: :disable_reservations,
      title: "Disable reservations",
      description: "Close the reservations site once pickups have commenced.",
      status: status,
      tone: { closed: :complete, due: :attention, open: :pending }.fetch(status),
      status_label: { closed: "Closed", due: "Close now", open: "Open" }.fetch(status),
      summary: summary,
      actions: [
        action("Manage reservations", admin_settings_section_path("event")),
        action("View reservations", admin_reservations_path)
      ]
    )
  end

  def reservations_status_label(enabled, closed_after_pickups)
    return "Enabled" if enabled
    return "Closed for pickup" if closed_after_pickups

    "Disabled"
  end

  def reservations_summary(enabled, closed_after_pickups)
    return "The reservations site is accepting new reservations." if enabled
    return "Reservations were open for signups and are now closed for pickup day." if closed_after_pickups

    "Reservations are currently closed."
  end

  def marketing_status_tone(status)
    case status
    when :sent then :complete
    when :in_progress then :in_progress
    else :pending
    end
  end

  def marketing_status_label(status)
    {
      sent: "All sent",
      in_progress: "In progress",
      not_started: "Not started",
      no_recipients: "No contacts"
    }.fetch(status)
  end

  def reminder_status_tone(status)
    case status
    when :sent then :complete
    when :in_progress then :in_progress
    else :pending
    end
  end

  def reminder_status_label(status)
    {
      sent: "All sent",
      in_progress: "In progress",
      not_started: "Not started",
      no_reservations: "No active reservations"
    }.fetch(status)
  end

  def build_step(**attributes)
    Step.new(**attributes)
  end

  def action(label, path, external: false)
    { label: label, path: path, external: external }
  end

  def url_helpers
    Rails.application.routes.url_helpers
  end

  %i[
    admin_settings_section_path admin_marketing_index_path admin_reservations_path
    pickup_reminder_email_admin_reservations_path admin_zones_path admin_routes_path
    admin_drivers_path root_path pickups_root_path
  ].each do |helper|
    define_method(helper) do |*args|
      url_helpers.public_send(helper, *args)
    end
  end
end

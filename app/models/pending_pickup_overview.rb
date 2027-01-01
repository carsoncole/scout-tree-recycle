# Remaining pending pickups grouped by zone and route. Powers the live
# status board on the admin pickups index. Each route bar is that route's
# own pending share of pending and picked up stops, so a pickup shortens
# that route's bar instead of rescaling every route. Missing stops stay off
# that bar and are shown as their own count, with a danger mark on the route
# that just recorded one.
class PendingPickupOverview
  STREAM = "admin_pending_pickups".freeze

  Row = Struct.new(
    :label, :route, :pending_count, :picked_count, :missing_count,
    :previous_pending_count, :previous_picked_count, :previous_missing_count,
    :pickup_just_now, :missing_just_now, :highlighted,
    keyword_init: true
  ) do
    def remaining_percent
      PendingPickupOverview.share_percent(pending_count, pending_count + picked_count)
    end

    def previous_percent
      PendingPickupOverview.share_percent(previous_pending_count, previous_pending_count + previous_picked_count)
    end
  end
  Group = Struct.new(:label, :zone, :rows, :pending_count, :unrouted, keyword_init: true)

  # Share of a route's pending-or-picked stops that are still pending.
  # Zero when the route has nothing left out, including a route with no stops.
  def self.share_percent(count, total)
    return 0 if count.to_i <= 0 || total.to_i <= 0

    (count.to_f / total * 100).round
  end

  # Replaces the overview on every open pickups page. +deltas+ maps a route
  # id (nil for unrouted) to how its pending count just changed, so the page
  # can animate from the previous length. +pickup_route_ids+ are routes that
  # just recorded a pickup. +missing_route_ids+ are routes that just recorded
  # a missing stop, and +missing_deltas+ is how each route's missing count
  # changed, including a missing stop that moved or was cleared.
  def self.broadcast_update(route_ids: [], deltas: {}, pickup_route_ids: [], missing_route_ids: [], missing_deltas: {})
    deltas = deltas.to_h
    missing_deltas = missing_deltas.to_h
    pickup_route_ids = Array(pickup_route_ids)
    missing_route_ids = Array(missing_route_ids)
    highlighted = (Array(route_ids) + deltas.keys + missing_deltas.keys + pickup_route_ids + missing_route_ids).uniq
    overview = new(
      deltas: deltas,
      pickup_route_ids: pickup_route_ids,
      missing_route_ids: missing_route_ids,
      missing_deltas: missing_deltas,
      highlighted_route_ids: highlighted
    )

    Turbo::StreamsChannel.broadcast_replace_to(
      STREAM,
      target: "pending-overview",
      partial: "admin/pickups/pending_overview",
      locals: { pending_overview: overview }
    )
    Turbo::StreamsChannel.broadcast_replace_to(
      STREAM,
      target: "admin-pending-pickups-count",
      partial: "admin/pickups/nav_count",
      locals: { count: overview.total }
    )
  rescue StandardError => e
    Rails.logger.error("Pending pickup overview broadcast failed: #{e.class}: #{e.message}")
  end

  def initialize(scope = Reservation.pending_pickup, deltas: {}, pickup_route_ids: [], missing_route_ids: [], missing_deltas: {}, highlighted_route_ids: [])
    @counts = scope.group(:route_id).count
    @picked_counts = Reservation.picked_up.group(:route_id).count
    @missing_counts = Reservation.missing.group(:route_id).count
    @deltas = deltas.to_h
    @missing_deltas = missing_deltas.to_h
    @pickup_route_ids = Array(pickup_route_ids)
    @missing_route_ids = Array(missing_route_ids)
    @highlighted_route_ids = Array(highlighted_route_ids)
  end

  def total
    @counts.values.sum
  end

  # Pending total before this update. Equals +total+ when nothing changed.
  def previous_total
    total - @deltas.values.sum
  end

  def unrouted_count
    @counts.fetch(nil, 0)
  end

  # Routes grouped by zone (zoned zones first, then unzoned routes), followed
  # by pending reservations that have no route at all.
  def groups
    @groups ||= zone_groups.tap do |groups|
      groups << unrouted_group if show_unrouted?
    end
  end

  private

  def show_unrouted?
    unrouted_count.positive? || @missing_counts.fetch(nil, 0).positive? ||
      @deltas.key?(nil) || @missing_deltas.key?(nil) ||
      @pickup_route_ids.include?(nil) || @missing_route_ids.include?(nil) ||
      @highlighted_route_ids.include?(nil)
  end

  def zone_groups
    Route.includes(:zone).ordered.group_by(&:zone).map do |zone, routes|
      rows = routes.map { |route| build_row(route.name, route, route.id) }

      Group.new(
        label: zone&.name || "No zone",
        zone: zone,
        rows: rows,
        pending_count: rows.sum(&:pending_count),
        unrouted: false
      )
    end.sort_by { |group| [ group.zone ? 0 : 1, group.label ] }
  end

  def unrouted_group
    Group.new(
      label: "Unrouted",
      zone: nil,
      rows: [ build_row("Pickups without a route", nil, nil) ],
      pending_count: unrouted_count,
      unrouted: true
    )
  end

  def build_row(label, route, route_id)
    pending = @counts.fetch(route_id, 0)
    picked = @picked_counts.fetch(route_id, 0)
    missing = @missing_counts.fetch(route_id, 0)
    delta = @deltas.fetch(route_id, 0)
    missing_delta = @missing_deltas.fetch(route_id, 0)

    Row.new(
      label: label,
      route: route,
      pending_count: pending,
      picked_count: picked,
      missing_count: missing,
      previous_pending_count: [ pending - delta, 0 ].max,
      previous_picked_count: [ picked - (@pickup_route_ids.include?(route_id) ? 1 : 0), 0 ].max,
      previous_missing_count: [ missing - missing_delta, 0 ].max,
      pickup_just_now: @pickup_route_ids.include?(route_id),
      missing_just_now: @missing_route_ids.include?(route_id),
      highlighted: @highlighted_route_ids.include?(route_id)
    )
  end
end

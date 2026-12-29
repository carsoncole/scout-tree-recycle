module ApplicationHelper
  def setting
    @setting ||= Setting.instance
  end

  # Single source of truth for the brand name in page titles. Matches the
  # header wordmark and the layout fallback so every tab reads the same.
  def default_page_name
    setting&.home_page_header.presence || setting&.organization_name.presence || "Tree Recycle"
  end

  # Shared event date and time formatting for the public pages so the
  # pickup details always read the same way everywhere.
  def pickup_full_date
    setting.event_pickup_start.strftime("%A, %B %-d, %Y")
  end

  def pickup_date
    setting.event_pickup_start.strftime("%B %-d, %Y")
  end

  def pickup_day
    setting.event_pickup_start.strftime("%A, %B %-d")
  end

  def pickup_start_time
    setting.event_pickup_start.strftime("%-l:%M%P")
  end

  def sign_up_deadline
    setting.event_sign_up_deadline.strftime("%B %-d, %Y at %-l:%M%P")
  end

  def external_link_icon(css_class: "size-3 shrink-0")
    tag.svg(
      viewBox: "0 0 24 24",
      fill: "none",
      stroke: "currentColor",
      "stroke-width": 1.8,
      class: css_class,
      aria: { hidden: true }
    ) do
      tag.path(
        d: "M7 17 17 7M9 7h8v8",
        "stroke-linecap": "round",
        "stroke-linejoin": "round"
      )
    end
  end

  # Turn-by-turn arrow marking a link that opens directions.
  def directions_icon(css_class: "size-5 shrink-0")
    tag.svg(
      viewBox: "0 0 24 24",
      fill: "none",
      stroke: "currentColor",
      "stroke-width": 1.8,
      "stroke-linecap": "round",
      "stroke-linejoin": "round",
      class: css_class,
      aria: { hidden: true }
    ) do
      tag.path(
        d: "M4.5 19.5v-6.75A3.75 3.75 0 0 1 8.25 9h10.5M15.75 5.25l3 3.75-3 3.75"
      )
    end
  end

  # Small phone handset marking a tap-to-call link.
  def phone_icon(css_class: "size-4 shrink-0")
    tag.svg(
      viewBox: "0 0 24 24",
      fill: "none",
      stroke: "currentColor",
      "stroke-width": 1.8,
      "stroke-linecap": "round",
      "stroke-linejoin": "round",
      class: css_class,
      aria: { hidden: true }
    ) do
      tag.path(
        d: "M2.25 6.75c0 8.284 6.716 15 15 15h2.25a2.25 2.25 0 0 0 2.25-2.25v-1.372c0-.516-.351-.966-.852-1.091l-4.423-1.106c-.44-.11-.902.055-1.173.417l-.97 1.293c-.282.376-.769.542-1.21.38a12.035 12.035 0 0 1-7.143-7.143c-.162-.441.004-.928.38-1.21l1.293-.97c.363-.271.527-.734.417-1.173L6.963 3.102a1.125 1.125 0 0 0-1.091-.852H4.5A2.25 2.25 0 0 0 2.25 4.5v2.25Z"
      )
    end
  end

  # Small chat bubble marking an sms chat link.
  def message_icon(css_class: "size-4 shrink-0")
    tag.svg(
      viewBox: "0 0 24 24",
      fill: "none",
      stroke: "currentColor",
      "stroke-width": 1.8,
      "stroke-linecap": "round",
      "stroke-linejoin": "round",
      class: css_class,
      aria: { hidden: true }
    ) do
      tag.path(
        d: "M8.625 12a.375.375 0 1 1-.75 0 .375.375 0 0 1 .75 0Zm0 0H8.25m4.125 0a.375.375 0 1 1-.75 0 .375.375 0 0 1 .75 0Zm0 0H12m4.125 0a.375.375 0 1 1-.75 0 .375.375 0 0 1 .75 0Zm0 0h-.375M21 12c0 4.556-4.03 8.25-9 8.25a9.764 9.764 0 0 1-2.555-.337A5.972 5.972 0 0 1 5.41 20.97a5.969 5.969 0 0 1-.474-.065 9.58 9.58 0 0 1 1.133-2.44A8.25 8.25 0 0 1 3 12c0-4.556 4.03-8.25 9-8.25s9 3.694 9 8.25Z"
      )
    end
  end

  # Directions link for a pickup address. Geocoded reservations link their
  # plotted coordinates; reservations without coordinates fall back to the
  # full address string.
  def maps_directions_url(reservation)
    destination = if (coordinates = reservation.coordinates)
                    coordinates.join(",")
    else
                    [ reservation.street, reservation.city,
                      reservation.state, reservation.zip.presence, reservation.country ].compact_blank.join(", ")
    end

    maps_directions_url_for(destination)
  end

  # Directions for a named map location, which stores only coordinates.
  def location_directions_url(location)
    maps_directions_url_for([ location.latitude, location.longitude ].join(","))
  end

  # Apple devices open maps.apple.com links in the native Maps app with the
  # destination set; everything else gets a Google Maps directions URL.
  def maps_directions_url_for(destination)
    if apple_maps_device?
      "https://maps.apple.com/?daddr=#{ERB::Util.url_encode(destination)}"
    else
      "https://www.google.com/maps/dir/?api=1&destination=#{ERB::Util.url_encode(destination)}"
    end
  end

  # Apple devices (iPhone, iPad, iPod, Mac) open maps.apple.com links in the
  # native Maps app; other platforms do not.
  def apple_maps_device?
    request.user_agent.to_s.match?(/\b(iPhone|iPad|iPod|Macintosh)\b/)
  end

  def surround_text(text, prefix = "", suffix = "")
    return "" if text.blank?

    "#{prefix}#{text}#{suffix}"
  end

  def route_boundary_polygon(route, label: nil)
    # sort in Ruby so preloaded points (includes(:points)) are reused.
    points = route.points.sort_by(&:order).filter_map do |point|
      next if point.latitude.blank? || point.longitude.blank?

      { lat: point.latitude.to_f, lng: point.longitude.to_f }
    end

    return [] if points.length <= 3

    [ {
      points: points,
      label: label.presence || "#{route.name} boundary",
      color: ROUTE_AREA_STROKE,
      fillColor: ROUTE_AREA_COLOR
    } ]
  end

  # Lighter boundary fill on the printed report so the street names and pickup
  # address labels on the basemap stay easy to read.
  def report_route_boundary_polygon(route)
    route_boundary_polygon(route).map { |polygon| polygon.merge(fillOpacity: 0.08) }
  end

  # Circle markers for a route's polygon corners. They use the same marker as
  # nearby route vertices and open a popup with the coordinates.
  def route_point_markers(route)
    route.points.sort_by { |point| [ point.order || 0, point.id || 0 ] }.filter_map do |point|
      route_point_marker(route, point, role: "route_point")
    end
  end

  # Route boundary polygons for a multi-route overview, labeled with the zone
  # so an admin can tell which zone each area belongs to.
  def pickups_map_route_polygons(routes)
    Array(routes).flat_map do |route|
      label = [ route.zone&.name.presence || "No Zone", "#{route.name} boundary" ].join(" / ")
      route_boundary_polygon(route, label: label)
    end
  end

  # Single source of truth for pickup status colors on the pickups maps,
  # matching the legend on the pickups overview. Used for both the
  # interactive route map markers and the per-zone overview markers.
  PICKUP_STATUS_COLORS = {
    "pending_pickup" => "#16a34a",
    "picked_up" => "#6b7280",
    "missing" => "#9ca3af"
  }.freeze
  ROUTE_AREA_COLOR = "#3b82f6"
  ROUTE_AREA_STROKE = "#2563eb"
  NEARBY_ROUTE_COLOR = "#9ca3af"
  NEARBY_ROUTE_STROKE = "#6b7280"
  LOCATION_MARKER_COLOR = "#d97706"
  LOCATION_MARKER_STROKE = "#b45309"
  # Stroke, then fill. Hues are spaced so neighboring names do not share a color.
  # Assigned by position in the ordered route list, so a route keeps its color.
  # The list repeats only after every color has been used.
  ROUTE_OVERVIEW_COLORS = [
    [ "#8b1818", "#d34545" ],
    [ "#188b3a", "#45d36f" ],
    [ "#5b188b", "#9845d3" ],
    [ "#8b7c18", "#d3c245" ],
    [ "#18788b", "#45bcd3" ],
    [ "#8b1856", "#d34592" ],
    [ "#358b18", "#69d345" ],
    [ "#1d188b", "#4b45d3" ],
    [ "#8b3f18", "#d37545" ],
    [ "#188b60", "#45d39e" ],
    [ "#81188b", "#c845d3" ],
    [ "#738b18", "#b6d345" ],
    [ "#18518b", "#458cd3" ],
    [ "#8b1830", "#d34563" ],
    [ "#188b22", "#45d351" ],
    [ "#44188b", "#7b45d3" ],
    [ "#8b6518", "#d3a445" ],
    [ "#188b86", "#45d3ce" ],
    [ "#8b186e", "#d345af" ],
    [ "#4d8b18", "#86d345" ],
    [ "#182b8b", "#455cd3" ],
    [ "#8b2718", "#d35745" ],
    [ "#188b48", "#45d381" ],
    [ "#6a188b", "#aa45d3" ],
    [ "#8a8b18", "#d3d345" ],
    [ "#18698b", "#45a9d3" ],
    [ "#8b1848", "#d34580" ],
    [ "#268b18", "#56d345" ],
    [ "#2c188b", "#5d45d3" ],
    [ "#8b4d18", "#d38745" ],
    [ "#188b6f", "#45d3b0" ],
    [ "#8b1885", "#d345cd" ]
  ].freeze

  # Every route boundary on the routes index. The name is a link to that route.
  # The fill itself does not navigate. Routes with three or fewer points have no closed boundary.
  def routes_overview_polygons(routes)
    Array(routes).each_with_index.flat_map do |route, index|
      stroke, fill = ROUTE_OVERVIEW_COLORS[index % ROUTE_OVERVIEW_COLORS.length]
      route_boundary_polygon(route, label: route.name).map do |polygon|
        polygon.merge(
          color: stroke,
          fillColor: fill,
          fillOpacity: 0.3,
          permanentLabel: true,
          labelUrl: admin_route_path(route)
        )
      end
    end
  end

  # The route being viewed, labeled with its name. It does not link anywhere.
  def current_route_polygon(route)
    route_boundary_polygon(route, label: route.name).map do |polygon|
      polygon.merge(permanentLabel: true)
    end
  end

  # Gray boundary for a route that shares a vertex with the route being viewed.
  # The name is a link to that route. The fill itself does not navigate. Routes
  # with three or fewer points still contribute their markers, but they have no closed boundary.
  def nearby_route_polygons(routes)
    Array(routes).flat_map do |route|
      route_boundary_polygon(route, label: route.name).map do |polygon|
        polygon.merge(
          color: NEARBY_ROUTE_STROKE,
          fillColor: NEARBY_ROUTE_COLOR,
          fillOpacity: 0.18,
          permanentLabel: true,
          labelUrl: admin_route_path(route)
        )
      end
    end
  end

  # Vertices of nearby routes. They use the same circle as this route's own
  # points. Clicking one opens the shared coordinate popup.
  def nearby_route_point_markers(routes)
    Array(routes).flat_map do |route|
      route.points.sort_by { |point| [ point.order || 0, point.id || 0 ] }.filter_map do |point|
        route_point_marker(route, point, role: "nearby_route_point")
      end
    end
  end

  # Shared fields for a route-point popup: route name, coordinates, order, and edit link.
  def route_point_marker(route, point, role:)
    return if point.latitude.blank? || point.longitude.blank?

    {
      id: point.id,
      lat: point.latitude.to_f,
      lng: point.longitude.to_f,
      role: role,
      route_name: route.name,
      order: point.order,
      edit_url: edit_admin_route_point_path(route, point)
    }
  end

  def pickup_status_color(status)
    PICKUP_STATUS_COLORS.fetch(status.to_s, ROUTE_AREA_STROKE)
  end

  # The missing status uses a light gray dot, so its check needs dark ink.
  def pickup_status_check_class(status)
    status.to_s == "missing" ? "text-ink" : "text-surface"
  end

  def route_area_color
    ROUTE_AREA_COLOR
  end

  def location_marker_color
    LOCATION_MARKER_COLOR
  end

  def pickup_status_swatches
    PICKUP_STATUS_LABELS.map do |status, label|
      { status: status, label: label, color: PICKUP_STATUS_COLORS.fetch(status) }
    end
  end

  # Pending / picked / missing / total counts for a set of routes, built from
  # a grouped { [route_id, status] => count } query.
  def pickup_status_totals(routes, status_counts)
    totals = Reservation::PICKUP_OVERVIEW_STATUSES.index_with(0)
    Array(routes).each do |route|
      totals.each_key do |status|
        totals[status] += status_counts.fetch([ route.id, status ], 0)
      end
    end
    totals["total"] = totals.values.sum
    totals
  end

  def reservation_map_markers(reservations)
    Array(reservations).filter_map do |reservation|
      next if reservation.latitude.blank? || reservation.longitude.blank?

      label = [ reservation.street, reservation.city ].compact_blank.join(", ")
      popup = label.presence || reservation.name
      popup = "#{popup} (#{reservation.status.to_s.titleize})" if popup.present?

      {
        lat: reservation.latitude.to_f,
        lng: reservation.longitude.to_f,
        label: popup,
        popup: popup,
        id: reservation.id
      }
    end
  end

  # Square markers for locations, so they read differently from the circular
  # reservation points at every zoom level.
  def location_map_markers(locations)
    locations = locations.to_a if locations.respond_to?(:to_a)
    Array(locations).filter_map do |location|
      next if location.latitude.blank? || location.longitude.blank?

      popup = [ location.name, location.location_type.to_s.strip.titleize.presence ].compact_blank.join(" · ")

      {
        id: location.id,
        lat: location.latitude.to_f,
        lng: location.longitude.to_f,
        shape: "square",
        color: LOCATION_MARKER_STROKE,
        fillColor: LOCATION_MARKER_COLOR,
        popup: popup
      }
    end
  end

  # Locations inside the given routes' bounded areas, ready for shared/map.
  def location_markers_within(routes)
    location_map_markers(Location.within_routes(routes))
  end

  # Locations that open the shared details dialog instead of a map bubble, so
  # they carry a detail URL and dialog title. The URL is built by the caller so
  # both the driver portal and admin map share the same marker shape.
  def location_detail_markers(locations, detail_url:)
    location_map_markers(locations).each do |marker|
      marker[:detail_url] = detail_url.call(marker[:id])
      marker[:dialog_title] = "Location details"
    end
  end

  # Locations on the driver route map open the shared details dialog.
  def pickups_route_location_markers(route)
    location_detail_markers(Location.within_routes([ route ]), detail_url: ->(id) { pickups_location_path(id) })
  end

  # Map data for reservations. Selecting one opens a popup preview with just
  # that pickup before the shared details dialog is loaded from detail_url.
  def pickup_detail_marker(reservation, detail_url:)
    return if reservation.latitude.blank? || reservation.longitude.blank?

    {
      id: reservation.id,
      lat: reservation.latitude.to_f,
      lng: reservation.longitude.to_f,
      status: reservation.status.to_s,
      color: pickup_status_color(reservation.status),
      detail_url: detail_url,
      dialog_title: "Pickup details",
      preview: true,
      address: reservation.street,
      directions_url: maps_directions_url(reservation)
    }
  end

  def pickups_route_map_markers(route, reservations)
    Array(reservations).filter_map do |reservation|
      pickup_detail_marker(reservation, detail_url: pickups_route_reservation_path(route, reservation))
    end
  end

  # Reservation markers for the standalone admin map.
  def admin_pickups_map_markers(reservations)
    Array(reservations).filter_map do |reservation|
      pickup_detail_marker(reservation, detail_url: admin_pickup_reservation_path(reservation))
    end
  end

  # Reservations on the printed route report are labeled with their street
  # address so the printed map can be read without a popup.
  def admin_pickups_report_map_markers(reservations)
    Array(reservations).filter_map do |reservation|
      marker = pickup_detail_marker(reservation, detail_url: admin_pickup_reservation_path(reservation))
      next unless marker

      marker[:label] = reservation.street.presence || reservation.name
      marker[:permanentLabel] = true
      marker
    end
  end

  # Location markers for the standalone admin map.
  def admin_pickups_location_markers(locations)
    location_detail_markers(locations, detail_url: ->(id) { admin_pickup_location_path(id) })
  end

  # Confirmation message for a driver marking a pickup missing, matching what
  # the reservation callbacks will actually send.
  def pickups_missing_status_confirm(reservation)
    return "Mark this pickup as missing? No notification will be sent because missing-tree notifications are turned off for this reservation." unless reservation.is_missing_tree_notifications_enabled?

    if reservation.mobile.present?
      "Mark this pickup as missing? This will send the resident a missing-tree text message."
    else
      "Mark this pickup as missing? This will send the resident a missing-tree email."
    end
  end

  # Short driver-facing labels for the pickup statuses.
  PICKUP_STATUS_LABELS = {
    "pending_pickup" => "Pending",
    "picked_up" => "Picked",
    "missing" => "Missing"
  }.freeze

  def pickups_status_label(status)
    PICKUP_STATUS_LABELS.fetch(status.to_s, status.to_s.titleize)
  end

  # Status buttons for the pickup popup, in the order drivers read them.
  # The current status renders disabled with a check so a tap cannot
  # accidentally resubmit it.
  def pickup_status_buttons(reservation)
    [
      { value: "pending_pickup", label: "Pending", variant: "secondary", confirm: nil },
      { value: "picked_up", label: "Picked", variant: "primary", confirm: nil },
      { value: "missing", label: "Missing", variant: "gray", confirm: pickups_missing_status_confirm(reservation) }
    ].each { |button| button[:current] = reservation.status.to_s == button[:value] }
  end

  # Anchor identifying a zone panel, so zone titles on the pickups overview
  # can deep-link to the matching zone section on the zones page. Unzoned
  # routes share the "no-zone" anchor.
  def pickups_zone_anchor(zone)
    zone ? dom_id(zone) : "no-zone"
  end

  # Non-interactive markers for the pickups overview maps: colored by status
  # with a popup showing the address and current status.
  def pickups_overview_map_markers(reservations)
    Array(reservations).filter_map do |reservation|
      next if reservation.latitude.blank? || reservation.longitude.blank?

      color = pickup_status_color(reservation.status)
      address = [ reservation.street, reservation.city, reservation.state ].compact_blank.join(", ")

      {
        id: reservation.id,
        lat: reservation.latitude.to_f,
        lng: reservation.longitude.to_f,
        status: reservation.status.to_s,
        color: color,
        fillColor: color,
        popup: "#{address} (#{reservation.status.to_s.titleize})"
      }
    end
  end
end

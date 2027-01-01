require "test_helper"
require "turbo/broadcastable/test_helper"

class PendingPickupOverviewTest < ActiveSupport::TestCase
  include Turbo::Broadcastable::TestHelper
  test "counts only pending pickups grouped by zone and route" do
    overview = PendingPickupOverview.new

    assert_equal 3, overview.total
    assert_equal 3, overview.previous_total

    zone_one = overview.groups.find { |group| group.zone == zones(:one) }
    assert_equal 2, zone_one.pending_count
    assert_equal 2, zone_one.rows.find { |row| row.route == routes(:one) }.pending_count
    assert_equal 0, zone_one.rows.find { |row| row.route == routes(:four) }.pending_count

    zone_two = overview.groups.find { |group| group.zone == zones(:two) }
    assert_equal 1, zone_two.pending_count
    assert_equal 1, zone_two.rows.find { |row| row.route == routes(:two) }.pending_count

    assert_equal 4, overview.groups.size
    assert_not_includes overview.groups.map(&:label), "Unrouted"
    assert_includes overview.groups.map(&:label), "No zone"
  end

  test "includes routes with no pending pickups as empty rows" do
    overview = PendingPickupOverview.new

    assert_equal 0, overview.groups.find { |group| group.zone == zones(:three) }.pending_count
  end

  test "groups unzoned routes last and lists unrouted pending pickups" do
    routes(:two).update_columns(zone_id: nil)
    reservations(:pending_pickup_not_routed).update_columns(route_id: nil)

    overview = PendingPickupOverview.new

    assert_equal 1, overview.unrouted_count
    assert_equal 3, overview.total
    assert_equal "Unrouted", overview.groups.last.label
    assert overview.groups.last.unrouted

    no_zone = overview.groups.find { |group| group.zone.nil? && !group.unrouted }
    assert_equal "No zone", no_zone.label
    assert_equal [ routes(:two), routes(:unzoned) ], no_zone.rows.map(&:route)
  end

  test "each route bar is that route's pending share of pending and picked up" do
    overview = PendingPickupOverview.new
    rows = overview.groups.flat_map(&:rows)

    lower_manhattan = rows.find { |row| row.route == routes(:one) }
    assert_equal 2, lower_manhattan.pending_count
    assert_equal 1, lower_manhattan.picked_count
    assert_equal 1, lower_manhattan.missing_count
    assert_equal 67, lower_manhattan.remaining_percent

    route_two = rows.find { |row| row.route == routes(:two) }
    assert_equal 1, route_two.pending_count
    assert_equal 0, route_two.picked_count
    assert_equal 100, route_two.remaining_percent

    route_four = rows.find { |row| row.route == routes(:four) }
    assert_equal 0, route_four.pending_count
    assert_equal 1, route_four.picked_count
    assert_equal 0, route_four.remaining_percent
  end

  test "reports zero totals when nothing is pending" do
    Reservation.pending_pickup.destroy_all

    overview = PendingPickupOverview.new

    assert_equal 0, overview.total
    assert_equal 0, overview.previous_total
    assert overview.groups.all? { |group| group.pending_count.zero? }
    assert overview.groups.flat_map(&:rows).all? { |row| row.remaining_percent.zero? }
  end

  test "broadcasts a replaced overview when a pending pickup leaves its route" do
    reservation = reservations(:pending_pickup_1)

    streams = capture_turbo_stream_broadcasts(PendingPickupOverview::STREAM) do
      reservation.update!(status: "picked_up")
    end

    assert_equal 2, streams.size
    assert_equal "replace", streams.first["action"]
    assert_equal "pending-overview", streams.first["target"]
    assert_equal "admin-pending-pickups-count", streams.last["target"]
    assert_includes streams.last.at("template").inner_html, ">2<"

    template = streams.first.at("template")
    track = template.at_css("[data-route-id='#{routes(:one).id}']")
    assert_equal "true", track["data-pending-overview-updated"]
    assert_equal "true", track["data-pickup-just-now"]
    assert_equal "2", track["data-previous-count"]
    assert_equal "1", track["aria-valuenow"]
    assert_equal "67", track["data-previous-percent"]
    assert_equal "33", track["data-pending-percent"]
    assert_includes template.inner_html, "Pickup just now"
    assert_match(/Lower Manhattan pending pickups/, template.inner_html)

    other = template.at_css("[data-route-id='#{routes(:two).id}']")
    assert_equal "false", other["data-pickup-just-now"]
    assert_equal "false", other["data-pending-overview-updated"]
  end

  test "broadcasts the overview when a pending pickup joins a route" do
    reservation = reservations(:routing_1)

    streams = capture_turbo_stream_broadcasts(PendingPickupOverview::STREAM) do
      reservation.update!(status: "pending_pickup", route: routes(:five))
    end

    assert_equal 2, streams.size
    template = streams.first.at("template")
    assert_includes template.inner_html, "data-pending-overview-updated=\"true\""
    assert_nil template.at_css("[data-pickup-just-now='true']")

    track = template.at_css("[data-route-id='#{routes(:five).id}']")
    assert_equal "true", track["data-pending-overview-updated"]
    assert_equal "0", track["data-previous-count"]
    assert_equal "1", track["aria-valuenow"]
  end

  test "moving a pending pickup animates both routes and is not marked as a pickup" do
    reservation = reservations(:pending_pickup_1)

    streams = capture_turbo_stream_broadcasts(PendingPickupOverview::STREAM) do
      reservation.update!(route: routes(:five))
    end

    template = streams.first.at("template")
    assert_nil template.at_css("[data-pickup-just-now='true']")

    left = template.at_css("[data-route-id='#{routes(:one).id}']")
    assert_equal "true", left["data-pending-overview-updated"]
    assert_equal "2", left["data-previous-count"]
    assert_equal "1", left["aria-valuenow"]

    joined = template.at_css("[data-route-id='#{routes(:five).id}']")
    assert_equal "true", joined["data-pending-overview-updated"]
    assert_equal "0", joined["data-previous-count"]
    assert_equal "1", joined["aria-valuenow"]
  end

  test "marking a pickup missing flags that route and shows its missing total" do
    reservation = reservations(:pending_pickup_1)

    streams = capture_turbo_stream_broadcasts(PendingPickupOverview::STREAM) do
      reservation.update!(status: "missing")
    end

    assert_equal 2, streams.size
    template = streams.first.at("template")
    assert_nil template.at_css("[data-pickup-just-now='true']")

    track = template.at_css("[data-route-id='#{routes(:one).id}']")
    assert_equal "true", track["data-pending-overview-updated"]
    assert_equal "true", track["data-missing-just-now"]
    assert_equal "2", track["data-missing-count"]
    assert_equal "2", track["data-previous-count"]
    assert_equal "1", track["aria-valuenow"]

    row = template.at_css("#pending-route-#{routes(:one).id}")
    assert_includes row["class"], "pickup-missing"
    assert_includes row["class"], "bg-danger-bg"
    assert_includes row.inner_html, "Missing"
    count = row.at_css("[data-pending-overview-missing-count]")
    assert_equal "2", count.text
    assert_equal "1", count["data-previous-count"]

    other = template.at_css("[data-route-id='#{routes(:two).id}']")
    assert_equal "false", other["data-missing-just-now"]
  end

  test "moving a missing pickup updates both missing totals without a new missing mark" do
    reservation = reservations(:missing_1)

    streams = capture_turbo_stream_broadcasts(PendingPickupOverview::STREAM) do
      reservation.update!(route: routes(:five))
    end

    template = streams.first.at("template")
    assert_nil template.at_css("[data-missing-just-now='true']")

    assert_nil template.at_css("#pending-route-#{routes(:one).id} [data-pending-overview-missing-count]")

    joined = template.at_css("#pending-route-#{routes(:five).id} [data-pending-overview-missing-count]")
    assert_equal "1", joined.text
    assert_equal "0", joined["data-previous-count"]
  end

  test "does not broadcast when a missing pickup's notes change" do
    reservation = reservations(:missing_1)

    assert_no_turbo_stream_broadcasts(PendingPickupOverview::STREAM) do
      reservation.update!(pickup_notes: "Still cannot find the tree")
    end
  end

  test "does not broadcast when a pending pickup's notes change" do
    reservation = reservations(:pending_pickup_1)

    assert_no_turbo_stream_broadcasts(PendingPickupOverview::STREAM) do
      reservation.update!(pickup_notes: "Leave by the curb")
    end
  end

  test "broadcasts the overview when a route changes" do
    streams = capture_turbo_stream_broadcasts(PendingPickupOverview::STREAM) do
      routes(:one).update!(
        name: "Lower Manhattan North",
        street: "1 Main St",
        city: "New York",
        state: "NY",
        country: "United States"
      )
    end

    assert_equal 2, streams.size
    assert_equal "replace", streams.first["action"]
    assert_equal "pending-overview", streams.first["target"]
    assert_includes streams.first.at("template").inner_html, "data-pending-overview-updated=\"true\""
  end

  test "does not broadcast when a non-pending pickup changes" do
    reservation = reservations(:picked_up_1)

    assert_no_turbo_stream_broadcasts(PendingPickupOverview::STREAM) do
      reservation.update!(pickup_notes: "Tree is by the curb")
    end
  end
end

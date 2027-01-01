require "application_system_test_case"

class Admin::PickupsTest < ApplicationSystemTestCase
  test "viewing pickups and filtering by status" do
    sign_in_as(users(:admin), true)
    visit admin_pickups_url

    assert_selector "h1", text: "Pickups"
    assert_link "Pickups", href: admin_pickups_path
    assert_link "Overview", href: admin_pickups_path
    assert_link "Map", href: admin_pickups_map_path
    assert_link "Zones", href: admin_pickups_zones_path
    assert_link "Pending PDF", href: admin_pickups_report_path(format: :pdf)

    click_link "Map"
    assert_selector "h1", text: "Pickups Map"
  end

  test "pending route report numbers pickup markers" do
    sign_in_as(users(:admin), true)
    visit admin_pickups_report_path

    assert_selector "h1", text: "Lower Manhattan"
    assert_selector ".pickup-number-marker[data-marker-id='#{reservations(:pending_pickup_1).id}']", text: "1"
    assert_selector ".pickup-number-marker[data-marker-id='#{reservations(:pending_pickup_not_routed).id}']", text: "1"
    assert_no_selector ".pickup-marker-label"
  end

  test "zones overview lists routes, drivers, and the zone leader" do
    leader = drivers(:driver_one)
    leader.update!(zone_leader_zone: zones(:one))
    drivers(:driver_two).update!(zone_leader_zone: zones(:two))
    sign_in_as(users(:admin), true)

    visit admin_pickups_url
    click_link "Zones"

    assert_current_path admin_pickups_zones_path
    assert_selector "h1", text: "Pickup Zones"

    within "#zone-#{zones(:one).id}" do
      assert_text "Zone 1"
      assert_text "Zone leader"
      assert_text leader.name
      assert_link leader.national_mobile, href: "tel:#{leader.mobile}"
      assert_link "Lower Manhattan", href: admin_route_path(routes(:one))
      assert_text "Leader"
      assert_text drivers(:driver_two).name
      assert_text "Zone 2 leader"
      assert_link drivers(:driver_two).national_mobile, href: "tel:#{drivers(:driver_two).mobile}"
      assert_text "Route 5"
      assert_text "No driver"
    end

    within "#zone-#{zones(:two).id}" do
      assert_text "Zone leader"
      assert_text drivers(:driver_two).name
      assert_link "Route 2", href: admin_route_path(routes(:two))
    end

    assert_link "Unzoned", href: admin_route_path(routes(:unzoned))
  end

  test "pending overview shows remaining pickups by zone and route" do
    sign_in_as(users(:admin), true)
    visit admin_pickups_url

    within "#pending-overview" do
      assert_text "Pending by route"
      assert_text "Still pending"
      assert_text "Zone 1"
      assert_text "Lower Manhattan"
      assert_no_text "Unrouted"
      assert_no_text "Pickup just now"
      assert_selector "[data-route-id='#{routes(:one).id}'][role='progressbar'][aria-valuenow='2']"
      assert_selector "[data-route-id='#{routes(:two).id}'][role='progressbar'][aria-valuenow='1']"
    end

    within "#pending-route-#{routes(:one).id}" do
      assert_text "2"
      assert_text "PENDING"
      assert_text "1 picked up"
      assert_text "1 missing"
    end
  end

  test "opening pickup and location details from the admin map" do
    sign_in_as(users(:admin), true)
    visit admin_pickups_map_url

    assert_selector "h1", text: "Pickups Map"
    assert_selector "[data-controller='map']"

    reservation = reservations(:pending_pickup_1)
    select_pickup_marker(reservation)

    within ".pickup-mini-popup" do
      assert_selector ".pickup-mini-map"
      assert_selector ".pickup-mini-point", count: 1
      assert_selector ".pickup-mini-address svg"
      assert_text "770 Broadway"
      assert_no_text "New York"
      assert_button "View details"
    end

    find(".pickup-mini-popup .pickup-mini-details").click
    assert_selector "dialog[open]"
    within "dialog[open]" do
      assert_text "770 Broadway"
      assert_text "Mary Jones"
      assert_text "Pending"
      assert_text "Activity"
    end

    find("button[aria-label='Close']").click
    assert_no_selector "dialog[open]"

    location = locations(:staging_point)
    find(".location-marker[data-location-id='#{location.id}']").click

    assert_selector "dialog[open]"
    within "dialog[open]" do
      assert_selector "h2", text: "Location details"
      assert_text location.name
      assert_text location.location_type
      assert_no_text "Latitude"
      assert_no_text "Longitude"
      assert_link "Get directions"
    end
  end

  test "updating a pickup from the admin map" do
    sign_in_as(users(:admin), true)
    visit admin_pickups_map_url

    reservation = reservations(:pending_pickup_1)
    open_pickup_details(reservation)

    within "dialog[open]" do
      click_on "Picked"
      assert_text "Pickup marked Picked Up."
    end

    assert_selector "#pickup_status_count_pending_pickup", text: "2"
    assert_selector "#pickup_status_count_picked_up", text: "3"
  end

  test "admin map status toggles hide and show reservation markers" do
    sign_in_as(users(:admin), true)
    visit admin_pickups_map_url

    pending = reservations(:pending_pickup_1)
    picked = reservations(:picked_up_1)

    assert_selector pickup_marker_selector(pending)
    assert_selector pickup_marker_selector(picked)

    find(pickup_marker_selector(pending)).click
    assert_selector ".pickup-mini-popup[data-marker-id='#{pending.id}']"

    find("button[data-status='pending_pickup']").click
    assert_no_selector pickup_marker_selector(pending)
    assert_no_selector ".pickup-mini-popup[data-marker-id='#{pending.id}']"
    assert_selector pickup_marker_selector(picked)
    assert_selector "button[data-status='pending_pickup'][aria-pressed='false']"

    find("button[data-status='pending_pickup']").click
    assert_selector pickup_marker_selector(pending)
    assert_selector "button[data-status='pending_pickup'][aria-pressed='true']"
  end

  test "searching pickups by name, email, or address" do
    sign_in_as(users(:admin), true)
    visit admin_pickup_reservations_url

    fill_in "Search pickups", with: "mary.jones@example.com"
    click_button "Search"

    assert_text "Mary Jones"
    assert_no_text "Susan Banks"
    assert_no_text "Bob Jones"

    fill_in "Search pickups", with: "Broadway"
    click_button "Search"

    assert_text "Mary Jones"
    assert_text "Bill Carson" # search results include every pickup status

    fill_in "Search pickups", with: "Jones"
    click_button "Search"

    assert_text "Mary Jones"
    assert_text "Bob Jones"

    # Filter links clear the active search
    click_link "Picked Up"
    assert_text "Bob Jones"
    assert_text "Sammy Kopeke"
    assert_no_text "Mary Jones"

    click_link "All"
    assert_text "Mary Jones"
    assert_text "Susan Banks"

    fill_in "Search pickups", with: "no-such-reservation"
    click_button "Search"

    assert_text "No reservations match your search."
  end

  private

  def pickup_marker_selector(reservation)
    ".pickup-marker-hit[data-marker-id='#{reservation.id}']"
  end
end

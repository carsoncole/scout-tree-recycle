require "test_helper"

class Admin::ZonesControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in users(:admin)
  end

  test "should get index with zone links" do
    get admin_zones_url

    assert_response :success
    assert_select "a", text: "Edit"
    assert_select "th", text: "Zone leader"
  end

  test "index names each zone leader" do
    driver = drivers(:driver_one)
    driver.update!(zone_leader_zone: zones(:one))

    get admin_zones_url

    assert_response :success
    assert_select "tr", text: /#{Regexp.escape(zones(:one).name)}.*#{Regexp.escape(driver.name)}/m
    assert_select "tr", text: /#{Regexp.escape(zones(:two).name)}.*—/
  end

  test "should show zone with routes list and map section" do
    zone = zones(:one)

    get admin_zone_url(zone)

    assert_response :success
    assert_select "h1", text: "Zone: #{zone.name}"
    assert_select "h2", text: "Zone information"
    assert_select "h2", text: "Zone map"
    assert_select "h2", text: "Routes"
    assert_select "dt", text: "Zone leader"
    assert_select "a[href=?]", admin_drivers_path, text: "Update on Drivers"
  end

  test "show names the zone leader" do
    zone = zones(:one)
    driver = drivers(:driver_one)
    driver.update!(zone_leader_zone: zone)

    get admin_zone_url(zone)

    assert_response :success
    assert_select ".admin-detail", text: /Zone leader\s+#{Regexp.escape(driver.name)}/
    assert_select "a[href=?]", admin_drivers_path, text: "Update on Drivers"
  end
end

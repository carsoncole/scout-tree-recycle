require "application_system_test_case"

class Admin::ZonesTest < ApplicationSystemTestCase
  setup do
    sign_in_as(users(:admin), true)
  end

  test "zone information shows the zone leader and links to drivers" do
    zone = zones(:one)
    driver = drivers(:driver_one)
    driver.update!(zone_leader_zone: zone)

    visit admin_zone_url(zone)

    assert_selector "h2", text: "Zone information"
    within ".admin-detail", text: /zone leader/i do
      assert_text driver.name
      click_on "Update on Drivers"
    end

    assert_current_path admin_drivers_path
    assert_selector "h1", text: "Drivers"
    within "tr", text: driver.name do
      assert_text "Zone leader: #{zone.name}"
    end
  end
end

require "application_system_test_case"

class Admin::EventProgressTest < ApplicationSystemTestCase
  setup do
    sign_in_as(users(:admin), true)
  end

  test "shows the event progress diagram with statuses and action links" do
    visit admin_event_progress_url

    assert_selector "h1", text: "Event Progress"
    assert_selector "#event-progress-summary", text: /of 8 complete/
    assert_selector "ol[aria-label='Event steps'] li[data-step]", count: 8

    within "li[data-step='event_details']" do
      assert_text "Confirm new event details"
      assert_text "Needs details"
      assert_link "Edit event details", href: admin_settings_section_path("event")
    end

    within "li[data-step='reservations']" do
      assert_text "Enable reservations"
      assert_text "Enabled"
    end

    within "li[data-step='marketing_email_1']" do
      assert_text "Send marketing email 1"
      assert_link "Open marketing email 1", href: admin_marketing_index_path
    end

    within "li[data-step='pickup_details']" do
      assert_text "Confirm pickup site details"
      assert_link "Open pickups settings", href: admin_settings_section_path("pickups")
    end

    within "li[data-step='disable_reservations']" do
      assert_text "Disable reservations"
      assert_text "Open"
    end
  end

  test "navigation links to event progress" do
    visit admin_settings_url

    within "nav.admin-nav" do
      assert_link "Event Progress", href: admin_event_progress_path
    end
  end
end

require "test_helper"

class Admin::EventProgressControllerTest < ActionDispatch::IntegrationTest
  test "should redirect unless signed in" do
    get admin_event_progress_path

    assert_redirected_to new_admin_session_path
  end

  test "should show event progress steps and statuses" do
    sign_in
    get admin_event_progress_path

    assert_response :success
    assert_select "h1", text: "Event Progress"
    assert_select "#event-progress-steps li[data-step]", count: 8
    assert_select "li[data-step='event_details'] .admin-badge", text: "Needs details"
    assert_select "li[data-step='reservations']", text: /Enable reservations/
    assert_select "li[data-step='marketing_email_1']", text: /Send marketing email 1/
    assert_select "li[data-step='marketing_email_2']", text: /Send marketing email 2/
    assert_select "li[data-step='pickup_reminder']", text: /Send pickup reminder email/
    assert_select "li[data-step='pickup_reminder'] .admin-badge", text: /Opens/
    assert_select "li[data-step='pickup_details']", text: /Confirm pickup site details/
    assert_select "li[data-step='pickups']", text: /Enable pickups/
    assert_select "li[data-step='disable_reservations']", text: /Disable reservations/
  end

  test "should link each step to its action pages" do
    sign_in
    get admin_event_progress_path

    assert_response :success
    assert_select "a[href=?]", admin_settings_section_path("event")
    assert_select "a[href=?]", admin_settings_section_path("site_details")
    assert_select "a[href=?]", root_path
    assert_select "a[href=?]", admin_marketing_index_path
    assert_select "a[href=?]", pickup_reminder_email_admin_reservations_path
    assert_select "a[href=?]", admin_settings_section_path("pickups")
    assert_select "a[href=?]", pickups_root_path
    assert_select "a[href=?]", admin_reservations_path
  end

  test "should show the next step and progress summary" do
    sign_in
    get admin_event_progress_path

    assert_response :success
    assert_select "#event-progress-summary", text: /steps? of 8 complete/
    assert_select "#event-progress-summary", text: /Next step:/
    assert_select "li[data-step='event_details'] .admin-badge--accent", text: "Next step"
  end
end

require "application_system_test_case"

class Admin::LogsTest < ApplicationSystemTestCase
  setup do
    sign_in_as(users(:admin), true)
  end

  test "visiting the index" do
    visit admin_logs_url

    assert_selector "h1", text: "System Logs"
  end

  test "index shows key log information" do
    visit admin_logs_url
    assert_text "wrong number of arguments"
    assert_text "ArgumentError"
    assert_text "Error"
  end

  test "deleting a log" do
    visit admin_logs_url
    within "tr", text: "missing keyword" do
      click_on "View"
    end
    click_on "Delete Log"
    accept_confirm
    assert_text "Log has been deleted successfully."
  end

  test "each row links to the log's show page" do
    visit admin_logs_url

    assert_selector "tbody a", count: Log.count
  end

  test "log show page links to the associated contact" do
    contact = contacts(:full)
    log = Log.create!(message: "Marketing email sent", log_type: "email", contact: contact)
    visit admin_log_url(log)

    assert_selector "a[href='#{admin_contact_path(contact)}']", text: contact.name
  end

  test "log show page links to the associated reservation" do
    log = logs(:reservation_status_change)
    visit admin_log_url(log)

    assert_selector "a[href='#{admin_reservation_path(log.reservation)}']", text: log.reservation.name
  end

  test "deleting all logs" do
    visit admin_logs_url
    find("summary", text: "Delete All Logs").click
    fill_in "Type DELETE to confirm", with: "DELETE"
    click_on "Confirm Delete All Logs"
    assert_text "All logs have been deleted successfully."
  end

  test "selecting multiple logs and deleting them" do
    visit admin_logs_url

    checkboxes = all("tbody input[type='checkbox'][name='log_ids[]']")
    assert checkboxes.size >= 2

    selected_ids = checkboxes.first(2).map { |checkbox| checkbox["value"] }
    checkboxes.first(2).each(&:check)

    accept_confirm { click_on "Delete selected" }

    assert_text "2 logs have been deleted successfully."
    selected_ids.each do |id|
      assert_no_selector "input[name='log_ids[]'][value='#{id}']"
    end
  end

  test "select all checkbox toggles every row on the page" do
    visit admin_logs_url

    find("input[aria-label='Select all logs on this page']").check

    row_checkboxes = all("tbody input[type='checkbox'][name='log_ids[]']")
    assert row_checkboxes.all?(&:checked?)

    find("input[aria-label='Select all logs on this page']").uncheck
    assert row_checkboxes.none?(&:checked?)
  end
end

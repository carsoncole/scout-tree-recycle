require "application_system_test_case"

class Admin::NotesTest < ApplicationSystemTestCase
  setup do
    sign_in_as users(:admin), true
  end

  test "views notes from settings and creates, edits, and deletes a note" do
    visit admin_settings_url
    click_link "Notes", match: :first

    assert_selector "h1", text: "Notes"
    assert_text notes(:admin_note).body

    click_link "New Note"
    fill_in "Note", with: "Use **bold** for emphasis."
    click_button "Create Note"

    assert_text "Note was successfully created."
    assert_selector "strong", text: "bold"

    within("article", text: "Use") do
      click_link "Edit"
    end

    fill_in "Note", with: "Updated note content"
    click_button "Update Note"

    assert_text "Note was successfully updated."
    assert_text "Updated note content"

    within("article", text: "Updated note content") do
      accept_confirm do
        click_button "Delete"
      end
    end

    assert_text "Note was successfully deleted."
    assert_no_text "Updated note content"
  end

  test "regular user can view notes but cannot manage another user's note" do
    sign_in_as users(:user), true

    visit admin_notes_url

    assert_selector "h1", text: "Notes"
    assert_text notes(:admin_note).body

    within("article", text: notes(:admin_note).body) do
      assert_no_link "Edit"
      assert_no_button "Delete"
    end
  end
end

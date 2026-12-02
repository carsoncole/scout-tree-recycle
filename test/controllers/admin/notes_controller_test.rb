require "test_helper"

class Admin::NotesControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in users(:admin)
  end

  test "requires authentication" do
    Session.delete_all
    Current.reset
    cookies.delete(:session_id)

    get admin_notes_url

    assert_redirected_to new_admin_session_url
  end

  test "lists notes for any authenticated user" do
    sign_in users(:user)

    get admin_notes_url

    assert_response :success
    assert_select "h1", text: "Notes"
    assert_includes response.body, notes(:admin_note).body
    assert_includes response.body, notes(:user_note).body
  end

  test "shows note author and updated time" do
    get admin_notes_url

    assert_response :success
    assert_includes response.body, notes(:admin_note).user.email
    assert_includes response.body, "Last updated"
  end

  test "renders markdown in note body" do
    Note.create!(user: users(:admin), body: "Use **bold** and [docs](https://example.com)")

    get admin_notes_url

    assert_response :success
    assert_includes response.body, "<strong>bold</strong>"
    assert_includes response.body, 'href="https://example.com"'
  end

  test "creates a note for the current user" do
    sign_in users(:user)

    assert_difference("Note.count") do
      post admin_notes_url, params: { note: { body: "New shared note" } }
    end

    note = Note.recent_first.first
    assert_equal users(:user), note.user
    assert_equal "New shared note", note.body
    assert_redirected_to admin_notes_url
    assert_equal "Note was successfully created.", flash[:notice]
  end

  test "rejects invalid note" do
    assert_no_difference("Note.count") do
      post admin_notes_url, params: { note: { body: "" } }
    end

    assert_response :unprocessable_entity
  end

  test "user can edit their own note" do
    sign_in users(:user)
    note = notes(:user_note)

    patch admin_note_url(note), params: { note: { body: "Updated by owner" } }

    assert_redirected_to admin_notes_url
    assert_equal "Updated by owner", note.reload.body
  end

  test "user cannot edit another user's note" do
    sign_in users(:user)
    note = notes(:admin_note)

    patch admin_note_url(note), params: { note: { body: "Should not change" } }

    assert_redirected_to admin_notes_url
    assert_equal "You are not authorized to modify this note.", flash[:alert]
    assert_not_equal "Should not change", note.reload.body
  end

  test "admin can edit any note" do
    note = notes(:user_note)

    patch admin_note_url(note), params: { note: { body: "Updated by admin" } }

    assert_redirected_to admin_notes_url
    assert_equal "Updated by admin", note.reload.body
  end

  test "user can delete their own note" do
    sign_in users(:user)
    note = notes(:user_note)

    assert_difference("Note.count", -1) do
      delete admin_note_url(note)
    end

    assert_redirected_to admin_notes_url
    assert_equal "Note was successfully deleted.", flash[:notice]
  end

  test "user cannot delete another user's note" do
    sign_in users(:user)
    note = notes(:admin_note)

    assert_no_difference("Note.count") do
      delete admin_note_url(note)
    end

    assert_redirected_to admin_notes_url
    assert_equal "You are not authorized to modify this note.", flash[:alert]
  end

  test "admin can delete any note" do
    note = notes(:user_note)

    assert_difference("Note.count", -1) do
      delete admin_note_url(note)
    end

    assert_redirected_to admin_notes_url
  end

  test "show redirects to notes index" do
    note = notes(:admin_note)

    get admin_note_url(note)

    assert_redirected_to admin_notes_path(anchor: ActionView::RecordIdentifier.dom_id(note))
  end

  test "settings page links to notes" do
    get admin_settings_url

    assert_response :success
    assert_select "a[href=?]", admin_notes_path, minimum: 1
  end
end

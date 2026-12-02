require "test_helper"

class NoteTest < ActiveSupport::TestCase
  test "is valid with a body and user" do
    note = Note.new(body: "Check the staging area.", user: users(:admin))

    assert note.valid?
  end

  test "is invalid without a body" do
    note = Note.new(body: "", user: users(:admin))

    assert_not note.valid?
    assert_includes note.errors[:body], "can't be blank"
  end

  test "is valid without a user" do
    note = Note.new(body: "Legacy note")

    assert note.valid?
  end

  test "recent_first orders by updated_at descending" do
    older = Note.create!(body: "Older", user: users(:admin), updated_at: 2.days.ago)
    newer = Note.create!(body: "Newer", user: users(:admin), updated_at: 1.hour.ago)

    ordered = Note.recent_first.to_a

    assert_operator ordered.index(newer), :<, ordered.index(older)
  end
end

require "test_helper"

class BackupRestoreTest < ActiveSupport::TestCase
  test "detects a settings JSON file" do
    table = BackupRestore.detect(filename: "settings.json", content: SettingsRestore.export(Setting.instance))

    assert_equal "settings", table.key
  end

  test "detects reservations from reservation columns" do
    csv = "name,email,street,status\ntest,test@example.com,1 Main St,pending_pickup\n"

    table = BackupRestore.detect(filename: "anything.csv", content: csv)

    assert_equal "reservations", table.key
  end

  test "detects contacts from contact columns" do
    csv = "name,email,street,marketing_1_email_sent_at\ntest,test@example.com,1 Main St,\n"

    table = BackupRestore.detect(filename: "anything.csv", content: csv)

    assert_equal "contacts", table.key
  end

  test "detects zones from name and address columns" do
    csv = "name,street,city\nZone 1,1 Main St,Bainbridge Island\n"

    table = BackupRestore.detect(filename: "anything.csv", content: csv)

    assert_equal "zones", table.key
  end

  test "detects routes from a zone column" do
    csv = "name,street,zone\nRoute 1,1 Main St,Zone 1\n"

    table = BackupRestore.detect(filename: "anything.csv", content: csv)

    assert_equal "routes", table.key
  end

  test "detects points from route, order and coordinates" do
    csv = "route,order,latitude,longitude\nRoute 1,1,40.1,-74.2\n"

    table = BackupRestore.detect(filename: "anything.csv", content: csv)

    assert_equal "points", table.key
  end

  test "uses the filename to disambiguate minimal reservation and contact files" do
    minimal = "name,email,street\ntest,test@example.com,1 Main St\n"

    assert_equal "reservations", BackupRestore.detect(filename: "reservations.csv", content: minimal).key
    assert_equal "contacts", BackupRestore.detect(filename: "contacts.csv", content: minimal).key
  end

  test "returns nil for unknown fields" do
    assert_nil BackupRestore.detect(filename: "mystery.csv", content: "foo,bar\n1,2\n")
  end

  test "returns nil for blank content" do
    assert_nil BackupRestore.detect(filename: "empty.csv", content: "\n")
  end
end

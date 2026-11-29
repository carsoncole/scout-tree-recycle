require "test_helper"

class BackupRestoreJobTest < ActiveJob::TestCase
  test "restores the detected table and records it in the log" do
    csv = "name,street\nJob Restored Zone,123 Main St\n"

    assert_difference "Zone.count", 1 do
      BackupRestoreJob.perform_now(table: "zones", csv: csv, filename: "zones.csv", user: users(:admin))
    end

    log = Log.of_type("job").where(error_type: "BackupRestoreJob").last
    assert log
    assert_match "Zones table restored from zones.csv", log.message
    assert_equal "zones", log.context["table"]
    assert_equal "Zones", log.context["table_label"]
    assert_equal 1, log.context["created"]
  end

  test "records row failures in the system logs" do
    csv = "name,zone\nBad Route,Missing Zone\n"

    assert_difference "Log.count", 2 do
      BackupRestoreJob.perform_now(table: "routes", csv: csv, filename: "routes.csv")
    end

    assert Log.where(error_type: "RoutesRestore", severity: "error").exists?
    assert Log.of_type("job").where(error_type: "BackupRestoreJob").exists?
  end
end

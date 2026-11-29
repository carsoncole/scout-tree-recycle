require "test_helper"
require "csv"

class Admin::BackupsControllerTest < ActionDispatch::IntegrationTest
  test "requires authentication" do
    post admin_backups_url
    assert_redirected_to new_admin_session_url

    post schedule_admin_backups_url
    assert_redirected_to new_admin_session_url

    post restore_admin_backups_url
    assert_redirected_to new_admin_session_url
  end

  test "non-admin users cannot download, schedule, or restore" do
    sign_in users(:user)

    post admin_backups_url
    assert_redirected_to admin_data_url
    assert_equal "You are not authorized to perform this data action.", flash[:alert]

    post schedule_admin_backups_url, params: { setting: { backup_email: "qa@example.com" } }
    assert_redirected_to admin_data_url
    assert_equal "You are not authorized to perform this data action.", flash[:alert]

    post restore_admin_backups_url
    assert_redirected_to admin_data_url
    assert_equal "You are not authorized to perform this data action.", flash[:alert]
  end

  test "downloads a zip with the selected datasets and a manifest" do
    sign_in

    post admin_backups_url, params: { datasets: %w[reservations contacts route_info settings] }

    assert_response :success
    assert_equal "application/zip", response.media_type
    assert_includes response.headers["Content-Disposition"], "troop-100-tree-recycle-backup-"
    assert_includes response.headers["Content-Disposition"], ".zip"

    files = zip_entries(response.body)

    assert_equal %w[contacts.csv manifest.json points.csv reservations.csv routes.csv settings.json zones.csv], files.keys.sort

    manifest = JSON.parse(files.fetch("manifest.json"))
    assert_equal "tree-recycle-backup", manifest["format"]
    assert_equal 1, manifest["version"]
    assert_equal %w[reservations contacts route_info settings], manifest["datasets"].map { |dataset| dataset["key"] }
    assert_equal Reservation.count, manifest.dig("datasets", 0, "record_count")
    assert_equal Contact.count, manifest.dig("datasets", 1, "record_count")
    assert_equal Zone.count + Route.count + Point.count, manifest.dig("datasets", 2, "record_count")
    assert_equal %w[zones.csv routes.csv points.csv], manifest.dig("datasets", 2, "filenames")

    assert_includes files.fetch("reservations.csv"), reservations(:pending_pickup_1).email
    assert_includes files.fetch("contacts.csv"), contacts(:full).email
    assert_includes files.fetch("zones.csv"), zones(:one).name
    assert_includes files.fetch("routes.csv"), routes(:one).name
    assert_includes files.fetch("points.csv"), routes(:one).name
    assert_equal Setting.instance.organization_name, JSON.parse(files.fetch("settings.json")).dig("setting", "organization_name")
  end

  test "downloads only the selected dataset" do
    sign_in

    post admin_backups_url, params: { datasets: [ "settings" ] }

    assert_response :success
    files = zip_entries(response.body)

    assert_includes files.keys, "settings.json"
    assert_not_includes files.keys, "reservations.csv"
    assert_not_includes files.keys, "contacts.csv"
    assert_not_includes files.keys, "zones.csv"
  end

  test "download filename falls back when the home page header is blank" do
    sign_in
    Setting.instance.update!(organization_name: nil, home_page_header: "")

    post admin_backups_url, params: { datasets: [ "reservations" ] }

    assert_response :success
    assert_includes response.headers["Content-Disposition"], "scout-tree-recycle-backup-"
  end

  test "requires at least one dataset to download" do
    sign_in

    post admin_backups_url

    assert_redirected_to admin_data_url
    assert_equal "Choose at least one dataset to back up.", flash[:alert]
  end

  test "saves the daily backup schedule and dataset selection" do
    sign_in

    post schedule_admin_backups_url, params: {
      setting: {
        is_backup_schedule_enabled: "1",
        backup_email: "exports@example.com",
        backup_time: "06:30"
      },
      datasets: [ "route_info" ]
    }

    assert_redirected_to admin_data_url
    assert_equal "Daily backup schedule saved.", flash[:notice]

    setting = Setting.instance.reload
    assert setting.backup_schedule_configured?
    assert_equal "exports@example.com", setting.backup_email
    assert_equal "06:30", setting.backup_time
    assert_equal [ "route_info" ], setting.backup_dataset_keys
  end

  test "rejects an invalid backup schedule" do
    sign_in

    post schedule_admin_backups_url, params: {
      setting: {
        is_backup_schedule_enabled: "1",
        backup_email: "not-an-email",
        backup_time: "06:00"
      },
      datasets: %w[reservations settings]
    }

    assert_redirected_to admin_data_url
    assert_match "valid email address", flash[:alert]
    assert_not Setting.instance.reload.is_backup_schedule_enabled?
  end

  test "restores settings from a json file" do
    sign_in
    setting = Setting.instance
    payload = JSON.parse(SettingsRestore.export(setting))
    payload["setting"]["organization_name"] = "Restored Troop"
    payload["setting"]["default_city"] = "Portland"

    post restore_admin_backups_url, params: {
      file: upload(payload.to_json, "settings.json", "application/json")
    }

    assert_redirected_to admin_data_url
    assert_equal "Settings table restored from settings.json.", flash[:notice]
    assert_equal "Restored Troop", setting.reload.organization_name
    assert_equal "Portland", setting.default_city

    log = Log.of_type("system").where(message: "Settings table restored from settings.json.").last
    assert log
    assert_equal "settings", log.context["table"]
  end

  test "rejects an invalid settings restore" do
    sign_in
    original_name = Setting.instance.organization_name

    post restore_admin_backups_url, params: {
      file: upload("{not json", "settings.json", "application/json")
    }

    assert_redirected_to admin_data_url
    assert_equal "Settings file is not valid JSON.", flash[:alert]
    assert_equal original_name, Setting.instance.reload.organization_name
  end

  test "requires a backup file to restore" do
    sign_in

    post restore_admin_backups_url

    assert_redirected_to admin_data_url
    assert_equal "Please choose a backup file to restore.", flash[:alert]
  end

  test "queues a reservations restore and records the table" do
    sign_in
    csv = <<~CSV
      name,email,street,status
      Restored Person,restored.person@example.com,123 Main St,pending_pickup
    CSV

    assert_enqueued_with(job: BackupRestoreJob) do
      post restore_admin_backups_url, params: {
        file: upload(csv, "reservations.csv", "text/csv")
      }
    end

    assert_redirected_to admin_data_url
    assert_equal "Reservations restore queued. Check the System Logs for results.", flash[:notice]

    assert_difference "Reservation.count", 1 do
      perform_enqueued_jobs
    end

    restored = Reservation.find_by(email: "restored.person@example.com")
    assert restored
    assert_equal "Restored Person", restored.name

    log = Log.of_type("job").where(error_type: "BackupRestoreJob").last
    assert log
    assert_match "Reservations table restored from reservations.csv", log.message
    assert_equal "reservations", log.context["table"]
  end

  test "queues a contacts restore and records the table" do
    sign_in
    csv = <<~CSV
      name,email,street
      Restored Contact,restored.contact@example.com,123 Main St
    CSV

    assert_enqueued_with(job: BackupRestoreJob) do
      post restore_admin_backups_url, params: {
        file: upload(csv, "contacts.csv", "text/csv")
      }
    end

    assert_redirected_to admin_data_url
    assert_equal "Contacts restore queued. Check the System Logs for results.", flash[:notice]

    assert_difference "Contact.count", 1 do
      perform_enqueued_jobs
    end

    restored = Contact.find_by(email: "restored.contact@example.com")
    assert restored
    assert_equal "Restored Contact", restored.name

    log = Log.of_type("job").where(error_type: "BackupRestoreJob").last
    assert_match "Contacts table restored from contacts.csv", log.message
    assert_equal "contacts", log.context["table"]
  end

  test "detects and queues a zones restore" do
    sign_in
    csv = "name,street\nRestored Zone,123 Main St\n"

    assert_enqueued_with(job: BackupRestoreJob) do
      post restore_admin_backups_url, params: { file: upload(csv, "zones.csv", "text/csv") }
    end

    assert_equal "Zones restore queued. Check the System Logs for results.", flash[:notice]

    assert_difference "Zone.count", 1 do
      perform_enqueued_jobs
    end

    assert Zone.exists?(name: "Restored Zone")
    log = Log.of_type("job").where(error_type: "BackupRestoreJob").last
    assert_match "Zones table restored from zones.csv", log.message
    assert_equal "zones", log.context["table"]
  end

  test "detects and queues a routes restore" do
    sign_in
    csv = "name,zone\nRestored Route,Zone 2\n"

    assert_enqueued_with(job: BackupRestoreJob) do
      post restore_admin_backups_url, params: { file: upload(csv, "routes.csv", "text/csv") }
    end

    assert_equal "Routes restore queued. Check the System Logs for results.", flash[:notice]

    assert_difference "Route.count", 1 do
      perform_enqueued_jobs
    end

    route = Route.find_by(name: "Restored Route")
    assert route
    assert_equal zones(:two).id, route.zone_id

    log = Log.of_type("job").where(error_type: "BackupRestoreJob").last
    assert_match "Routes table restored from routes.csv", log.message
    assert_equal "routes", log.context["table"]
  end

  test "detects and queues a points restore" do
    sign_in
    csv = "route,order,latitude,longitude\nLower Manhattan,9,40.70000,-74.01000\n"

    assert_enqueued_with(job: BackupRestoreJob) do
      post restore_admin_backups_url, params: { file: upload(csv, "points.csv", "text/csv") }
    end

    assert_equal "Points restore queued. Check the System Logs for results.", flash[:notice]

    assert_difference "Point.count", 1 do
      perform_enqueued_jobs
    end

    assert Point.exists?(route: routes(:one), latitude: 40.7, longitude: -74.01)

    log = Log.of_type("job").where(error_type: "BackupRestoreJob").last
    assert_match "Points table restored from points.csv", log.message
    assert_equal "points", log.context["table"]
  end

  test "rejects a file whose fields do not match a supported table" do
    sign_in

    assert_no_enqueued_jobs do
      post restore_admin_backups_url, params: {
        file: upload("foo,bar\n1,2\n", "mystery.csv", "text/csv")
      }
    end

    assert_redirected_to admin_data_url
    assert_equal "Could not determine which table this file belongs to. Choose a CSV or JSON file from a Tree Recycle backup.", flash[:alert]
  end

  private

  def teardown
    @uploads&.each { |file| file.close! }
    super
  end

  def zip_entries(body)
    entries = {}
    Zip::File.open_buffer(StringIO.new(body)) do |zip|
      zip.each { |entry| entries[entry.name] = entry.get_input_stream.read }
    end
    entries
  end

  def upload(content, filename, type)
    file = Tempfile.new([ "backup", File.extname(filename) ])
    (@uploads ||= []) << file
    file.binmode
    file.write(content)
    file.rewind
    Rack::Test::UploadedFile.new(file.path, type, original_filename: filename)
  end
end

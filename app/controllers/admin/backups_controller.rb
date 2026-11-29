class Admin::BackupsController < Admin::BaseController
  before_action :require_admin_access

  def create
    backup = build_backup
    return if performed?

    send_data backup.to_zip,
      filename: backup.filename,
      type: "application/zip",
      disposition: "attachment"
  end

  def schedule
    setting = Setting.instance
    return redirect_to admin_data_path, alert: "Complete the initial settings before scheduling backups." if setting.nil?

    setting.assign_attributes(schedule_params)
    setting.backup_dataset_keys = selected_dataset_keys

    if setting.save
      redirect_to admin_data_path, notice: "Daily backup schedule saved."
    else
      redirect_to admin_data_path, alert: setting.errors.full_messages.to_sentence
    end
  end

  # Accepts any single CSV or JSON file from a backup zip. BackupRestore
  # inspects the fields to identify the table, then the matching restore runs.
  def restore
    file = params[:file]
    unless file.respond_to?(:read)
      return redirect_to admin_data_path, alert: "Please choose a backup file to restore."
    end

    content = file.read
    if content.bytesize > BackupRestore::MAX_FILE_SIZE
      return redirect_to admin_data_path, alert: "Backup file is too large (maximum 10 MB)."
    end

    content = content.force_encoding("UTF-8").scrub
    filename = file.original_filename.to_s
    table = BackupRestore.detect(filename: filename, content: content)

    unless table
      return redirect_to admin_data_path,
        alert: "Could not determine which table this file belongs to. Choose a CSV or JSON file from a Tree Recycle backup."
    end

    if content.bytesize > table.max_file_size
      return redirect_to admin_data_path,
        alert: "#{table.label} file is too large (maximum #{table.max_file_size / 1.megabyte} MB)."
    end

    if table.key == "settings"
      restore_settings_file(content, filename)
    else
      BackupRestoreJob.perform_later(
        table: table.key,
        csv: content,
        filename: filename,
        user: Current.user
      )
      redirect_to admin_data_path, notice: "#{table.label} restore queued. Check the System Logs for results."
    end
  end

  private

  def restore_settings_file(content, filename)
    result = SettingsRestore.new(json: content, user: Current.user).perform

    if result.success?
      Log.create(
        log_type: "system",
        message: "Settings table restored from #{filename}.",
        severity: "info",
        handled: true,
        skip_notification: true,
        context: {
          table: "settings",
          table_label: "Settings",
          filename: filename,
          user: Current.user&.email
        }
      )
      redirect_to admin_data_path, notice: "Settings table restored from #{filename}."
    else
      redirect_to admin_data_path, alert: result.errors.to_sentence
    end
  end

  def require_admin_access
    unless Current.user.admin?
      redirect_to admin_data_path, alert: "You are not authorized to perform this data action."
    end
  end

  def selected_dataset_keys
    Backup.sanitize_dataset_keys(params[:datasets])
  end

  def build_backup
    keys = selected_dataset_keys
    if keys.empty?
      redirect_to admin_data_path, alert: "Choose at least one dataset to back up."
      return
    end

    setting = Setting.instance
    if keys.include?("settings") && setting.nil?
      redirect_to admin_data_path, alert: "Complete the initial settings before backing up settings."
      return
    end

    Backup.new(datasets: keys, setting: setting)
  end

  def schedule_params
    params.require(:setting).permit(:is_backup_schedule_enabled, :backup_email, :backup_time)
  end
end

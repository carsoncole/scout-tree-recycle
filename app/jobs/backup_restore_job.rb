# Restores one CSV table from an uploaded backup file in the background so
# large files do not time out the browser request. The table is chosen by
# BackupRestore from the file's fields. Every run is recorded in the System
# Logs with the "job" log type and the table that was imported; rows that
# cannot be restored are also recorded there as individual error entries.
class BackupRestoreJob < ApplicationJob
  queue_as :default

  def perform(table:, csv:, filename:, user: nil)
    entry = BackupRestore.table(table)
    raise ArgumentError, "Unknown restore table: #{table}" unless entry

    result = entry.restore_class.new(csv: csv, filename: filename, user: user).perform

    Log.create(
      log_type: "job",
      message: log_message(entry, filename, result),
      error_type: "BackupRestoreJob",
      severity: result.error.present? || result.failed.positive? ? "warning" : "info",
      handled: true,
      skip_notification: true,
      context: {
        table: entry.key,
        table_label: entry.label,
        user: user&.email,
        filename: filename,
        created: result.created,
        updated: result.updated,
        skipped: result.skipped,
        failed: result.failed,
        error: result.error,
        row_errors: result.row_errors.first(5)
      }
    )
  end

  private

  def log_message(entry, filename, result)
    if result.error.present?
      "#{entry.label} table restore failed from #{filename}: #{result.error}"
    else
      "#{entry.label} table restored from #{filename}: created #{result.created}, updated #{result.updated}, skipped #{result.skipped}, failed #{result.failed}."
    end
  end
end

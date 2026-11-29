require "csv"

# Shared CSV restore behavior for tables that map one row to one record and
# match existing records by a natural key. Subclasses describe the model,
# columns, headers, and how to find an existing record. Restores update
# matches and create missing records, but never delete anything.
class CsvTableRestore
  MAX_FILE_SIZE = 10.megabytes

  class RowError < StandardError; end

  Result = Struct.new(:table, :created, :updated, :skipped, :failed, :error, :row_errors, keyword_init: true) do
    def success?
      error.blank?
    end
  end

  class << self
    def table_key
      raise NotImplementedError
    end

    def table_label
      raise NotImplementedError
    end

    def required_headers
      raise NotImplementedError
    end

    def model
      raise NotImplementedError
    end

    def restorable_columns
      model.column_names - %w[id]
    end

    def export
      model.to_csv
    end
  end

  def initialize(csv:, filename:, user: nil)
    @csv = csv.to_s
    @filename = filename.to_s
    @user = user
    @created = 0
    @updated = 0
    @skipped = 0
    @failed = 0
    @row_errors = []
  end

  def perform
    return failure("Please choose a #{self.class.table_label.downcase} CSV file.") if @csv.strip.empty?
    return failure("#{self.class.table_label} CSV file is too large (maximum 10 MB).") if @csv.bytesize > MAX_FILE_SIZE

    content = @csv.dup.force_encoding("UTF-8").scrub.delete_prefix("\uFEFF")
    rows = parse_rows(content)
    return rows if rows.is_a?(Result)

    headers = rows.headers.map { |header| header.to_s.strip }
    missing = self.class.required_headers - headers
    if missing.any?
      return failure("The CSV file is not a Tree Recycle #{self.class.table_key} export. Missing columns: #{missing.join(', ')}.")
    end

    data_rows = 0

    rows.each.with_index(2) do |row, row_number|
      next if row.fields.all? { |value| value.to_s.strip.empty? }

      data_rows += 1

      begin
        attrs = build_attrs(row)
        restore_row(row_number, attrs)
      rescue RowError => e
        record_failure(row_number, attrs, [ e.message ])
      rescue ArgumentError, ActiveRecord::ActiveRecordError => e
        record_failure(row_number, attrs, [ e.message ])
      end
    end

    return failure("The CSV file did not contain any data rows.") if data_rows.zero?

    result
  rescue CSV::MalformedCSVError => e
    failure("Could not parse CSV: #{e.message}")
  end

  private

  def parse_rows(content)
    CSV.parse(content, headers: true)
  rescue CSV::MalformedCSVError, ArgumentError
    begin
      CSV.parse(content, headers: true, liberal_parsing: true)
    rescue CSV::MalformedCSVError, ArgumentError => liberal_error
      failure("Could not parse CSV: #{liberal_error.message}")
    end
  end

  def build_attrs(row)
    attrs = {}

    row.each do |header, value|
      key = header.to_s.strip
      next unless self.class.restorable_columns.include?(key)

      attrs[key] = value.to_s.strip
    end

    prepare_attrs(row, attrs)
  end

  # Subclasses resolve names into foreign keys or reject rows they cannot map.
  def prepare_attrs(_row, attrs)
    attrs
  end

  def restore_row(row_number, attrs)
    existing = find_existing(attrs)
    record = existing || self.class.model.new
    record.assign_attributes(attrs)

    unless record.valid?
      record_failure(row_number, attrs, record.errors.full_messages)
      return
    end

    if existing
      # Preserve the timestamps and other columns exactly as they appear in
      # the backup instead of letting ActiveRecord touch updated_at.
      record.update_columns(record.attributes.slice(*attrs.keys))
      @updated += 1
    else
      record.save!
      @created += 1
    end
  end

  def find_existing(_attrs)
    raise NotImplementedError
  end

  def row_identifier(attrs)
    attrs = attrs.to_h
    attrs["name"].presence || attrs["route"].presence
  end

  def record_failure(row_number, attrs, errors)
    @failed += 1
    @row_errors << { row: row_number, record: row_identifier(attrs), errors: errors }
    log_failure(row_number, attrs, errors)
  end

  def result
    Result.new(
      table: self.class.table_key,
      created: @created,
      updated: @updated,
      skipped: @skipped,
      failed: @failed,
      error: nil,
      row_errors: @row_errors
    )
  end

  def failure(message)
    Log.create(
      log_type: "error",
      message: "#{self.class.table_label} restore failed: #{message}",
      error_type: self.class.name,
      severity: "error",
      handled: false,
      skip_notification: true,
      context: { user: @user&.email, filename: @filename, table: self.class.table_key }
    )

    Result.new(
      table: self.class.table_key,
      created: 0,
      updated: 0,
      skipped: 0,
      failed: 0,
      error: message,
      row_errors: []
    )
  end

  def log_failure(row_number, attrs, errors)
    identifier = row_identifier(attrs)

    Log.create(
      log_type: "error",
      message: "#{self.class.table_label} restore failed for row #{row_number} (#{identifier.presence || "no name"}): #{errors.join(", ")}",
      error_type: self.class.name,
      severity: "error",
      handled: false,
      skip_notification: true,
      context: {
        user: @user&.email,
        filename: @filename,
        table: self.class.table_key,
        row: row_number,
        record: identifier,
        errors: errors
      }
    )
  end
end

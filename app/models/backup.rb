require "zip"

# Builds a zip containing the selected datasets (reservations, contacts,
# route info, settings) and a manifest. Download, email, and the daily schedule
# all use this object so new datasets only need one registry entry. Restoring
# is handled per table so a backup can be restored piecemeal.
class Backup
  FORMAT = "tree-recycle-backup"
  VERSION = 1
  FALLBACK_SLUG = "scout-tree-recycle"
  MANIFEST_FILENAME = "manifest.json"

  class Error < StandardError; end

  # A dataset may produce more than one file. The grouped route info dataset,
  # for example, writes zones.csv, routes.csv, and points.csv together.
  Dataset = Struct.new(:key, :label, :description, :filenames, :files, :count, keyword_init: true) do
    # Backwards-compatible shortcut for single-file datasets.
    def filename
      filenames.first
    end
  end

  DATASETS = {
    "reservations" => Dataset.new(
      key: "reservations",
      label: "Reservations",
      description: "Every reservation with its mapped fields, route name, and timestamps.",
      filenames: %w[reservations.csv],
      files: ->(_setting) { { "reservations.csv" => ReservationsRestore.export } },
      count: ->(_setting) { Reservation.count }
    ),
    "contacts" => Dataset.new(
      key: "contacts",
      label: "Contacts",
      description: "Every contact, including marketing send history and unsubscribe status.",
      filenames: %w[contacts.csv],
      files: ->(_setting) { { "contacts.csv" => ContactsRestore.export } },
      count: ->(_setting) { Contact.count }
    ),
    "route_info" => Dataset.new(
      key: "route_info",
      label: "Zones, routes & points",
      description: "Every zone, route, and route boundary point, including zone assignments.",
      filenames: %w[zones.csv routes.csv points.csv],
      files: lambda { |_setting|
        {
          "zones.csv" => ZonesRestore.export,
          "routes.csv" => RoutesRestore.export,
          "points.csv" => PointsRestore.export
        }
      },
      count: ->(_setting) { Zone.count + Route.count + Point.count }
    ),
    "settings" => Dataset.new(
      key: "settings",
      label: "Settings",
      description: "All settings, including credentials such as SMTP, Twilio, Stripe, AWS and Resend API keys, and driver passwords.",
      filenames: %w[settings.json],
      files: ->(setting) { { "settings.json" => SettingsRestore.export(setting) } },
      count: ->(setting) { setting ? 1 : 0 }
    )
  }.freeze

  def self.dataset_keys
    DATASETS.keys
  end

  def self.sanitize_dataset_keys(keys)
    Array(keys).map(&:to_s).reject(&:blank?).uniq & dataset_keys
  end

  attr_reader :dataset_keys, :setting

  def initialize(datasets: self.class.dataset_keys, setting: Setting.instance)
    @dataset_keys = self.class.sanitize_dataset_keys(datasets)
    @setting = setting
  end

  def datasets
    DATASETS.values_at(*dataset_keys).compact
  end

  def empty?
    dataset_keys.empty?
  end

  def filename(timestamp = Time.current)
    slug = setting&.backup_slug.presence || FALLBACK_SLUG
    "#{slug}-backup-#{timestamp.strftime("%Y%m%d-%H%M%S")}.zip"
  end

  def contents
    datasets.each_with_object({}) do |dataset, files|
      files.merge!(dataset.files.call(setting))
    end
  end

  def manifest
    {
      "format" => FORMAT,
      "version" => VERSION,
      "exported_at" => Time.current.iso8601,
      "home_page_header" => setting&.home_page_header,
      "datasets" => datasets.map do |dataset|
        entry = {
          "key" => dataset.key,
          "filename" => dataset.filename,
          "record_count" => dataset.count.call(setting)
        }
        entry["filenames"] = dataset.filenames if dataset.filenames.many?
        entry
      end
    }
  end

  def to_zip
    raise Error, "Choose at least one dataset to back up." if empty?
    if dataset_keys.include?("settings") && setting.nil?
      raise Error, "Complete the initial settings before backing up settings."
    end

    buffer = Zip::OutputStream.write_buffer do |zip|
      add_entry(zip, MANIFEST_FILENAME, manifest.to_json)
      contents.each { |name, content| add_entry(zip, name, content) }
    end

    buffer.string
  end

  private

  def add_entry(zip, name, content)
    zip.put_next_entry(name)
    zip.write(content.to_s)
  end
end

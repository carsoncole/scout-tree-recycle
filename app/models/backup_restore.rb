require "csv"

# Identifies which table an uploaded backup file contains. The upload is one
# CSV or JSON file taken from a backup zip, so admins no longer have to pick a
# restore form that matches the file. Detection looks at the file's fields and
# uses the filename only to disambiguate minimal exports.
class BackupRestore
  MAX_FILE_SIZE = 10.megabytes

  Table = Struct.new(:key, :label, :restore_class, :max_file_size, keyword_init: true)

  TABLES = {
    "settings" => Table.new(
      key: "settings",
      label: "Settings",
      restore_class: SettingsRestore,
      max_file_size: SettingsRestore::MAX_FILE_SIZE
    ),
    "reservations" => Table.new(
      key: "reservations",
      label: "Reservations",
      restore_class: ReservationsRestore,
      max_file_size: ReservationsRestore::MAX_FILE_SIZE
    ),
    "contacts" => Table.new(
      key: "contacts",
      label: "Contacts",
      restore_class: ContactsRestore,
      max_file_size: ContactsRestore::MAX_FILE_SIZE
    ),
    "zones" => Table.new(
      key: "zones",
      label: "Zones",
      restore_class: ZonesRestore,
      max_file_size: ZonesRestore::MAX_FILE_SIZE
    ),
    "routes" => Table.new(
      key: "routes",
      label: "Routes",
      restore_class: RoutesRestore,
      max_file_size: RoutesRestore::MAX_FILE_SIZE
    ),
    "points" => Table.new(
      key: "points",
      label: "Points",
      restore_class: PointsRestore,
      max_file_size: PointsRestore::MAX_FILE_SIZE
    )
  }.freeze

  RESERVATION_MARKERS = %w[
    status
    donation_type
    route_id
    route
    house_number
    street_name
    pickup_notes
    address_match_status
  ].freeze

  CONTACT_MARKERS = %w[
    marketing_1_email_sent_at
    marketing_2_email_sent_at
    is_unsubscribed_from_marketing
    unsubscribed_at
  ].freeze

  class << self
    def table(key)
      TABLES[key.to_s]
    end

    # Returns the matching Table, or nil when the fields do not identify a
    # supported Tree Recycle dataset.
    def detect(filename:, content:)
      content = content.to_s.dup.force_encoding("UTF-8").scrub.delete_prefix("\uFEFF")
      return nil if content.strip.empty?
      return TABLES["settings"] if content.lstrip.start_with?("{")

      table_for_headers(csv_headers(content), filename)
    end

    private

    def csv_headers(content)
      line = content.each_line.find { |candidate| candidate.strip.present? }
      return [] unless line

      parse_csv_line(line)
    end

    def parse_csv_line(line)
      Array(CSV.parse_line(line)).map { |header| header.to_s.strip.downcase }
    rescue CSV::MalformedCSVError, ArgumentError
      begin
        Array(CSV.parse_line(line, liberal_parsing: true)).map { |header| header.to_s.strip.downcase }
      rescue CSV::MalformedCSVError, ArgumentError
        []
      end
    end

    def table_for_headers(headers, filename)
      return nil if headers.empty?
      return TABLES["points"] if points_headers?(headers)
      return TABLES["routes"] if headers.include?("zone")
      return TABLES["reservations"] if (headers & RESERVATION_MARKERS).any?
      return TABLES["contacts"] if (headers & CONTACT_MARKERS).any?

      if headers.include?("email")
        return reservations_filename?(filename) ? TABLES["reservations"] : TABLES["contacts"]
      end

      if headers.include?("name")
        return TABLES["routes"] if filename.to_s.downcase.include?("route")

        return TABLES["zones"]
      end

      nil
    end

    def points_headers?(headers)
      headers.include?("order") &&
        headers.include?("route") &&
        headers.include?("latitude") &&
        headers.include?("longitude")
    end

    def reservations_filename?(filename)
      File.basename(filename.to_s.downcase).include?("reservation")
    end
  end
end

# Restores routes from routes.csv inside a backup zip. Routes are matched by
# name and their zone is resolved from the zone name written by the export.
# Matching routes are updated and missing routes are created. Restores never
# delete routes.
class RoutesRestore < CsvTableRestore
  def self.table_key
    "routes"
  end

  def self.table_label
    "Routes"
  end

  def self.required_headers
    %w[name]
  end

  def self.model
    Route
  end

  def self.restorable_columns
    Route.column_names - %w[id zone_id reservations_count]
  end

  private

  def prepare_attrs(row, attrs)
    return attrs unless row.headers.map { |header| header.to_s.strip }.include?("zone")

    zone_name = row["zone"].to_s.strip
    if zone_name.blank?
      attrs["zone_id"] = nil
    else
      zone = Zone.find_by(name: zone_name)
      raise RowError, "Zone not found: #{zone_name}" unless zone

      attrs["zone_id"] = zone.id
    end

    attrs
  end

  def find_existing(attrs)
    Route.find_by(name: attrs["name"])
  end
end

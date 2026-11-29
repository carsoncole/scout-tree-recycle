# Restores zones from zones.csv inside a backup zip. Zones are matched by
# name: matching rows are updated and missing zones are created. Restores
# never delete zones.
class ZonesRestore < CsvTableRestore
  def self.table_key
    "zones"
  end

  def self.table_label
    "Zones"
  end

  def self.required_headers
    %w[name]
  end

  def self.model
    Zone
  end

  private

  def find_existing(attrs)
    Zone.find_by(name: attrs["name"])
  end
end

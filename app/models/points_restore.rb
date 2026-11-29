# Restores route boundary points from points.csv inside a backup zip. Points
# are matched by route name and coordinates, then their order is updated.
# Missing points are created. Restores never delete points or routes.
class PointsRestore < CsvTableRestore
  def self.table_key
    "points"
  end

  def self.table_label
    "Points"
  end

  def self.required_headers
    %w[route latitude longitude]
  end

  def self.model
    Point
  end

  def self.restorable_columns
    Point.column_names - %w[id route_id]
  end

  private

  def prepare_attrs(row, attrs)
    route_name = row["route"].to_s.strip
    raise RowError, "Route can't be blank" if route_name.blank?

    route = Route.find_by(name: route_name)
    raise RowError, "Route not found: #{route_name}" unless route

    attrs["route_id"] = route.id
    attrs
  end

  def find_existing(attrs)
    Point.find_by(
      route_id: attrs["route_id"],
      latitude: attrs["latitude"],
      longitude: attrs["longitude"]
    )
  end

  def row_identifier(attrs)
    Route.where(id: attrs.to_h["route_id"]).pick(:name) || super
  end
end

class Point < ApplicationRecord
  # Columns written to points.csv inside a backup zip. The route is written by
  # name so the export restores on another installation.
  EXPORT_FIELDS = %w[
    route
    order
    latitude
    longitude
    created_at
    updated_at
  ].freeze

  EXPORT_TIMESTAMP_FIELDS = %w[created_at updated_at].freeze

  belongs_to :route

  validates :latitude, presence: true
  validates :longitude, presence: true

  def self.to_csv
    require "csv"

    CSV.generate(headers: EXPORT_FIELDS, write_headers: true) do |csv|
      includes(:route).find_each do |point|
        csv << EXPORT_FIELDS.map { |field| csv_value(point, field) }
      end
    end
  end

  def self.csv_value(point, field)
    case field
    when "route"
      point.route&.name
    when *EXPORT_TIMESTAMP_FIELDS
      point.public_send(field)&.iso8601
    else
      point.public_send(field)
    end
  end
end

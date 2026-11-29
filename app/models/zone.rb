class Zone < ApplicationRecord
  # Columns written to zones.csv inside a backup zip. The same list is
  # accepted by ZonesRestore when a backup is restored.
  EXPORT_FIELDS = %w[
    name
    street
    city
    state
    country
    latitude
    longitude
    created_at
    updated_at
  ].freeze

  EXPORT_TIMESTAMP_FIELDS = %w[created_at updated_at].freeze

  has_many :routes, -> { order(:name) }, dependent: :nullify
  has_many :reservations, through: :routes
  has_one :zone_leader, class_name: "Driver", foreign_key: :zone_leader_zone_id, inverse_of: :zone_leader_zone, dependent: :nullify

  validates :name, presence: true

  scope :ordered, -> { order(:name) }

  # Drivers covering this zone, grouped by the routes they drive. Preload
  # routes with :drivers before calling to avoid extra queries.
  def routes_by_driver
    routes.each_with_object({}) do |route, map|
      route.drivers.each { |driver| (map[driver] ||= []) << route }
    end
  end

  def self.to_csv
    require "csv"

    CSV.generate(headers: EXPORT_FIELDS, write_headers: true) do |csv|
      find_each do |zone|
        csv << EXPORT_FIELDS.map { |field| csv_value(zone, field) }
      end
    end
  end

  def self.csv_value(zone, field)
    if EXPORT_TIMESTAMP_FIELDS.include?(field)
      zone.public_send(field)&.iso8601
    else
      zone.public_send(field)
    end
  end
end

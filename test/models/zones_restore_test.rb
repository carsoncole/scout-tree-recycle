require "test_helper"

class ZonesRestoreTest < ActiveSupport::TestCase
  test "creates zones from a backup csv" do
    csv = <<~CSV
      name,street,city,state,country,latitude,longitude
      Restored Zone,123 Main St,Bainbridge Island,WA,USA,47.6,-122.5
    CSV

    result = ZonesRestore.new(csv: csv, filename: "zones.csv").perform

    assert result.success?
    assert_equal 1, result.created
    assert_equal 0, result.failed

    zone = Zone.find_by(name: "Restored Zone")
    assert zone
    assert_equal "123 Main St", zone.street
    assert_equal "Bainbridge Island", zone.city
  end

  test "updates an existing zone matched by name" do
    csv = "name,street\n#{zones(:one).name},Updated Street\n"

    result = ZonesRestore.new(csv: csv, filename: "zones.csv").perform

    assert result.success?
    assert_equal 0, result.created
    assert_equal 1, result.updated
    assert_equal "Updated Street", zones(:one).reload.street
  end

  test "records a row failure when the name is blank" do
    csv = "name,street\n,No Name\n"

    result = ZonesRestore.new(csv: csv, filename: "zones.csv").perform

    assert result.success?
    assert_equal 1, result.failed
    assert_equal 1, result.row_errors.size
  end
end

require "test_helper"

class RoutesRestoreTest < ActiveSupport::TestCase
  test "creates a route and resolves its zone by name" do
    csv = "name,street,zone\nRestored Route,123 Main St,#{zones(:two).name}\n"

    result = RoutesRestore.new(csv: csv, filename: "routes.csv").perform

    assert result.success?
    assert_equal 1, result.created
    assert_equal 0, result.failed

    route = Route.find_by(name: "Restored Route")
    assert route
    assert_equal zones(:two).id, route.zone_id
  end

  test "updates an existing route and clears a blank zone" do
    route = routes(:one)
    csv = "name,street,zone\n#{route.name},Updated Street,\n"

    result = RoutesRestore.new(csv: csv, filename: "routes.csv").perform

    assert result.success?
    assert_equal 0, result.created
    assert_equal 1, result.updated

    route.reload
    assert_equal "Updated Street", route.street
    assert_nil route.zone_id
  end

  test "records a row failure when the zone is missing" do
    csv = "name,zone\nRestored Route,Missing Zone\n"

    result = RoutesRestore.new(csv: csv, filename: "routes.csv").perform

    assert result.success?
    assert_equal 0, result.created
    assert_equal 1, result.failed
    assert_match "Zone not found", result.row_errors.first[:errors].first
  end

  test "exports the zone name" do
    csv = Route.to_csv

    assert_includes csv, "zone"
    assert_includes csv, routes(:one).zone.name
  end
end

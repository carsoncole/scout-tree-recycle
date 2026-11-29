require "test_helper"

class PointsRestoreTest < ActiveSupport::TestCase
  test "creates a point for the named route" do
    csv = "route,order,latitude,longitude\n#{routes(:one).name},9,40.70000,-74.01000\n"

    result = PointsRestore.new(csv: csv, filename: "points.csv").perform

    assert result.success?
    assert_equal 1, result.created
    assert_equal 0, result.failed

    point = Point.find_by(route: routes(:one), latitude: 40.7, longitude: -74.01)
    assert point
    assert_equal 9, point.order
  end

  test "updates the order of a point matched by route and coordinates" do
    point = points(:one)
    csv = "route,order,latitude,longitude\n#{point.route.name},7,#{point.latitude},#{point.longitude}\n"

    result = PointsRestore.new(csv: csv, filename: "points.csv").perform

    assert result.success?
    assert_equal 0, result.created
    assert_equal 1, result.updated
    assert_equal 7, point.reload.order
  end

  test "records a row failure when the route is missing" do
    csv = "route,order,latitude,longitude\nMissing Route,1,40.1,-74.2\n"

    result = PointsRestore.new(csv: csv, filename: "points.csv").perform

    assert result.success?
    assert_equal 0, result.created
    assert_equal 1, result.failed
    assert_match "Route not found", result.row_errors.first[:errors].first
  end
end

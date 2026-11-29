require "test_helper"

class Admin::RoutesControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in users(:admin)
  end

  test "should show every route polygon on the index map" do
    other = routes(:two)
    4.times do |index|
      other.points.create!(latitude: 41.0 + (index * 0.01), longitude: -74.0 - (index * 0.01), order: index + 1)
    end

    get admin_routes_url

    assert_response :success
    assert_select "h2", text: "Route map", count: 0
    assert_select "p", text: "Every route boundary, labeled with the route name. Click a route name to open it.", count: 0
    assert_select "table td", text: "Unassigned", count: 0
    map = css_select('[data-controller="map"]').first
    assert_includes map["class"], "h-[calc(100dvh-16rem)]"
    assert_includes map["class"], "min-h-[28rem]"
    assert_includes map["class"], "lg:h-[calc(100dvh-18rem)]"

    polygons = JSON.parse(css_select("[data-map-polygons-value]").first["data-map-polygons-value"])
    current = polygons.find { |polygon| polygon["label"] == routes(:one).name }
    neighbor = polygons.find { |polygon| polygon["label"] == other.name }

    assert_equal true, current["permanentLabel"]
    assert_nil current["url"]
    assert_equal admin_route_path(routes(:one)), current["labelUrl"]
    assert_equal "#8b1818", current["color"]
    assert_equal "#d34545", current["fillColor"]
    assert_equal 0.3, current["fillOpacity"]
    assert_operator current["points"].size, :>, 3
    assert_equal true, neighbor["permanentLabel"]
    assert_nil neighbor["url"]
    assert_equal admin_route_path(other), neighbor["labelUrl"]
    assert_equal "#188b3a", neighbor["color"]
    assert_not_equal current["color"], neighbor["color"]
    assert_nil polygons.find { |polygon| polygon["label"] == routes(:unzoned).name }
    assert_select "p", text: /Routes without a bounded area/
    assert_select "p", text: /#{routes(:three).name}/
    assert_select "p", text: /#{routes(:unzoned).name}/
  end

  test "index map includes routes that are not on the current page" do
    mapped = routes(:one)
    20.times do |index|
      Route.create!(
        name: format("Aa %02d", index),
        street: "1 Main St",
        city: "Bainbridge Island",
        state: "WA",
        country: "US"
      )
    end

    get admin_routes_url

    assert_response :success
    assert_select "table a", text: mapped.name, count: 0

    polygons = JSON.parse(css_select("[data-map-polygons-value]").first["data-map-polygons-value"])
    assert polygons.any? { |polygon| polygon["label"] == mapped.name && polygon["permanentLabel"] && polygon["labelUrl"] == admin_route_path(mapped) && polygon["url"].nil? }
  end

  test "index explains when no route has a boundary" do
    Point.delete_all

    get admin_routes_url

    assert_response :success
    assert_select "p", text: "No route boundaries are available. A bounded area requires more than 3 ordered points."
    assert_select "[data-controller=map]", count: 0
  end

  test "should show route with boundary map data" do
    route = routes(:one)

    get admin_route_url(route)

    assert_response :success
    assert_select "h2", text: "Route map", count: 0
    assert_equal [ "Route information", "Drivers", "Route points" ], css_select("h2").map(&:text)
    assert_select ".admin-page-actions a", text: "Edit", count: 0
    assert_select ".admin-page-actions a[href=?]", admin_routes_path, text: "Back to Routes"
    [ "Route information", "Drivers", "Route points" ].each do |heading|
      panel = css_select("section").find { |section| section.at_css("h2")&.text == heading }
      assert_select panel, ".admin-panel-header a[href=?]", edit_admin_route_path(route), text: "Edit", count: 1
    end
    assert_select "dt", text: "Distance", count: 0
    assert_select "dt", text: "Distance to zone", count: 0
    assert_select "dt", text: "Name"
    assert_select "dt", text: "Coordinates"
    assert_select ".flex.flex-wrap > section", count: 2
    assert_select '[data-controller="map"]'
    assert_select "[data-map-polygons-value]"
    assert_select "button#route-points-toggle", count: 0
    assert_select "p", text: /Each polygon point is marked/, count: 0
    assert_select "p", text: "Route boundary area and pickup locations.", count: 0
    assert_select "[data-map-markers-value*=route_point]"
    assert_select "[data-map-markers-value*='#{points(:three).latitude.to_f}']"
    assert_select "[data-map-markers-value*='#{edit_admin_route_point_path(route, points(:three))}']"

    markers = JSON.parse(css_select("[data-map-markers-value]").first["data-map-markers-value"])
    point_marker = markers.find { |marker| marker["role"] == "route_point" && marker["id"] == points(:three).id }

    assert_equal route.name, point_marker["route_name"]
    assert_equal points(:three).order, point_marker["order"]
    assert_equal edit_admin_route_point_path(route, points(:three)), point_marker["edit_url"]

    assert_select ".admin-table-flow--split[style=?]", "--route-point-rows: 3"
    assert_select ".admin-table-flow__continued[aria-hidden=true]", count: 1
    assert_select ".admin-table-flow thead th", text: "Order", count: 2
    assert_equal %w[1 2 3 4 5], css_select(".admin-table-flow tbody td:first-child").map { |cell| cell.text.strip }
  end

  test "should show nearby routes that share a point" do
    route = routes(:one)
    neighbor = routes(:two)
    shared_only = routes(:three)
    outsider = routes(:four)
    shared = points(:one)

    3.times do |index|
      neighbor.points.create!(latitude: 40.8 + (index * 0.01), longitude: -74.2 - (index * 0.01), order: index + 1)
    end
    neighbor.points.create!(latitude: shared.latitude, longitude: shared.longitude, order: 4)
    shared_only.points.create!(latitude: shared.latitude, longitude: shared.longitude, order: 1)
    outsider.points.create!(latitude: 41.23456, longitude: -73.23456, order: 1)

    get admin_route_url(route)

    assert_response :success
    assert_select "p", text: /Nearby routes that border this one are outlined in gray/, count: 0

    polygons = JSON.parse(css_select("[data-map-polygons-value]").first["data-map-polygons-value"])
    nearby_polygon = polygons.find { |polygon| polygon["label"] == neighbor.name }
    current_polygon = polygons.find { |polygon| polygon["label"] == route.name && polygon["color"] == "#2563eb" }

    assert_equal "#6b7280", nearby_polygon["color"]
    assert_equal "#9ca3af", nearby_polygon["fillColor"]
    assert_equal true, nearby_polygon["permanentLabel"]
    assert_nil nearby_polygon["url"]
    assert_equal admin_route_path(neighbor), nearby_polygon["labelUrl"]
    assert_equal true, current_polygon["permanentLabel"]
    assert_nil current_polygon["url"]
    assert_nil current_polygon["labelUrl"]
    assert_equal "#2563eb", current_polygon["color"]
    assert_nil polygons.find { |polygon| polygon["label"] == shared_only.name }
    assert_nil polygons.find { |polygon| polygon["label"] == outsider.name }

    markers = JSON.parse(css_select("[data-map-markers-value]").first["data-map-markers-value"])
    nearby_markers = markers.select { |marker| marker["role"] == "nearby_route_point" }

    assert_includes nearby_markers.map { |marker| marker["route_name"] }, neighbor.name
    assert_includes nearby_markers.map { |marker| marker["route_name"] }, shared_only.name
    assert_not_includes nearby_markers.map { |marker| marker["route_name"] }, outsider.name
    assert nearby_markers.all? { |marker|
      point = Point.find(marker["id"])
      marker["route_name"] == point.route.name && marker["order"] == point.order && marker["edit_url"] == edit_admin_route_point_path(point.route, point)
    }
    assert nearby_markers.any? { |marker| marker["lat"] == shared.latitude.to_f && marker["lng"] == shared.longitude.to_f }
  end

  test "new route form does not build point or driver forms" do
    get new_admin_route_url

    assert_response :success
    assert_select "form[action=?]", admin_routes_path
    assert_select "input[name='route[name]']"
    assert_select "select[name='route[zone_id]']"
    assert_select "h2", text: "Route points", count: 0
    assert_select "h2", text: "Route drivers", count: 0
  end

  test "creates a route with a name and zone" do
    assert_difference("Route.count", 1) do
      post admin_routes_url, params: { route: { name: "Harbor", zone_id: zones(:one).id } }
    end

    route = Route.find_by!(name: "Harbor")
    assert_redirected_to admin_route_path(route)
    assert_equal zones(:one), route.zone
    follow_redirect!
    assert_select "h1", text: "Route: Harbor"
  end

  test "create rerenders the form when the name is missing" do
    assert_no_difference("Route.count") do
      post admin_routes_url, params: { route: { name: "", zone_id: zones(:one).id } }
    end

    assert_response :unprocessable_entity
    assert_select "h2", text: "Route points", count: 0
    assert_select ".site-form-errors", text: /Name can't be blank/
  end

  test "edit route links back to the route" do
    route = routes(:one)

    get edit_admin_route_url(route)

    assert_response :success
    assert_select "a[href='#{admin_route_path(route)}']", text: "Back to route"
  end

  test "updates a route name and zone" do
    route = routes(:unzoned)

    patch admin_route_url(route), params: { route: { name: "Renamed Route", zone_id: zones(:two).id } }

    assert_redirected_to edit_admin_route_path(route)
    route.reload
    assert_equal "Renamed Route", route.name
    assert_equal zones(:two), route.zone
  end

  test "should show route without boundary points" do
    route = routes(:unzoned)

    get admin_route_url(route)

    assert_response :success
    assert_select "h2", text: "Route map", count: 0
    assert_select "p", text: "No route boundary or pickup locations with coordinates are available for this route."
    assert_select "button#route-points-toggle", count: 0
    assert_select ".admin-table-flow", count: 0
    assert_select "p", text: "No points defined for this route."
  end

  test "route points stay in one column when a route has a single point" do
    route = routes(:unzoned)
    route.points.create!(latitude: 47.6, longitude: -122.5, order: 1)

    get admin_route_url(route)

    assert_response :success
    assert_select ".admin-table-flow--split", count: 0
    assert_select ".admin-table-flow__continued", count: 0
    assert_select ".admin-table-flow tbody tr", count: 1
    assert_select ".admin-table-flow thead th", text: "Order", count: 1
  end
end

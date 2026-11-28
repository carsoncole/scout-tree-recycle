require "test_helper"

class Admin::PointsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in users(:admin)
  end

  test "edit point links back to the route" do
    route = routes(:one)
    point = points(:three)

    get edit_admin_route_point_url(route, point)

    assert_response :success
    assert_select "title", text: "Edit Point: #{route.name}"
    assert_select "h1", text: "Edit Point: #{route.name}"
    assert_select "a[href='#{admin_route_path(route)}']", text: "Back to route"
    assert_select ".admin-form button", text: "Delete Point", count: 0
    assert_select "form[action='#{admin_route_point_path(route, point)}'][data-turbo-confirm='Are you sure you want to delete this point?'] button", text: "Delete Point"
  end

  test "destroy removes the point and returns to the route editor" do
    route = routes(:one)
    point = points(:four)

    assert_difference -> { Point.count }, -1 do
      delete admin_route_point_url(route, point)
    end

    assert_redirected_to edit_admin_route_path(route)
    assert_equal "Point was successfully removed.", flash[:notice]
    assert_nil Point.find_by(id: point.id)
  end
end

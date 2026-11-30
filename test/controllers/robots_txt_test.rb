require "test_helper"

class RobotsTxtTest < ActionDispatch::IntegrationTest
  test "serves a valid robots.txt as text/plain with HTTP 200" do
    get "/robots.txt"

    assert_response :success
    assert_equal 200, response.status
    assert_equal "text/plain", response.media_type
    assert_includes response.body, "User-agent: *"
  end

  test "includes Allow and Disallow rules" do
    get "/robots.txt"

    assert_match(/^Allow: \/$/, response.body)
    assert_match(/^Disallow: \/\S+$/, response.body)
  end

  test "references the sitemap" do
    get "/robots.txt"

    assert_includes response.body, "Sitemap: https://treerecycle.net/sitemap.xml"
  end

  test "is served even in maintenance mode" do
    Setting.instance.update!(is_maintenance_mode: true)

    get "/robots.txt"

    assert_response :success
    assert_equal "text/plain", response.media_type
  end
end

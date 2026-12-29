class Admin::PickupsController < Admin::BaseController
  def index
    @pending_overview = PendingPickupOverview.new
  end

  # Roster of every zone: its leader, routes, and the drivers covering those
  # routes. Unzoned routes are included so a route is not left off the page.
  def zones
    @zones = Zone.ordered.includes(:zone_leader, routes: { drivers: :zone_leader_zone })
    @unzoned_routes = Route.unzoned.ordered.includes(drivers: :zone_leader_zone)
  end

  # Standalone operational map: every pickup-overview reservation, all route
  # areas grouped by zone, and every location. The table view remains on index.
  def map
    pickup_map = PickupMap.new
    @reservations = pickup_map.plotted_reservations
    @status_totals = pickup_map.status_totals
    @missing_coordinates_count = pickup_map.coordinate_less_counts.values.sum

    @routes = Route.includes(:zone, :points).ordered.to_a
    @locations = Location.ordered.to_a
  end

  # Backup pickup report for drivers covering pending pickups only. Rendered
  # as HTML for preview and as a PDF (via headless Chrome) for printing and
  # handing out per route.
  def report
    @pickups_by_route = Reservation.pending_pickups_by_route

    respond_to do |format|
      format.html
      format.pdf do
        pdf = FerrumPdf.render_pdf(
          html: render_to_string(formats: [ :html ]),
          display_url: request.original_url
        ) do |_browser, page|
          wait_for_report_maps(page)
        end

        send_data pdf, type: :pdf, disposition: :inline,
                  filename: "pending_pickups_report_#{Date.current.strftime("%Y-%m-%d")}.pdf"
      end
    end
  end

  private

  # Headless Chrome can print before Leaflet has requested and painted the
  # basemap tiles, leaving blank squares where street names should be. Wait for
  # every report map to finish loading its tiles (and for the controller's
  # delayed resize callbacks) before Chrome prints the PDF.
  def wait_for_report_maps(page)
    page.evaluate(<<~JS, timeout: 20)
      await (async () => {
        const maps = Array.from(document.querySelectorAll("[data-controller='map']"))
        if (maps.length === 0) return

        const tilesReady = () => maps.every((map) => {
          if (map.dataset.mapReady !== "true") return false
          const tiles = Array.from(map.querySelectorAll("img.leaflet-tile"))
          return tiles.length > 0 && tiles.every((tile) => tile.complete)
        })

        const waitUntil = async (condition, timeout) => {
          const deadline = Date.now() + timeout
          while (!condition() && Date.now() < deadline) {
            await new Promise((resolve) => setTimeout(resolve, 100))
          }
          return condition()
        }

        await waitUntil(tilesReady, 10000)
        await new Promise((resolve) => setTimeout(resolve, 800))
        await waitUntil(tilesReady, 5000)
      })()
    JS
  end
end

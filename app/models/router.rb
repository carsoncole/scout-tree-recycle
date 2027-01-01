class Router
    def initialize(obj)
      @obj = obj
    end

    def location
      @obj
    end

    def route!
      return if location.is_manually_routed?
      return unless location.geocoded?
      location.update_columns(was_automatically_routed: true)
      Route.ordered.each do |z|
        if z.polygon? && z.contains?(location.latitude, location.longitude)
          assign_route!(z.id)
          break
        end
      end
      location.route
    end

    # update_columns skips the belongs_to counter cache. Adjust the old and
    # new route counts here so Routes keeps a real reservation total.
    def assign_route!(route_id)
      previous_route_id = location.route_id
      location.transaction do
        location.update_columns(route_id: route_id, status: "pending_pickup")
        next if previous_route_id == route_id

        Route.decrement_counter(:reservations_count, previous_route_id) if previous_route_id.present?
        Route.increment_counter(:reservations_count, route_id)
      end

      # The reservation was not pending before this assignment, so only the
      # destination route gains a stop. update_columns skips the reservation
      # callback that would otherwise broadcast the same change.
      PendingPickupOverview.broadcast_update(deltas: { route_id => 1 })
    end
    private :assign_route!
end

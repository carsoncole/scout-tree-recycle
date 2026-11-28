module Geocodable
  extend ActiveSupport::Concern

  included do
    geocoded_by :address

    # Geocoding and routing run in RouteReservationJob/RouteReservationsJob,
    # not in callbacks.

    def address
      parts = [ street, city, state ]
      parts << zip if respond_to?(:zip)
      parts << country
      parts.compact_blank.join(", ")
    end

    def short_address
      [ street, city, state ].compact.join(", ")
    end

    def coordinates
      [ latitude, longitude ] if geocoded?
    end

    def preferred_geocode_result(results)
      Array(results).compact.select { |result| result.coordinates.present? }.max_by do |result|
        [
          result.respond_to?(:match_score) ? result.match_score.to_f : 0,
          geocode_address_number(result).present? ? 1 : 0
        ]
      end
    end

    # Legacy Amazon Location results keep the address number on the wrapped
    # place; Places v2 results expose it directly.
    def geocode_address_number(result)
      return result.address_number if result.respond_to?(:address_number)

      place = result.instance_variable_get(:@place)
      place.address_number if place.respond_to?(:address_number)
    end

    # Reservations override this to keep Places v2 matches inside the
    # configured pickup city/state/country. Routes and legacy results keep
    # their existing behavior.
    def geocode_result_in_pickup_area?(_result)
      true
    end

    def full_geocode!
      @geocode_failure_message = nil
      return fail_geocode("This address is manually geocoded.", logged: true) if self.class == Reservation && is_manually_geocoded?

      setting = Setting.instance
      unless setting&.prepare_location_search!
        return fail_geocode("Location services are not configured.")
      end

      update_columns(was_automatically_geocoded: true)

      # Amazon Location Service can return a street-level match and a second
      # match with the house number. Prefer the higher score and, when scores
      # are equal, the more precise match.
      results =
        if setting.places_v2?
          LocationSearch.new(setting).geocode(address)
        else
          Geocoder.search(address, setting.location_search_options)
        end

      in_area_results = Array(results).select { |result| geocode_result_in_pickup_area?(result) }
      if in_area_results.empty? && Array(results).any?
        return fail_geocode("Amazon Location Service did not return an address inside the configured pickup area.")
      end

      result = preferred_geocode_result(in_area_results)
      return fail_geocode("Amazon Location Service did not return coordinates for this address.") unless result&.coordinates

      self.latitude, self.longitude = result.coordinates
      update_columns(geocode_success_attributes(result))

      geocoded?
    rescue LocationSearch::Error, Aws::LocationService::Errors::ServiceError, ArgumentError => error
      log_location_service_error(error)
      fail_geocode("Geocoding failed: #{error.message}", logged: true)
    end
  end

  attr_reader :geocode_failure_message

  private

  # A later in-area geocode replaces a submit-time miss. Places v2 also
  # stores the match details shown on the reservation.
  def geocode_success_attributes(result)
    attributes = { latitude: latitude, longitude: longitude }
    return attributes unless is_a?(Reservation)

    attributes[:address_match_status] = "verified"
    attributes[:address_verified_at] = Time.current
    attributes[:submitted_address] = address
    return attributes unless result.is_a?(LocationSearch::Result)

    attributes.merge(
      address_match_score: result.match_score,
      geo_place_id: result.place_id,
      formatted_address: result.label
    )
  end

  def fail_geocode(message, logged: false)
    @geocode_failure_message = message
    log_geocode_failure(message) unless logged
    false
  end

  def log_geocode_failure(message)
    Rails.logger.warn(message)
    attributes = {
      log_type: "error",
      severity: "error",
      handled: true,
      error_type: "Geocoding",
      message: message,
      context: {
        address: address,
        provider: Setting.instance&.location_provider,
        region: Setting.instance&.aws_region,
        index_name: Setting.instance&.aws_location_index_name
      }.compact
    }
    attributes[:reservation_id] = id if is_a?(Reservation) && persisted?
    Log.create(attributes)
  rescue StandardError => logging_error
    Rails.logger.error("Geocoding failure could not be logged: #{logging_error.class}: #{logging_error.message}")
  end

  # Amazon's error response is the useful part of a failed geocode. Store it
  # on an Error log so an admin can see the status, request id, and body
  # without reading the server log. A logging failure must not change the
  # geocode result.
  def log_location_service_error(error)
    return log_places_v2_error(error) if error.is_a?(LocationSearch::Error)

    log_legacy_location_error(error)
  end

  def log_legacy_location_error(error)
    Rails.logger.warn("Location service geocoding failed: #{error.class}: #{error.message}")

    response = error.context.http_response if error.respond_to?(:context) && error.context.respond_to?(:http_response)
    headers = response&.headers
    attributes = {
      log_type: "error",
      severity: "error",
      handled: true,
      error_type: error.class.name,
      message: location_error_message(error, response),
      backtrace: Array(error.backtrace).join("\n").presence,
      context: {
        address: address,
        provider: Setting.instance&.location_provider,
        code: (error.code if error.respond_to?(:code)),
        status: response&.status_code,
        request_id: headers&.[]("x-amzn-requestid"),
        error_type: headers&.[]("x-amzn-errortype"),
        response_body: location_response_body(response),
        region: Setting.instance&.aws_region,
        index_name: Setting.instance&.aws_location_index_name
      }.compact
    }
    attributes[:reservation_id] = id if is_a?(Reservation) && persisted?

    Log.create(attributes)
  rescue StandardError => logging_error
    Rails.logger.error("Location service error could not be logged: #{logging_error.class}: #{logging_error.message}")
  end

  def log_places_v2_error(error)
    Rails.logger.warn("Places v2 geocoding failed: #{error.class}: #{error.message}")

    attributes = {
      log_type: "error",
      severity: "error",
      handled: true,
      error_type: error.class.name,
      message: error.message.to_s.truncate(5_000),
      backtrace: Array(error.backtrace).join("\n").presence,
      context: {
        address: address,
        provider: Setting.instance&.location_provider,
        status: error.status,
        code: error.code,
        request_id: error.request_id,
        response_body: error.body.to_s.truncate(5_000).presence,
        region: Setting.instance&.aws_region
      }.compact
    }
    attributes[:reservation_id] = id if is_a?(Reservation) && persisted?

    Log.create(attributes)
  rescue StandardError => logging_error
    Rails.logger.error("Places v2 error could not be logged: #{logging_error.class}: #{logging_error.message}")
  end

  def location_error_message(error, response)
    parts = [ error.message.to_s.strip ]
    body = location_response_body(response)
    parts << body if body.present? && parts.none? { |part| part.include?(body) }
    parts.compact_blank.join("\n")
  end

  def location_response_body(response)
    body = response&.body_contents
    return if body.blank?

    body.to_s.truncate(5_000)
  rescue StandardError
    nil
  end
end

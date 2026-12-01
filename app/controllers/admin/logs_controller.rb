class Admin::LogsController < Admin::BaseController
  def index
    @selected_log_type = params[:type].presence
    @reservation = Reservation.find(params[:reservation_id]) if params[:reservation_id].present?

    scope = Log.recent_first.for_reservation(@reservation&.id)
    scope = scope.of_type(@selected_log_type) if Log::TYPES.include?(@selected_log_type)

    @pagy, @logs = pagy(scope)
    @email_configured = Setting.instance&.email_configured?
    Log.where(is_viewed: false).update_all(is_viewed: true)
  end

  def show
    @log = Log.find(params[:id])
  end

  def destroy
    log = Log.find(params[:id])
    log.destroy
    redirect_to admin_logs_path, notice: "Log has been deleted successfully."
  end

  def destroy_selected
    ids = Array(params[:log_ids]).flatten

    if ids.all? { |id| id.to_s.strip.empty? }
      redirect_to admin_logs_path, alert: "Select at least one log to delete."
      return
    end

    deleted_count = Log.destroy_selected(ids)
    notice = if deleted_count == 1
      "1 log has been deleted successfully."
    else
      "#{deleted_count} logs have been deleted successfully."
    end

    redirect_to admin_logs_path, notice: notice
  end

  def destroy_all
    if params[:confirmation].to_s.strip.casecmp?("DELETE")
      Log.delete_all
      redirect_to admin_logs_path, notice: "All logs have been deleted successfully."
    else
      redirect_to admin_logs_path, alert: "Type DELETE to confirm deletion of all logs."
    end
  end
end

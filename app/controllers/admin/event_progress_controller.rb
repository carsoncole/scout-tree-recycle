class Admin::EventProgressController < Admin::BaseController
  def show
    @setting = Setting.instance
    @progress = EventProgress.new(@setting)
  end
end

class ResolutionDashboardJob < ApplicationJob
  def perform(listener_id, key)
    listener = User.find_by(id: listener_id)
    return unless listener&.login_enabled?

    RecordingResolution::Dashboard.new(listener).refresh!(key)
  end
end

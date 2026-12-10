class ResolutionDashboardJob < ApplicationJob
  queue_as :resolution_dashboard

  def perform(listener_id, key, enqueued_at = nil)
    listener = User.find_by(id: listener_id)
    return unless listener&.login_enabled?

    delay = ((Time.current - Time.iso8601(enqueued_at)) * 1000).round if enqueued_at
    ActiveSupport::Notifications.instrument("refresh.resolution_dashboard", queue_ms: delay) do
      RecordingResolution::Dashboard.new(listener).refresh!(key)
    end
  end
end

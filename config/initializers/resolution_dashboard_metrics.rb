ActiveSupport::Notifications.subscribe(/\A(?:refresh|project)\.resolution_dashboard\z/) do |*args|
  event = ActiveSupport::Notifications::Event.new(*args)
  Rails.logger.info({ event: event.name, duration_ms: event.duration.round(1),
    **event.payload.slice(:phase, :queue_ms) }.to_json)
end

require "active_support"
require "active_support/notifications"
require "json"

# Disposable runner only. Retain aggregate durations, never SQL or parameters.
ActiveSupport::Notifications.monotonic_subscribe("sql.active_record") do |_, started, finished, _, event|
  next if event[:name] == "SCHEMA"

  timings = (Thread.current[:muzeum_sql_timings] ||= { queries: 0, transaction_ms: 0 })
  timings[:queries] += 1
  case event[:sql]
  when /\ABEGIN\b/ then timings[:began_at] ||= started
  when /\A(?:COMMIT|ROLLBACK)\b/
    if (began_at = timings.delete(:began_at))
      timings[:transaction_ms] += (finished - began_at) * 1000
    end
  end
end

ActiveSupport::Notifications.monotonic_subscribe("process_action.action_controller") do |_, started, finished, _, event|
  timings = Thread.current[:muzeum_sql_timings] || {}
  Thread.current[:muzeum_sql_timings] = nil
  route = event[:path].to_s.split("?").first
  next unless route&.match?(%r{\A/(?:artists/\d+|releases/\d+|recordings/\d+|resolution/29\d{4}(?:/decide)?)?\z})

  path = File.join(ENV.fetch("MUZEUM_BROWSER_WORK"), "server-performance.jsonl")
  row = timings.except(:began_at).merge(route:, method: event[:method], status: event[:status], server_ms: (finished - started) * 1000)
  File.open(path, "a", 0o600) { |file| file.puts(row.to_json) }
end

module RecordingResolution
  class Dashboard
    VERSION = 1
    FRESH_FOR = 5.minutes
    KEEP_FOR = 7.days
    QUEUE_LEASE = 2.minutes

    attr_reader :refreshing

    def initialize(listener)
      @listener = listener
    end

    def read
      key = cache_key
      snapshot = retained(key)
      @refreshing = stale?(snapshot)
      if refreshing && Rails.cache.write("#{key}/queued", true, unless_exist: true, expires_in: QUEUE_LEASE)
        # Coalesce closely spaced decisions without delaying a cold projection.
        due = Time.iso8601(snapshot.fetch("captured_at")) + 5.seconds if snapshot
        job = due && due.future? ? ResolutionDashboardJob.set(wait_until: due) : ResolutionDashboardJob
        job.perform_later(@listener.id, key, Time.current.iso8601(6))
      end
      return snapshot unless refreshing && snapshot

      hide_resolved(snapshot, key)
    rescue ActiveJob::EnqueueError, SolidQueue::Job::EnqueueError
      Rails.cache.delete("#{key}/queued")
      snapshot && hide_resolved(snapshot, key)
    end

    def refresh!(expected_key = cache_key)
      return unless cache_key == expected_key

      marker = generation
      snapshot = ApplicationRecord.with_connection do |connection|
        isolation = :repeatable_read unless connection.transaction_open?
        connection.transaction(isolation:) do
          connection.execute("SET LOCAL statement_timeout = '20s'")
          DashboardProjection.new(@listener).build
        end
      end
      if cache_key == expected_key && generation == marker
        Rails.cache.write(expected_key, snapshot.merge("generation" => marker), expires_in: KEEP_FOR)
      end
      snapshot
    ensure
      Rails.cache.delete("#{expected_key}/queued")
    end

    # The completed decision establishes at least one resolved Play on this surface.
    # Suppress matching recommendations from the retained snapshot while it refreshes.
    def retire_suggestion(observation)
      key = cache_key
      snapshot = retained(key)
      return unless snapshot

      ids = snapshot.fetch("recommendations").pluck("observation_id")
      return if ids.empty?

      matching = Workspace.new(@listener).matching(observation).where(id: ids).pluck(:id)
      markers = matching.index_with { true }.transform_keys { |id| suppression_key(key, snapshot, id) }
      Rails.cache.write_multi(markers, expires_in: 15.minutes) if markers.any?
    end

    def self.invalidate(listener_id)
      Rails.cache.write(generation_key(listener_id), SecureRandom.hex(12), expires_in: KEEP_FOR + 1.day)
    end

    def self.generation_key(listener_id)
      "resolution-dashboard/#{VERSION}/#{listener_id}/generation"
    end

    private

    def stale?(snapshot)
      !snapshot || snapshot["generation"] != generation || Time.iso8601(snapshot.fetch("captured_at")) <= FRESH_FOR.ago
    end

    def generation
      Rails.cache.read(self.class.generation_key(@listener.id)) || "initial"
    end

    def retained(key)
      Rails.cache.read(key) || legacy_snapshot(key)
    end

    def legacy_snapshot(key)
      base = key.delete_suffix("/retained")
      marker = generation
      snapshot = Rails.cache.read("#{base}/#{marker}")
      return snapshot.merge("generation" => marker) if snapshot
      return if marker == "initial"

      Rails.cache.read("#{base}/initial")&.merge("generation" => "initial")
    end

    def hide_resolved(snapshot, key)
      suggestions = snapshot.fetch("recommendations")
      markers = suggestions.map { |row| suppression_key(key, snapshot, row.fetch("observation_id")) }
      suppressed = Rails.cache.read_multi(*markers)
      return snapshot if suppressed.empty?

      snapshot.merge("recommendations" => suggestions.reject do |row|
        suppressed.key?(suppression_key(key, snapshot, row.fetch("observation_id")))
      end)
    end

    def suppression_key(key, snapshot, id)
      "#{key}/#{snapshot.fetch('captured_at')}/resolved/#{id}"
    end

    def cache_key
      grants = @listener.user_lastfm_accounts.active.order(:id).pluck(:id, :lastfm_account_id).to_json
      "resolution-dashboard/#{VERSION}/#{@listener.id}/#{Digest::SHA256.hexdigest(grants)}/retained"
    end
  end
end

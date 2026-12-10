module RecordingResolution
  class Dashboard
    VERSION = 1
    FRESH_FOR = 5.minutes
    KEEP_FOR = 1.day

    def initialize(listener)
      @listener = listener
    end

    def read
      key = cache_key
      snapshot = Rails.cache.read(key)
      if snapshot.nil? || Time.iso8601(snapshot.fetch("captured_at")) <= FRESH_FOR.ago
        if Rails.cache.write("#{key}/queued", true, unless_exist: true, expires_in: 2.minutes)
          ResolutionDashboardJob.perform_later(@listener.id, key)
        end
      end
      snapshot
    rescue ActiveJob::EnqueueError, SolidQueue::Job::EnqueueError
      snapshot
    end

    def refresh!(expected_key = cache_key)
      return unless cache_key == expected_key

      snapshot = ApplicationRecord.with_connection do |connection|
        isolation = :repeatable_read unless connection.transaction_open?
        connection.transaction(isolation:) do
          connection.execute("SET LOCAL statement_timeout = '20s'")
          DashboardProjection.new(@listener).build
        end
      end
      Rails.cache.write(expected_key, snapshot, expires_in: KEEP_FOR) if cache_key == expected_key
      Rails.cache.delete("#{expected_key}/queued")
      snapshot
    end

    def self.invalidate(listener_id)
      Rails.cache.write(generation_key(listener_id), SecureRandom.hex(12), expires_in: KEEP_FOR)
    end

    def self.generation_key(listener_id)
      "resolution-dashboard/#{VERSION}/#{listener_id}/generation"
    end

    private

    def cache_key
      grants = @listener.user_lastfm_accounts.active.order(:id).pluck(:id, :lastfm_account_id).to_json
      generation = Rails.cache.read(self.class.generation_key(@listener.id))
      "resolution-dashboard/#{VERSION}/#{@listener.id}/#{Digest::SHA256.hexdigest(grants)}/#{generation || 'initial'}"
    end
  end
end

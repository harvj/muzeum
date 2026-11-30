require "http"
require "time"

module RecordingResolution
  class ProviderSession
    USER_AGENT = "Muzeum/1.3 (https://muzeum.fm)"
    LEASE = 2.minutes
    MAX_CACHE_ROWS = 1_000
    MAX_WIKIMEDIA_CACHE_ROWS = 200
    LIMITS = { musicbrainz: 300, discogs: 150 }.freeze
    WIKIMEDIA = %i[wikidata commons wikipedia].freeze
    SPACING = { musicbrainz: 1.1.seconds, discogs: 3.seconds, wikidata: 1.second, wikipedia: 1.second, commons: 1.second }.freeze
    ORIGINS = { musicbrainz: "https://musicbrainz.org", discogs: "https://api.discogs.com",
      wikidata: "https://www.wikidata.org", wikipedia: "https://en.wikipedia.org", commons: "https://commons.wikimedia.org" }.freeze

    attr_reader :provenance, :current_request, :diagnostics
    attr_writer :phase

    def initialize(work, token, fixture: nil, catalog: false)
      @work, @token, @fixture = work, token, fixture
      @catalog = catalog
      @pilot = Pilot.find(work.pilot_id) unless catalog
      @provenance = []
      @diagnostics = {}
      @phase = "discovery"
      @http = HTTP.timeout(connect: 5, read: 10, write: 5)
    end

    def get(provider, path, params: {}, headers: {}, projection: nil, &project)
      if provider == :discogs && live?
        raise ProviderError.new("Discogs API has been retired", terminal: true)
      end
      query = canonical_query(params)
      @current_request = { "provider" => provider.to_s, "endpoint" => path, "parameters" => query }
      # The public search projection is context-free. Catalog release lookups use a shared, versioned projection.
      scope = if @catalog && WIKIMEDIA.include?(provider)
        [ "catalog-wikimedia-v1", projection ]
      elsif @catalog && provider == :musicbrainz && path == "/ws/2/recording"
        "catalog-recording-search-v1"
      elsif @catalog && provider == :musicbrainz && path.start_with?("/ws/2/release/") && query["inc"] == "recordings+artist-credits+release-groups+url-rels"
        "catalog-release-tracklist-v1"
      elsif @catalog && provider == :musicbrainz && (path == "/ws/2/release" && (query.key?("recording") || query.key?("release-group")) ||
          path.start_with?("/ws/2/recording/") || path.start_with?("/ws/2/release/") && query["inc"].to_s.include?("genres+tags"))
        "catalog-publication-evidence-v1"
      else
        @catalog ? (provider == :musicbrainz ? "catalog-public-musicbrainz-v1" : [ "catalog-v1", @work.id ]) : [ "v1", @pilot.id ]
      end
      key = Digest::SHA256.hexdigest([ scope, provider, path, query.sort ].to_json)
      cached = cached_response(provider, path, query, key)
      return cached if cached

      if @catalog && provider == :musicbrainz
        with_request_lock(key) do
          cached_response(provider, path, query, key) || fetch_and_cache(provider, path, params, query, headers, key, project)
        end
      else
        fetch_and_cache(provider, path, params, query, headers, key, project)
      end
    rescue ProviderError => error
      increment_diagnostic(error.deferred ? "deferred" : "errors")
      increment_diagnostic("http_#{error.http_status}") if error.http_status
      raise
    rescue HTTP::Error, JSON::ParserError, URI::InvalidURIError
      increment_diagnostic("errors")
      raise ProviderError, "#{provider} response unavailable"
    rescue KeyError, TypeError, NoMethodError, ArgumentError
      increment_diagnostic("errors")
      raise ProviderError, "#{provider} response contract mismatch"
    end

    def self.assert_lease!(work, token, state: "leased")
      return if work.state == state && work.lease_token == token && work.lease_until.future?

      raise ActiveRecord::StaleObjectError.new(work, "resolve")
    end

    private

    def increment_diagnostic(key, amount = 1)
      phase = (@diagnostics[@phase] ||= {})
      phase[key] = phase.fetch(key, 0) + amount
    end

    def cached_response(provider, path, query, key)
      cached = RequestCache.find_by(request_key: key, expires_at: Time.current..)
      return unless cached

      increment_diagnostic("reused")
      record_progress(key, cached.document)
      remember(provider, path, query, cached.document)
    end

    # The advisory lock is held by a checked-out connection, outside any SQL
    # transaction, and never blocks another investigation's worker.
    def with_request_lock(key)
      id = [ key.first(16) ].pack("H*").unpack1("q>")
      RequestCache.with_connection do |connection|
        unless connection.select_value(RequestCache.sanitize_sql_array([ "SELECT pg_try_advisory_lock(?)", id ]))
          raise ProviderError.new("MusicBrainz request already in progress", deferred: true,
            retry_at: (1.25 + rand * 0.75).seconds.from_now)
        end

        begin
          yield
        ensure
          connection.select_value(RequestCache.sanitize_sql_array([ "SELECT pg_advisory_unlock(?)", id ]))
        end
      end
    end

    def fetch_and_cache(provider, path, params, query, headers, key, project)
      reserve!(provider)
      increment_diagnostic("made")
      status, response_headers, body = fetch_with_diagnostics(provider, path, live? ? query : params, headers)
      document = interpret(provider, status, response_headers, body, project)
      document["retrieved_at"] = Time.current.iso8601(6)
      document["cache_family"] = "wikimedia" if WIKIMEDIA.include?(provider)
      retain = WIKIMEDIA.include?(provider) ? 7.days : (provider == :discogs ? 30.minutes : (status == 404 ? 15.minutes : 1.day))
      progress = @work.with_lock do
        self.class.assert_lease!(@work, @token, state: @catalog ? "refreshing" : "leased")
        RequestCache.where(expires_at: ...Time.current).delete_all
        RequestCache.upsert({ request_key: key, expires_at: retain.from_now, document: }, unique_by: :request_key)
        family = if WIKIMEDIA.include?(provider)
          RequestCache.where("document->>'cache_family' = 'wikimedia'")
        else
          RequestCache.where("document->>'cache_family' IS NULL")
        end
        capacity = WIKIMEDIA.include?(provider) ? MAX_WIKIMEDIA_CACHE_ROWS : MAX_CACHE_ROWS
        RequestCache.where(request_key: family.order(expires_at: :desc, request_key: :desc).offset(capacity).select(:request_key)).delete_all
        check_result(key, document)
      end
      broadcast_progress(progress) if progress
      remember(provider, path, query, document)
    end

    def record_progress(key, document)
      return unless @catalog && @work.kind == Investigation::KIND && document.key?("data")
      return if Array(@work.context["checked_provider_results"]).include?(key)

      count = @work.with_lock do
        self.class.assert_lease!(@work, @token, state: "refreshing")
        check_result(key, document)
      end
      broadcast_progress(count) if count
    end

    def check_result(key, document)
      return unless @catalog && @work.kind == Investigation::KIND && document.key?("data")

      checked = Array(@work.context["checked_provider_results"])
      return if checked.include?(key)

      @work.update!(context: @work.context.merge("checked_provider_results" => checked + [ key ]))
      checked.size + 1
    end

    def broadcast_progress(count)
      Turbo::StreamsChannel.broadcast_replace_to(@work, target: ActionView::RecordIdentifier.dom_id(@work, :research_progress),
        partial: "resolution_workspace/investigation_counter", locals: { work: @work, count: })
    rescue StandardError => error
      Rails.logger.warn("Investigation progress broadcast failed for #{@work.id}: #{error.class}")
    end

    def canonical_query(params)
      params.each_with_object({}) do |(key, value), query|
        name = key.to_s
        if query.key?(name) && !query.fetch(name).eql?(value)
          raise ProviderError.new("Conflicting query parameter: #{name}", terminal: true)
        end

        query[name] = value
      end
    end

    def remember(provider, path, params, document)
      @provenance << { "provider" => provider, "endpoint" => path, "parameters" => params,
        "retrieved_at" => document["retrieved_at"],
        "projection_digest" => Digest::SHA256.hexdigest(document.except("retrieved_at", "cache_family").to_json) }
      document.except("retrieved_at", "cache_family")
    end

    def reserve!(provider)
      return reserve_catalog!(provider) if @catalog

      Work.transaction do
        @pilot.lock!
        @work.lock!
        self.class.assert_lease!(@work, @token)
        counter = "#{provider}_requests"
        raise ProviderError.new("#{provider} pilot request limit reached", terminal: true) if @pilot[counter] >= LIMITS.fetch(provider)

        reserve_provider!(provider) if live?
        @pilot.increment!(counter)
        @work.update!(lease_until: LEASE.from_now)
      end
    end

    def reserve_catalog!(provider)
      reserve_catalog_slot!(provider)
    rescue ProviderError => error
      # Keep the investigation in one worker execution during ordinary request
      # spacing. Longer cooldowns and a second contention use the queue.
      delay = error.retry_at && error.retry_at - Time.current
      raise unless @work.kind.in?([ Investigation::KIND, CanonicalCatalog::ReleaseHistory::KIND ]) && error.deferred &&
        delay&.positive? && delay <= SPACING.fetch(provider) && Time.current + delay < @work.lease_until

      increment_diagnostic("wait_ms", (delay * 1000).round)
      sleep(delay)
      reserve_catalog_slot!(provider)
    end

    def reserve_catalog_slot!(provider)
      @work.with_lock do
        self.class.assert_lease!(@work, @token, state: "refreshing")
        if @work.request_count >= 32
          raise ProviderError::BudgetExhausted.new("Catalog import request limit reached", terminal: true)
        end

        reserve_provider!(provider)
        @work.update!(request_count: @work.request_count + 1, lease_until: LEASE.from_now)
      end
    end

    def reserve_provider!(provider)
      budget = ProviderBudget.create_or_find_by!(provider:) { |row| row.available_at = Time.current }
      budget.lock!
      if budget.available_at.future?
        raise ProviderError.new("#{provider} request deferred", deferred: true, retry_at: budget.available_at)
      end

      budget.update!(available_at: SPACING.fetch(provider).from_now)
    end

    def live?
      @catalog || @pilot.live
    end

    def fetch(provider, path, params, headers)
      if live?
        url = "#{ORIGINS.fetch(provider)}#{path}"
        response = @http.headers({ "User-Agent" => USER_AGENT, "Accept" => "application/json" }.merge(headers))
          .get(url, params:)
        [ response.code, response.headers, WIKIMEDIA.include?(provider) ? bounded_wikimedia_body(response) : response.to_s ]
      else
        raise ProviderError.new("Fixture transport unavailable", terminal: true) unless @fixture

        @fixture.call(provider, path, params)
      end
    end

    def fetch_with_diagnostics(provider, path, params, headers)
      return fetch(provider, path, params, headers) unless @catalog && provider == :musicbrainz

      started_at = Time.current
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      status, response_headers, body = fetch(provider, path, params, headers)
      [ status, response_headers, body ]
    ensure
      if started
        endpoint = path.sub(%r{/[0-9a-f-]{36}\z}, "/:mbid")
        operation = params["query"] ? "search" : (endpoint.end_with?("/:mbid") ? "lookup" : "browse")
        elapsed = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round
        retry_after = retry_time(response_headers&.[]("Retry-After"))
        outcome = status || "transport_error"
        increment_diagnostic("#{endpoint} #{operation} #{outcome}")
        increment_diagnostic("response_ms", elapsed)
        Rails.logger.info({ event: "musicbrainz_request", endpoint:, operation:, outcome:, phase: @phase,
          started_at: started_at.iso8601(6), elapsed_ms: elapsed, retry_after: retry_after&.iso8601(6) }.compact.to_json)
      end
    end

    def bounded_wikimedia_body(response)
      body = +""
      response.body.each do |chunk|
        if body.bytesize + chunk.bytesize > 4.megabytes
          response.body.connection.close
          raise ProviderError.new("Wikimedia response exceeds the enrichment limit", terminal: true)
        end

        body << chunk
      end
      body
    end

    def interpret(provider, status, headers, body, project)
      if [ 429, 503 ].include?(status)
        due = retry_time(headers["Retry-After"]) || 1.minute.from_now
        impose_cooldown(provider, due)
        reason = status == 429 ? "rate limited" : "unavailable"
        raise ProviderError.new("#{provider} #{reason} (#{status})", retry_at: due, http_status: status)
      end

      if provider == :discogs && status.between?(500, 599)
        due = retry_time(headers["Retry-After"])
        impose_cooldown(provider, due) if due
        raise ProviderError.new("#{provider} returned #{status}", retry_at: due, http_status: status)
      end

      if provider == :musicbrainz && [ 301, 302, 307, 308 ].include?(status)
        target = URI.join(ORIGINS.fetch(provider), headers["Location"].to_s)
        if target.scheme == "https" && target.host == "musicbrainz.org" &&
            target.path.match?(%r{\A/ws/2/recording/[0-9a-f-]{36}\z})
          return { "redirect" => target.path.split("/").last }
        end
        raise ProviderError.new("MusicBrainz returned an invalid redirect", terminal: true)
      end

      unless [ 200, 404 ].include?(status)
        raise ProviderError.new("#{provider} returned #{status}", terminal: status.between?(400, 499))
      end

      if provider == :discogs && headers["X-Discogs-Ratelimit-Remaining"] == "0"
        impose_cooldown(provider, 1.minute.from_now)
      end
      return { "status" => 404 } if status == 404

      data = JSON.parse(body)
      raise TypeError unless data.is_a?(Hash)

      if WIKIMEDIA.include?(provider) && data["error"]
        if data.dig("error", "code") == "maxlag"
          due = retry_time(headers["Retry-After"]) || 1.minute.from_now
          impose_cooldown(provider, due)
          raise ProviderError.new("#{provider} reports replication lag", retry_at: due)
        end
        raise ProviderError.new("#{provider} API rejected the request", terminal: true)
      end

      { "data" => project ? project.call(data) : data }
    end

    def retry_time(value)
      return if value.blank?
      return value.to_i.seconds.from_now if value.match?(/\A[0-9]+\z/)

      [ Time.httpdate(value), Time.current ].max
    rescue ArgumentError, RangeError
      nil
    end

    def impose_cooldown(provider, due)
      return unless live?

      ProviderBudget.where(provider:).where(available_at: ...due).update_all(available_at: due)
    end
  end
end

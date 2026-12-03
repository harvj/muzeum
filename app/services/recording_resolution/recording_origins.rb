module RecordingResolution
  # Publication evidence is keyed by recording identity. The observed album and
  # the edition that contributed recording-match evidence are never inputs.
  class RecordingOrigins
    # Bump when publication qualification or origin derivation changes.
    CONCLUSION_VERSION = 4
    EditionConflict = Class.new(CanonicalCatalog::Store::Unverified)
    DERIVATION = { "publication" => CONCLUSION_VERSION, "discovery" => Evaluator::DISCOVERY_VERSION }.freeze
    BROWSE_PAGE = 25
    OPTIONAL_EDITIONS_PER_GROUP = 5
    GROUPS_PER_RECORDING = 4

    def initialize(musicbrainz, session)
      @musicbrainz = musicbrainz
      @session = session
    end

    def self.current?(history)
      history["derivation"] == DERIVATION
    end

    def from_retained(recording_id, history, editions)
      return unless history.dig("verified_recording", "id") == recording_id

      groups = verified_original_groups(recording_id, editions)
      return if groups.empty?

      result = history.slice("checked_at", "appearances", "verified_recording", "appearance_browse_incomplete",
        "pending", "pending_groups", "optional_error", "group_errors", "edition_errors", "edition_conflicts",
        "group_references", "completed_groups", "group_attempts", "edition_attempts", "linked_appearances")
      result["original_groups"] = groups
      result["edition_coverage"] = {}
      result["derivation"] = DERIVATION
      verified = verified_publications(recording_id, result, editions)
      result["verified_publications"] = verified
      earliest = verified.find { |row| row["precedence"] == "earliest" }
      result["earliest_publication"] = earliest&.slice("id", "title", "date")
      result
    end

    def call(recording_ids, retained:, previous: {}, album: nil)
      editions = retained.index_by { |edition| edition["id"] }
      comparisons = {}
      histories = {}
      @session.phase = "original_publication" if @session.respond_to?(:phase=)
      recording_ids.each do |id|
        histories[id] = investigate(id, editions, comparisons, previous.fetch(id, {}), album)
      rescue ProviderError => error
        original_groups = verified_original_groups(id, editions.values)
        verified_work = original_groups.any? || histories.values.any? { |history| Array(history["original_groups"]).any? }
        raise unless verified_work || previous.key?(id) || error.is_a?(ProviderError::BudgetExhausted) || comparisons.any? || editions.size > retained.size

        retained_history = previous.fetch(id, {})
        histories[id] = retained_history.merge("pending" => true, "error" => research_error(error),
          "original_groups" => original_groups | Array(retained_history["original_groups"]))
      end
      @session.phase = "optional_editions" if @session.respond_to?(:phase=)
      coverage = comparisons.transform_values do |options|
        compare_editions(**options, editions:)
      end
      histories.each do |id, history|
        history["derivation"] = DERIVATION
        verified = verified_publications(id, history, editions.values)
        history["verified_publications"] = verified if verified.any?
        groups = Array(history["original_groups"])
        history["edition_coverage"] = coverage.slice(*groups) if groups.any?
        optional_error = coverage.values_at(*groups).compact.filter_map { |row| row["error"] }.first
        history["optional_error"] = optional_error if optional_error
      end
      { "recording_publications" => histories, "construction_editions" => editions.values }
    end

    private

    def verified_publications(id, history, editions)
      appearances = editions.select do |data|
        next false unless CanonicalCatalog::Edition.publication_state(data) == :eligible && publication_date?(data["date"]) && includes?(data, id)

        CanonicalCatalog::Edition.new(data, data.fetch("id"), recording_mbid: id)
      rescue CanonicalCatalog::Store::Unverified
        false
      end
      return [] if appearances.empty?

      windows = appearances.to_h { |data| [ data.fetch("id"), publication_window(data.fetch("date")) ] }
      earliest_end = windows.values.map(&:end).min
      earliest_groups = appearances.filter_map do |data|
        data.dig("release-group", "id") if windows.fetch(data["id"]).begin <= earliest_end
      end.uniq
      incomplete = history["pending"] || history["appearance_browse_incomplete"] || Array(history["pending_groups"]).any?
      unchecked_earlier = Array(history["appearances"]).any? do |row|
        CanonicalCatalog::Edition.publication_state(row) == :eligible && !windows.key?(row["id"]) &&
          publication_date?(row["date"]) && publication_window(row["date"]).begin <= earliest_end &&
          !appearances.any? { |data| data["date"] == row["date"] && data.dig("release-group", "id") == row.dig("release-group", "id") }
      end
      appearances.sort_by { |data| data.values_at("date", "id") }.map do |data|
        window = windows.fetch(data["id"])
        precedence = if window.begin > earliest_end
          "later"
        elsif earliest_groups.many? || incomplete || unchecked_earlier || window.begin != window.end
          "uncertain"
        else
          "earliest"
        end
        data.slice("id", "title", "date", "status", "artist-credit", "release-group").merge(
          "precedence" => precedence, "qualification" => "eligible",
          "publication_corroboration" => CanonicalCatalog::Edition.publication_corroboration(data)).compact
      end
    end

    def publication_window(date)
      parts = date.split("-")
      start = Date.iso8601((parts + Array.new(3 - parts.size, "01")).join("-"))
      finish = case parts.size
      when 1 then start.next_year.prev_day
      when 2 then start.next_month.prev_day
      else start
      end
      start..finish
    end

    def verified_original_groups(id, data)
      editions = data.filter_map do |edition|
        CanonicalCatalog::Edition.new(edition, edition.fetch("id"))
      rescue CanonicalCatalog::Store::Unverified
        nil
      end
      editions.group_by { |edition| edition.data.dig("release-group", "id") }.filter_map do |group, versions|
        group if CanonicalCatalog::Construction.originals(versions).any? { |edition| includes?(edition.data, id) }
      end
    end

    def investigate(id, editions, comparisons, previous, album)
      alternate_take = editions.values.any? do |edition|
        Array(edition["media"]).any? do |medium|
          Array(medium["tracks"]).any? do |track|
            track.dig("recording", "id") == id && TitleInterpretation.alternate_take(TitleInterpretation.call(track["title"]))
          end
        end
      end
      options = alternate_take ? { relationships: true } : {}
      recording = previous["verified_recording"]
      recording = @musicbrainz.verify_recording(@session, id, catalog: true, **options)["data"] unless recording&.fetch("id", nil) == id
      return { "pending" => true } unless recording && recording["id"] == id

      appearances = Array(previous["appearances"])
      matching_editions = editions.values.select { |data| includes?(data, id) }
      linked = Array(recording["releases"]) | Array(previous["linked_appearances"])
      unless previous.key?("appearance_browse_incomplete") && !previous["appearance_browse_incomplete"]
        begin
          browsed = @musicbrainz.recording_releases(@session, id, limit: BROWSE_PAGE) do |page|
            appearances |= page
          end
          appearances |= browsed
        rescue ProviderError, CanonicalCatalog::Store::Unverified => error
          raise if error.is_a?(ProviderError) && error.deferred
          raise if (appearances | linked | matching_editions).empty?

          browse_incomplete = true
        end
      end
      appearances = (appearances + linked + matching_editions).uniq { |row| row["id"] }
      dated = appearances.select { |row| CanonicalCatalog::Edition.publication_state(row) == :eligible && publication_date?(row["date"]) }
      # Use supported intervals. An imprecise date has no implied January 1.
      earliest = dated.min_by do |row|
        window = publication_window(row.fetch("date"))
        [ window.end.jd, -window.begin.jd, row.fetch("id") ]
      end
      history = {
        "checked_at" => Time.current.iso8601, "appearances" => appearances, "earliest_publication" => (earliest&.slice("id", "title", "date") unless browse_incomplete),
        "original_groups" => [], "pending_groups" => [], "verified_recording" => recording.except("releases"),
        "linked_appearances" => linked, "group_references" => previous.fetch("group_references", {}).dup,
        "completed_groups" => Array(previous["completed_groups"]).dup,
        "group_attempts" => previous.fetch("group_attempts", {}).dup,
        "edition_conflicts" => previous.fetch("edition_conflicts", {}).dup,
        "edition_attempts" => previous.fetch("edition_attempts", {}).dup,
        "appearance_browse_incomplete" => browse_incomplete == true
      }
      # A mispressing can document an exact appearance without identifying the
      # release group's intended program. Verify only the referenced edition.
      appearances.select { |row| CanonicalCatalog::Edition.mispressing?(row) }.each do |row|
        verified_edition(row.fetch("id"), row.dig("release-group", "id"), editions)
      rescue CanonicalCatalog::Store::Unverified
        next
      end
      groups = appearances.select do |row|
        CanonicalCatalog::Edition.collection_reference?(row) && !CanonicalCatalog::Edition.mispressing?(row)
      end
        .group_by { |row| row.dig("release-group", "id") }
      remaining_groups = GROUPS_PER_RECORDING
      groups.sort_by do |group, refs|
        compilation = Array(refs.first.dig("release-group", "secondary-types")).include?("Compilation") ||
          refs.first.fetch("title", "").match?(/\bgreatest hits\b/i)
        context = refs.any? { |row| DiscoveryTitle.release_context?(album, row) }
        live = Array(refs.first.dig("release-group", "secondary-types")).include?("Live")
        [ context ? 0 : 1, compilation || live ? 1 : 0, history["group_attempts"].fetch(group, 0), refs.pluck("date").min, group ]
      end.each do |group, refs|
        reviewed = editions.values.any? do |data|
          next false unless data.dig("release-group", "id") == group && includes?(data, id)

          edition = CanonicalCatalog::Edition.new(data, data.fetch("id"))
          edition.standard_program_review&.key?("ordered_recording_mbids") && edition.reviewed_standard_program?
        rescue CanonicalCatalog::Store::Unverified
          false
        end
        if reviewed
          history["original_groups"] << group
          next
        end

        metadata = refs.first.fetch("release-group")
        references = history["group_references"][group]
        if history["completed_groups"].include?(group)
          verified = verified_original_groups(id, editions.values) & [ group ]
          history["original_groups"] |= verified
          if references && verified.any?
            originals = editions.values.select { |data| data.dig("release-group", "id") == group && CanonicalCatalog::Edition.original_context?(data) }
            comparisons[group] ||= { group:, references:, originals:, failed: [] }
          end
          next
        end
        if remaining_groups.zero?
          history["pending_groups"] << group
          next
        end
        remaining_groups -= 1
        history["group_attempts"][group] = history["group_attempts"].fetch(group, 0) + 1
        unless references
          begin
            references = @musicbrainz.collection_editions(@session, group, limit: BROWSE_PAGE)
            history["group_references"][group] = references
          rescue ProviderError, CanonicalCatalog::Store::Unverified => error
            remember_group_error(history, group, error)
            references = refs
          end
        end
        linked_ids = (linked + refs).pluck("id").uniq
        failed_ids = previous.fetch("edition_errors", {}).keys
        legacy_endpoint = previous.dig("group_errors", group, "endpoint")
        failed_ids << legacy_endpoint.delete_prefix("/ws/2/release/") if legacy_endpoint&.start_with?("/ws/2/release/")
        retained_refs = editions.values.select { |edition| edition.dig("release-group", "id") == group }
        checked = original_editions(metadata, references | refs | retained_refs, editions, linked_ids:, failed_ids:, attempts: history["edition_attempts"]) do |edition_id, error|
          unless error.is_a?(ProviderError) && (error.deferred || error.is_a?(ProviderError::BudgetExhausted))
            history["edition_attempts"][edition_id] = history["edition_attempts"].fetch(edition_id, 0) + 1
          end
          if error.is_a?(EditionConflict)
            (history["edition_conflicts"] ||= {})[edition_id] = { "reason" => error.message, "status" => editions.dig(edition_id, "status") }
          else
            detail = remember_group_error(history, group, error)
            (history["edition_errors"] ||= {})[edition_id] = detail.merge("endpoint" => "/ws/2/release/#{edition_id}")
          end
        end
        original = checked.map { |edition| CanonicalCatalog::Edition.new(edition, edition.fetch("id")) }
        if CanonicalCatalog::Construction.originals(original).empty?
          launch = (references | refs | retained_refs).select do |row|
            CanonicalCatalog::Edition.launch_date_compatible?(row["date"], metadata["first-release-date"])
          end
          if launch.any? && launch.all? { |row| history.fetch("edition_conflicts", {}).key?(row["id"]) }
            history["completed_groups"] |= [ group ]
            next
          end

          raise CanonicalCatalog::Store::Unverified
        end
        # The original program can omit a recording known only from an additional edition.
        if checked.none? { |edition| includes?(edition, id) }
          retained = refs.select { |row| editions.key?(row["id"]) }.filter_map { |row| editions[row["id"]] }
          appearance = retained.find { |edition| includes?(edition, id) }
          unless appearance
            reference = refs.min_by { |row| [ row.fetch("date"), row.fetch("id") ] }
            appearance = verified_edition(reference.fetch("id"), group, editions)
          end
          raise CanonicalCatalog::Store::Unverified unless includes?(appearance, id)
        end
        history["original_groups"] << group
        history["completed_groups"] |= [ group ] unless history["pending_groups"].include?(group)
        comparisons[group] ||= { group:, references:, originals: checked, failed: history.fetch("edition_errors", {}).keys }
      rescue ProviderError => error
        raise if error.deferred && comparisons.empty? && editions.empty?

        history["original_groups"] |= verified_original_groups(id, editions.values) & [ group ]
        remember_group_error(history, group, error)
      rescue CanonicalCatalog::Store::Unverified => error
        remember_group_error(history, group, error)
      end

      history
    rescue CanonicalCatalog::Store::Unverified
      { "pending" => true }
    end

    def original_editions(group, references, editions, linked_ids:, failed_ids:, attempts:)
      refs = references.select do |row|
        CanonicalCatalog::Edition.launch_date_compatible?(row["date"], group["first-release-date"]) &&
          (group["title"].blank? || DiscoveryTitle.match?(DiscoveryTitle.album_base(row["title"]), group["title"]))
      end
      raise CanonicalCatalog::Store::Unverified, "No qualifying original edition was found in the checked release group" if refs.empty?
      if refs.pluck("id").uniq.size > EditionDiscovery::MAX_ORIGINAL_LOOKUPS
        raise CanonicalCatalog::Store::Unverified, "Original editions exceeded the lookup budget"
      end

      ordered = refs.uniq { |row| row["id"] }.sort_by do |row|
        id = row.fetch("id")
        [ editions.key?(id) ? 0 : 1, attempts.fetch(id, 0), failed_ids.include?(id) ? 1 : 0, row["date"] == group["first-release-date"] ? 0 : 1, linked_ids.index(id) || linked_ids.size, id ]
      end
      checked = []
      ordered.each do |row|
        id = row.fetch("id")
        next if !editions.key?(id) && row["date"] != group["first-release-date"] &&
          checked.any? { |data| data["date"] == group["first-release-date"] }

        begin
          edition = verified_edition(id, group.fetch("id"), editions)
          raise CanonicalCatalog::Store::Unverified, "Edition does not verify the original publication date" unless CanonicalCatalog::Edition.original_context?(edition)

          checked << edition
        rescue ProviderError, CanonicalCatalog::Store::Unverified => error
          yield id, error
          # A provider-wide wait or an exhausted budget also applies to the next
          # uncached edition. Previously checked tracklists have been read first.
          raise if checked.empty? && error.is_a?(ProviderError) && error.deferred
          break if error.is_a?(ProviderError) && (error.deferred || error.terminal)
        end
      end
      checked
    end

    def remember_group_error(history, group, error)
      detail = if error.is_a?(ProviderError)
        research_error(error)
      else
        { "reason" => error.message.delete_suffix(".") }
      end
      history["pending_groups"] |= [ group ]
      (history["group_errors"] ||= {})[group] ||= detail
      detail
    end

    def compare_editions(group:, references:, originals:, editions:, failed:)
      original_ids = originals.pluck("id")
      official = references.select { |row| publication_date?(row["date"]) }
      remaining = official.reject { |row| original_ids.include?(row["id"]) }.sort_by do |row|
        window = publication_window(row.fetch("date"))
        [ window.end.jd, -window.begin.jd, row.fetch("id") ]
      end
      missing = remaining.reject { |row| editions.key?(row["id"]) || failed.include?(row["id"]) }
      failure = nil
      missing.first(OPTIONAL_EDITIONS_PER_GROUP).each do |row|
        verified_edition(row.fetch("id"), group, editions)
      rescue ProviderError => error
        failure = research_error(error)
        break
      rescue CanonicalCatalog::Store::Unverified
        next
      end
      verified, unchecked = official.pluck("id").partition { |id| editions.key?(id) }
      { "verified" => verified.sort, "unchecked" => unchecked.sort, "error" => failure }.compact
    end

    def research_error(error)
      reason = if error.is_a?(ProviderError::BudgetExhausted)
        "Provider lookup budget exhausted"
      elsif error.deferred
        error.message
      else
        "Provider unavailable"
      end
      endpoint = @session.current_request&.fetch("endpoint", nil) if @session.respond_to?(:current_request)
      { "reason" => reason, "http_status" => error.http_status, "endpoint" => endpoint, "retry_at" => error.retry_at&.utc&.iso8601 }.compact
    end

    def verified_edition(id, group, editions)
      data = editions[id] || @musicbrainz.edition(@session, id, catalog: true)
      unless data && data.dig("release-group", "id") == group && CanonicalCatalog::Edition.collection_reference?(data)
        raise CanonicalCatalog::Store::Unverified, "Release edition identity or publication metadata is incomplete"
      end

      CanonicalCatalog::Edition.new(data, id)
      editions[id] = data
      case CanonicalCatalog::Edition.publication_state(data)
      when :missing_status
        raise CanonicalCatalog::Store::Unverified, "Publication status is missing and other publication evidence is insufficient"
      when :conflicting_status
        raise EditionConflict, "Provider publication status conflicts with admission; review the publication evidence"
      end
      data
    end

    def includes?(edition, id)
      Array(edition["media"]).any? do |medium|
        Array(medium["tracks"]).any? { |track| track.dig("recording", "id") == id }
      end
    end

    def publication_date?(date)
      return false unless date.to_s.match?(/\A\d{4}(?:-\d{2}){0,2}\z/)

      Date.iso8601([ date, *Array.new(3 - date.split("-").length, "01") ].join("-"))
      true
    rescue Date::Error
      false
    end
  end
end

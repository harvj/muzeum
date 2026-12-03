module CanonicalCatalog
  class Store
    class Unverified < StandardError; end

    class << self
      def recording!(data)
        mbid = mbid!(data["id"])
        title = name!(data["title"])
        Recording.transaction do
          RecordingSourceDecision.lock!
          ExternalIdentity.resolve(provider: "musicbrainz", entity_kind: "recording", external_id: mbid) ||
            Recording.create_or_find_by!(mbid:) { |recording| recording.title = title }
        end
      end

      def mbid!(value)
        raise Unverified, "Provider identity could not be verified" unless Clients::Musicbrainz::MBID.match?(value.to_s)

        value.downcase
      end

      def name!(value)
        raise Unverified, "Provider name or title is missing" unless value.is_a?(String) && value.present?

        value
      end
    end

    def initialize(request, session)
      @request = request
      @session = session
    end

    def recording(data, expected: self.class.mbid!(data["id"]), publication: nil)
      raise Unverified, "Recording identity changed" unless data["id"] == expected

      record = self.class.recording!(data)
      return record if record.mbid != expected

      evidence = metadata_evidence(data).merge("artist_credit" => credit_evidence(data["artist-credit"]))
      evidence["verified_publication"] = publication if publication
      dates = Array(data["relationships"]).select do |relation|
        relation["target_type"] == "place" && relation["type"] == "recorded at" && relation["begin"].present?
      end
      evidence["provider_recording_dates"] = dates if dates.any?
      refresh(record, { "title" => data["title"], "duration_ms" => positive(data["length"]) }, evidence)
      attach_credits(record, data["artist-credit"], RecordingArtist, :recording)
      record
    end

    def artist(data)
      mbid = self.class.mbid!(data["id"])
      name = self.class.name!(data["name"])
      artist = Artist.transaction do
        RecordingSourceDecision.lock!
        ExternalIdentity.resolve(provider: "musicbrainz", entity_kind: "artist", external_id: mbid) ||
          Artist.create_or_find_by!(mbid:) { |row| row.name = name }
      end
      return artist if artist.mbid != mbid

      refresh(artist, { "name" => name, "country" => data["country"].presence },
        data.slice("wikidata_ids", "area", "begin-area").merge(metadata_evidence(data)))
      artist
    end

    def release(data, slots, comparison: {}, strict_collection: false, checked_editions: [], chronology_assertions: [], additional_slots: [], corrected_release: nil, standard_program_review: nil)
      RecordingSourceDecision.lock!
      edition = self.class.mbid!(data["id"])
      title = self.class.name!(data.dig("release-group", "title").presence || data["title"])
      group = data.dig("release-group", "id")
      signature = slots.map { |slot| [ slot.fetch(:medium), slot.fetch(:position), slot.fetch(:recording).fetch("id") ] }
      evidence = { "edition_mbid" => edition, "release_group_mbid" => group, "track_count" => slots.size,
        "tracklist_digest" => Digest::SHA256.hexdigest(signature.to_json), "discogs" => comparison, "source_edition_date" => data["date"] }
      evidence["original_context"] = standard_program_review.present? || Edition.original_context?(data) if strict_collection
      evidence["reviewed_standard_program"] = standard_program_review if standard_program_review
      evidence["musicbrainz_release_group"] = data.fetch("release-group", {}).slice("primary-type", "secondary-types", "first-release-date")
      evidence.merge!(metadata_evidence(data))
      evidence["checked_recording_appearances"] = checked_editions if checked_editions.present?
      release = corrected_release || Release.find_by(ingested_from_release_mbid: edition)
      unless release
        lock_collection(group) if group.present?
        release = Release.find_by(ingested_from_release_mbid: edition)
        equivalent = equivalent_release(title, group, signature, data["artist-credit"]) unless release || group.blank?
        if equivalent
          release = equivalent
          evidence["equivalent_edition"] = true
        end
        if strict_collection && !release && Release.where(release_group_mbid: group).where.not(catalog_verified_at: nil).exists?
          raise Unverified, "A verified catalog collection already exists with conflicting edition evidence"
        end
      end
      release ||= Release.create_or_find_by!(ingested_from_release_mbid: edition) do |row|
        row.title = title
        row.release_group_mbid = group
        row.primary_type = primary_type(data)
        secondary = Array(data.dig("release-group", "secondary-types"))
        row.secondary_type = "soundtrack" if secondary.include?("Soundtrack")
        row.secondary_type = "live" if secondary.include?("Live")
      end
      release.lock!
      existing = release_signature(release)
      unless corrected_release
        reviewed = CatalogRevision.joins(:catalog_import).where(entity_type: "Release", entity_id: release.id,
          catalog_imports: { kind: "release_construction" }).order(id: :desc).pick(:evidence)
        if reviewed
          reviewed_date = reviewed["source_edition_date"] || reviewed.fetch("verified_fields").values_at("release_year", "release_month", "release_day").compact
            .map { |part| format("%02d", part) }.join("-")
          unless reviewed["edition_mbid"] == edition && reviewed_date == data["date"]
            raise Unverified, "Provider evidence differs from the reviewed original release"
          end
        end
      end
      if corrected_release
        evidence["reviewed_correction"] = true
        evidence["previous_edition_mbid"] = ReviewedConstruction.current_edition(release)
        evidence["previous_base_sequence"] = existing
        evidence["previous_additions"] = release.catalog_track_slots.additional_appearances.pluck(:edition_mbid, :appearance_date, :medium, :position, :recording_id)
        evidence["previous_publication_date"] = release.attributes.values_at("release_year", "release_month", "release_day")
        release.catalog_track_slots.base_sequence.delete_all
      elsif existing.any? && existing != signature
        raise Unverified, "Provider track order or membership changed; existing collection kept for review"
      end

      previous = CatalogRevision.where(entity_type: "Release", entity_id: release.id).order(id: :desc).pick(:evidence) || {}
      assertions = chronology_assertions + [ PublicationChronology.assertion(data) ]
      assertions += Array(previous.dig("publication_chronology", "assertions")) unless corrected_release
      chronology = PublicationChronology.new(assertions).evidence
      evidence["publication_chronology"] = chronology
      date_fields = %w[release_year release_month release_day].zip(chronology["display_date"].to_s.split("-").map(&:to_i)).to_h
      release.update!(date_fields) if corrected_release
      refresh(release, { "title" => title, "catalog_country" => data["country"] },
        evidence.merge("artist_credit" => credit_evidence(data["artist-credit"])),
        date_fields: (date_fields if chronology["display_date"]))
      attach_credits(release, data["artist-credit"], ReleaseArtist, :release)

      (slots + additional_slots).each { |slot| track_slot(release, slot) }
      release.update!(catalog_verified_at: Time.current)
      release
    end

    def track_slot(release, slot)
      track = release.catalog_track_slots.find_or_initialize_by(
        edition_mbid: slot[:edition_mbid], medium: slot.fetch(:medium), position: slot.fetch(:position))
      if track.persisted?
        raise Unverified, "Track position differs from the verified evidence" unless track.evidence_recording_mbid == slot.dig(:recording, "id")
        recording(slot.fetch(:recording))
        track.update!(appearance_date: slot[:appearance_date]) if track.edition_mbid && slot[:appearance_date].present?
        return track
      end

      track_recording = recording(slot.fetch(:recording))
      track.update!(slot.except(:recording).merge(recording: track_recording))
      track
    end

    private

    def lock_collection(group)
      Release.connection.execute(Release.sanitize_sql_array(
        [ "SELECT pg_advisory_xact_lock(hashtextextended(?, 0))", "muzeum:catalog-release:#{group}" ]
      ))
    end

    def equivalent_release(title, group, signature, credits)
      artist_mbids = credit_evidence(credits).pluck("artist_mbid").uniq
      Release.where(title:, release_group_mbid: group).where.not(catalog_verified_at: nil).order(:id).find do |item|
        item.artists.pluck(:mbid) == artist_mbids &&
          release_signature(item).map(&:last) == signature.map(&:last)
      end
    end

    def release_signature(release)
      release.catalog_track_slots.base_sequence.order(:medium, :position).includes(:recording).map do |slot|
        [ slot.medium, slot.position, slot.evidence_recording_mbid ]
      end
    end

    def metadata_evidence(data)
      evidence = data.slice("genres", "tags", "first-release-date")
      return {} if evidence.empty?

      { "musicbrainz" => evidence.merge("id" => data.fetch("id")) }
    end

    def credit_evidence(credits)
      Array(credits).map do |credit|
        { "artist_mbid" => credit.dig("artist", "id"), "credited_name" => credit["name"], "join_phrase" => credit["joinphrase"] }
      end
    end

    def positive(value)
      value if value.is_a?(Integer) && value.positive?
    end

    def primary_type(data)
      primary = data.dig("release-group", "primary-type")
      return "compilation" if primary == "Album" && Array(data.dig("release-group", "secondary-types")).include?("Compilation")

      { "EP" => "ep", "Single" => "single" }.fetch(primary, "album")
    end

    def attach_credits(entity, credits, join, association)
      unless credits.is_a?(Array) && credits.any?
        raise Unverified, "Provider artist credits are incomplete"
      end

      incoming = credits.map { |credit| artist(credit.fetch("artist")) }.uniq
      retained = entity.artists.to_a - incoming
      (incoming + retained).each.with_index(1) do |credited_artist, position|
        row = join.create_or_find_by!(association => entity, artist: credited_artist) { |created| created.position = position }
        row.update!(position:) if row.position != position
      end
    end

    def refresh(entity, fields, provenance = {}, date_fields: nil)
      entity.lock!
      history = CatalogRevision.where(entity_type: entity.class.name, entity_id: entity.id)
      return if history.exists?(catalog_import_id: @request.id)

      baseline = history.order(id: :desc).pick(:evidence)&.fetch("verified_fields", {}) || {}
      evidence = { "verified_fields" => baseline.dup, "changes" => {}, "conflicts" => {},
        "requests" => @session.provenance.dup }.merge(provenance)
      # Apply a single date assertion as a unit, including loss of precision.
      if date_fields
        current = entity.attributes.slice(*date_fields.keys)
        if current.values.all?(&:nil?) || current == date_fields ||
            (baseline.key?("release_year") && current == date_fields.keys.index_with { |key| baseline[key] })
          fields = fields.merge(date_fields)
        else
          evidence["conflicts"]["publication_date"] = [ current, date_fields ]
        end
      end
      fields.each do |field, value|
        next if value.blank? && !date_fields&.key?(field)

        old = entity[field]
        if old.nil? || old == value || (baseline.key?(field) && old == baseline[field])
          entity[field] = value
          evidence["verified_fields"][field] = value
          evidence["changes"][field] = [ old, value ] if old != value
        else
          evidence["conflicts"][field] = [ old, value ]
        end
      end
      entity.save! if entity.changed?
      CatalogRevision.create!(catalog_import: @request, entity_type: entity.class.name, entity_id: entity.id, evidence:)
    end
  end
end

module CanonicalCatalog
  class ReviewedRecordingEquivalence
    Choice = Data.define(:source_edition, :reference, :position, :source, :target) do
      def key = reference.data.fetch("id")
    end

    CatalogChoice = Data.define(:source_edition, :source_slot, :catalog_slot, :recording, :target, :description, :same_song) do
      def key = "catalog-#{catalog_slot.id}"
      def source = source_slot.fetch(:recording)
      def shared_isrc? = (Array(source["isrcs"]) & Array(target["isrcs"])).any?
      def date = catalog_slot.appearance_date || EffectiveReleaseDate.for(catalog_slot.release).iso
    end

    DISTINCT_VERSION = /\b(clean|explicit|mix|version|rehearsal|surround|atmos|rerecord(?:ed|ing)?|mono|stereo)\b/i
    CATALOG_LIMIT = 24

    def self.catalog_choices(assessment, source_id)
      return [] if RecordingSourceDecision.resolve_source(source_id)

      checked_editions = Array(assessment.evidence["construction_editions"])
      editions = checked_editions.filter_map do |data|
        next unless Edition.collection_context?(data) && !Edition.mispressing?(data)

        Edition.new(data, Store.mbid!(data["id"]), recording_mbid: source_id)
      rescue Store::Unverified
        nil
      end
      edition = editions.min_by { |item| item.data.values_at("date", "id") }
      return [] unless edition

      source = edition.slots.find { |slot| slot[:source_recording_mbid] == source_id }
      return [] unless source

      verified = assessment.evidence.dig("recording_publications", source_id, "verified_recording")
      candidate = RecordingResolution::Workspace.candidate_evidence(assessment.evidence).find { |row| row["id"] == source_id }
      track = (candidate || {}).merge(verified || {}).merge(source.fetch(:recording)) do |key, retained, slot_value|
        key == "isrcs" ? (Array(retained) | Array(slot_value)) : slot_value.presence || retained
      end
      source = source.merge(recording: track)
      credit_ids = credited_ids(track)
      secondary_types = Array(edition.data.dig("release-group", "secondary-types"))
      return [] if credit_ids.empty? || distinct_version?(track) || (secondary_types & %w[Live Remix]).any?

      title = interpreted_title(track["title"])
      return [] if title.blank?

      songs = RecordingResolution::SongRecognition.new(assessment, source_id).candidates.map(&:id)
      candidates = Recording.joins(recording_artists: :artist).where(artists: { mbid: credit_ids.first })
      matches_title = candidates.where("lower(recordings.title) IN (?)", [ title, title.tr("'", "’") ].uniq)
      matches_song = candidates.where(id: SongRecordingDecision.heads.where(song_id: songs).select(:recording_id))
      ids = matches_title.or(matches_song).distinct.order(:id).limit(CATALOG_LIMIT).pluck(:id)
      return [] if ids.empty?

      retained_sources = checked_editions.flat_map { |data| Array(data["media"]) }
        .flat_map { |medium| Array(medium["tracks"]) }.filter_map { |slot| slot["recording"] }.index_by { |row| row["id"] }
      song_recording_ids = SongRecordingDecision.heads.where(recording_id: ids, song_id: songs).pluck(:recording_id).to_set
      slots = CatalogTrackSlot.joins(:release).where(recording_id: ids).where.not(releases: { catalog_verified_at: nil })
        .includes(:release, recording: [ :artists, { canonical_membership: :survivor } ]).order(:id)
        .group_by(&:recording_id)
      slots.filter_map do |_, appearances|
        appearance = appearances.min_by { |item| [ item.appearance_date || EffectiveReleaseDate.for(item.release).iso || "9999", item.id ] }
        original = appearance.recording
        existing = original.effective_recording
        description = existing.version_description || original.version_description
        target = retained_sources[appearance.evidence_recording_mbid] ||
          { "title" => original.title, "length" => appearance.duration_ms || original.duration_ms,
            "artist-credit" => appearance.source_artist_credit.presence ||
              original.artists.map { |artist| { "name" => artist.name, "artist" => { "id" => artist.mbid } } } }
        next if distinct_version?(target) || description.present? || appearance.release.live? || appearance.release.remix? || appearance.release.release_group_mbid == edition.data.dig("release-group", "id")
        next unless credit_ids == credited_ids(target) && interpreted_title(target["title"]) == title
        next unless featured_credit_matches?(track, target) && featured_credit_matches?(target, track)

        CatalogChoice.new(edition, source, appearance, existing, target, description,
          song_recording_ids.include?(original.id))
      end.sort_by { |choice| [ choice.shared_isrc? ? 0 : 1, choice.date || "9999", choice.catalog_slot.id ] }
        .uniq { |choice| choice.recording.id }
    end

    def self.interpreted_title(title)
      interpretation = RecordingResolution::TitleInterpretation.call(title)
      base = interpretation["base_title"] if RecordingResolution::TitleInterpretation.mastering_only?(interpretation)
      title = base || RecordingResolution::DiscoveryTitle.featured_credit(title)&.first || title
      TrackComparison.title_key(title)
    end

    def self.credited_ids(recording)
      ids = Array(recording["artist-credit"]).map { |credit| credit.dig("artist", "id") }
      ids.any?(&:blank?) ? [] : ids.uniq
    end

    def self.distinct_version?(recording)
      recording["video"] == true || [ recording["title"], recording["disambiguation"] ].compact.any? do |text|
        text.match?(RecordingResolution::Evaluator::VERSION_MARKER) || text.match?(DISTINCT_VERSION)
      end
    end

    def self.featured_credit_matches?(source, target)
      title = RecordingResolution::DiscoveryTitle
      return true unless title.featured_credit(source["title"])

      title.recording_match?(source["title"], target["title"], target["artist-credit"])
    end

    private_class_method :interpreted_title, :credited_ids, :distinct_version?, :featured_credit_matches?

    def self.choices(assessment, source_id)
      return [] if Recording.exists?(mbid: source_id) || RecordingSourceDecision.heads([ source_id ])[source_id]

      editions = Array(assessment.evidence["construction_editions"]).filter_map do |data|
        next unless Edition.collection_context?(data) && !Edition.mispressing?(data)

        Edition.new(data, Store.mbid!(data["id"]))
      rescue Store::Unverified
        nil
      end

      editions.group_by { |edition| edition.data.dig("release-group", "id") }.values.flat_map do |group|
        Construction.originals(group).flat_map do |reference|
          group.filter_map do |appearance|
            position = appearance.slots.index { |slot| slot.dig(:recording, "id") == source_id }
            next unless position && appearance.slots.count { |slot| slot.dig(:recording, "id") == source_id } == 1

            left = appearance.slots[position]
            right = reference.slots[position]
            next unless right && plausible?(left, right)

            target = right.fetch(:recording)
            next if RecordingSourceDecision.heads([ target.fetch("id") ])[target.fetch("id")]

            Choice.new(appearance, reference, position + 1, left.fetch(:recording), target)
          end
        end
      end.sort_by { |choice| [ choice.reference.data.fetch("date"), (choice.reference.slots.size - choice.source_edition.slots.size).abs,
        choice.source_edition.data.fetch("date"), choice.source_edition.data.fetch("id") ] }
        .uniq { |choice| choice.reference.data.fetch("id") }
    end

    def self.plausible?(left, right)
      sources = [ left.fetch(:recording), right.fetch(:recording) ]
      return false unless TrackComparison.compare(left, right) == :uncertain
      return false unless TrackComparison.caption_key(left[:title]) == TrackComparison.caption_key(right[:title])
      return false unless TrackComparison.credits(left).present? && TrackComparison.credits(left) == TrackComparison.credits(right)

      sources.all? do |source|
        source["video"] != true && source["disambiguation"].blank? &&
          !source.fetch("title").match?(RecordingResolution::Evaluator::VERSION_MARKER)
      end
    end
  end
end

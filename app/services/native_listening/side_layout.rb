module NativeListening
  class SideLayout
    KIND = "release_side_layout".freeze
    TYPE = "ReleaseSideLayout".freeze
    SIDE_NUMBER = /\A([A-Z]{1,2})(?:[ .-]?\d+)?\z/

    def self.for(release, slots)
      slot_ids = slots.map(&:id)
      CatalogRevision.where(entity_type: TYPE, entity_id: release.id).order(id: :desc)
        .uniq { |row| row.evidence.fetch("edition_id") }
        .filter_map do |row|
          layout = row.evidence
          sides = layout.fetch("sides").sort_by { |_, ids| slot_ids.index(ids.first) || slot_ids.size }.to_h
          layout.merge("sides" => sides) if sides.values.flatten == slot_ids
        end.uniq { |layout| layout["sides"] }
    end

    def self.retain_manual!(release, listener:, edition_url:, labels:)
      uri = URI.parse(edition_url.to_s)
      edition_id = uri.path.to_s.delete_prefix("/release/")
      unless uri.is_a?(URI::HTTPS) && uri.host == "musicbrainz.org" && !uri.userinfo &&
          Clients::Musicbrainz::MBID.match?(edition_id)
        raise ArgumentError, "Enter a MusicBrainz edition link for the side evidence"
      end

      release.with_lock do
        slots = release.catalog_track_slots.base_sequence.order(:medium, :position).pluck(:id)
        sides = slots.group_by { |id| labels[id.to_s].to_s.strip.upcase }
        unless sides.size >= 2 && sides.keys.all? { |side| /\A[A-Z]{1,2}\z/.match?(side) } && sides.values.flatten == slots
          raise ArgumentError, "Assign a side letter to each track in consecutive groups"
        end
        work = CatalogImport.create!(kind: KIND, entity_id: release.id, state: "imported", due_at: Time.current)
        CatalogRevision.create!(entity_type: TYPE, entity_id: release.id, catalog_import: work,
          evidence: { "edition_id" => edition_id, "title" => "Reviewed edition #{edition_id.first(8)}", "source_url" => uri.to_s,
            "sides" => sides, "method" => "listener_review", "listener_id" => listener.id })
      end
    rescue URI::InvalidURIError
      raise ArgumentError, "Enter a valid MusicBrainz edition link"
    end

    def self.derive(release, edition)
      return unless edition["status"].to_s.casecmp?("Official") || edition["status"].blank?
      return if release.release_group_mbid.blank? || edition.dig("release-group", "id") != release.release_group_mbid

      media = Array(edition["media"]).sort_by { |medium| medium.fetch("position") }
      return if media.empty? || media.any? { |medium| !medium["format"].to_s.match?(/vinyl/i) || medium["extra-track-layout"] }

      tracks = media.flat_map { |medium| Array(medium["tracks"]).sort_by { |track| track.fetch("position") } }
      slots = release.catalog_track_slots.base_sequence.order(:medium, :position).includes(:recording).to_a
      return unless tracks.any? && tracks.size == slots.size
      return unless tracks.zip(slots).all? do |track, slot|
        provider_id = track.dig("recording", "id")
        provider_id.present? && [ slot.evidence_recording_mbid, slot.recording.mbid ].include?(provider_id)
      end

      sides = {}
      tracks.zip(slots).each do |track, slot|
        side = SIDE_NUMBER.match(track["number"].to_s)&.[](1)
        return unless side
        sides[side] ||= []
        sides[side] << slot.id
      end
      return unless sides.size >= 2 && sides.values.flatten == slots.map(&:id)

      { "edition_id" => edition.fetch("id"), "title" => edition.fetch("title"), "date" => edition["date"],
        "country" => edition["country"], "source_url" => "https://musicbrainz.org/release/#{edition.fetch('id')}",
        "sides" => sides, "edition" => edition }
    end
  end
end

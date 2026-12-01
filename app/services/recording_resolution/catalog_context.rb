module RecordingResolution
  class CatalogContext
    def initialize(candidates)
      mbids = candidates.pluck("id")
      aliases = RecordingSourceDecision.heads(mbids).transform_values(&:recording_id)
      records = Recording.where(mbid: mbids).or(Recording.where(id: aliases.values))
        .includes(:admitted_releases, canonical_membership: :survivor, recording_artists: :artist).to_a
      by_id = records.index_by(&:id)
      @recordings = records.index_by(&:mbid).merge(aliases.transform_values { |id| by_id[id] })
      artist_ids = candidates.flat_map { |candidate| credit_ids(candidate) }
      @artists = Artist.where(mbid: artist_ids).index_by(&:mbid)
    end

    def recording_for(mbid)
      @recordings[mbid]
    end

    def recordings
      @recordings.values.compact.uniq
    end

    def rows(candidate, song: nil, song_pending: false)
      recording = @recordings[candidate["id"]]
      artists = if recording
        recording.recording_artists.map(&:artist).uniq
      else
        @artists.values_at(*credit_ids(candidate)).compact
      end
      self.class.rows(recording, artists:, song:, song_pending:, worker_enabled: CatalogImport.worker_enabled?)
    end

    def self.rows(recording, song: nil, song_pending: false, artists: recording&.recording_artists&.map(&:artist)&.uniq || [], worker_enabled: CatalogImport.worker_enabled?)
      releases = if recording&.canonical_membership
        Release.joins(:catalog_track_slots).where(catalog_track_slots: { recording_id: EffectiveRecordingMembership.members_of(recording) })
          .where.not(catalog_verified_at: nil).distinct.order(:title, :id).to_a
      else
        recording&.admitted_releases&.select(&:catalog_verified_at)&.sort_by { |release| [ release.title, release.id ] } || []
      end
      recording = recording&.effective_recording
      state = CatalogImport.latest_recording_work(recording.id)&.state if recording
      pending = worker_enabled && state.in?(CatalogImport::ACTIVE)
      release_status = if pending
        "Checking recording metadata…"
      elsif recording
        "Release verification pending"
      else
        "No verified catalog match"
      end
      song ||= SongRecordingDecision.heads.find_by(recording:)&.song if recording
      song_status = song_pending ? "Song association awaiting confirmation" : "Song identity unestablished"
      [
        [ "Artist", artists, nil ],
        [ "Song", [ song ].compact, song_status ],
        [ "Recording", [ recording ].compact, nil ],
        [ "Release", releases, release_status ]
      ]
    end

    def self.stream(recording)
      "resolution_catalog:#{recording.id}"
    end

    def self.target(recording)
      "catalog_context_#{recording.id}"
    end

    private

    def credit_ids(candidate)
      Array(candidate["artist-credit"]).map { |credit| credit.dig("artist", "id") }.uniq
    end
  end
end

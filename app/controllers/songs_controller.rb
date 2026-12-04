class SongsController < ApplicationController
  def index
    @query = params[:q].to_s.strip.first(100)
    songs = Song.all
    if @query.present?
      pattern = "%#{Song.sanitize_sql_like(@query)}%"
      songs = songs.where("title ILIKE ? OR artist_credit ILIKE ?", pattern, pattern)
        .or(Song.where(id: CanonicalCatalog::Names.search_ids(Song, pattern)))
    end
    songs = songs.where("id < ?", params[:before].to_i) if params[:before].to_i.positive?
    @songs = songs.order(id: :desc).limit(31).to_a
    @next_page = @songs.pop && @songs.last.id if @songs.size > 30
  end

  def show
    @song = Song.find(params[:id])
    @recordings = Recording.where(id: EffectiveRecordingMembership.ids_for(@song.recordings.ids)).includes(:artists).order(:title, :id).to_a
    @musical_identities, @inherited_musical_identities = MusicalIdentityDecision.presentation_for(@recordings, listener: current_user)
    @recording_sources = SongRecordingDecision.heads.where(song: @song).index_by(&:recording_id)
    history = RecordingResolution::Ledger.for_song(current_user, @song)
    @counts = history.reorder(nil).group(Arel.sql("effective_resolution.recording_id")).count(:id)
    @plays = history.order(played_at: :desc, id: :desc).limit(50)
    @publications = @song.publications.order(:date, :id).to_a
    first_end = @publications.map { |publication| publication.possible_dates.end }.min
    @earliest = @publications.select { |publication| publication.possible_dates.begin <= first_end }
  end
end

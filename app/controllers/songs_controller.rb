class SongsController < ApplicationController
  def show
    @song = Song.find(params[:id])
    @recordings = Recording.where(id: EffectiveRecordingMembership.ids_for(@song.recordings.ids)).includes(:artists).order(:title, :id).to_a
    @recording_sources = SongRecordingDecision.heads.where(song: @song).index_by(&:recording_id)
    history = RecordingResolution::Ledger.for_song(current_user, @song)
    @counts = history.reorder(nil).group(Arel.sql("effective_resolution.recording_id")).count(:id)
    @plays = history.order(played_at: :desc, id: :desc).limit(50)
    @publications = @song.publications.order(:date, :id).to_a
    first_end = @publications.map { |publication| publication.possible_dates.end }.min
    @earliest = @publications.select { |publication| publication.possible_dates.begin <= first_end }
  end
end

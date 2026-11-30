class PlaysController < ApplicationController
  include PlaysReviewNavigation
  before_action :load_play

  def show
    @recording = Recording.find_by(id: @play.effective_recording_id)
    @song = Song.find_by(id: @play.explicit_song_id || SongRecordingDecision.heads.find_by(recording: @recording)&.song_id)
    @surface = RecordingResolution::Workspace.new(current_user).surface(@play)
    @history = RecordingResolution::Ledger.history(current_user).where(surface_id: @surface&.id,
      scrobble_id: [ nil, @play.id ]).order(id: :desc).limit(30).includes(:song)
    @effective = RecordingResolution::Ledger.history(current_user).find_by(id: @play.effective_recording_decision_id)
    @recording_sources = @song ? SongRecordingDecision.heads.where(song: @song).index_by(&:recording_id) : {}
    @head = RecordingResolution::Ledger.history(current_user).where(surface_id: @surface&.id,
      user_id: current_user.id, scrobble_id: @play.id).order(id: :desc).first
    @versions = @song ? @song.recordings.includes(:artists).order(:title, :id) : Recording.none
  end

  def attribute
    RecordingResolution::Decision.transaction do
      current_user.lock!
      current_user.managed_archive_grants.lock.find_by!(lastfm_account_id: @play.lastfm_account_id)
      current_song = Song.find_by(id: @play.explicit_song_id ||
        SongRecordingDecision.heads.find_by(recording_id: @play.effective_recording_id)&.song_id)
      choice = params[:choice].to_s
      mode, attributes = case choice
      when "inherit"
        [ "inherit", {} ]
      when "song_only"
        raise ArgumentError unless current_song
        [ "song_only", { song: current_song } ]
      else
        recording = current_song&.recordings&.find_by(id: Integer(choice, 10))
        raise ArgumentError unless recording&.verified_release_membership?

        [ "resolved", { recording: } ]
      end
      RecordingResolution::Ledger.record!(listener: current_user, scrobble: @play, scope: :scrobble, mode:,
        reason: "Individual play attribution", expected_head: params[:head].presence&.then { |value| Integer(value, 10) }, **attributes)
    end
    redirect_to archive_play_path(@play, plays_review: plays_review_token), notice: "Play attribution saved.", status: :see_other
  rescue ActiveRecord::StaleObjectError, ArgumentError
    redirect_to archive_play_path(@play, plays_review: plays_review_token), alert: "Review the current play attribution and try again.", status: :see_other
  end

  private

  def load_play
    @play = RecordingResolution::Ledger.effective(current_user).find(params[:id])
    @may_manage = current_user.managed_archive_grants.exists?(lastfm_account_id: @play.lastfm_account_id)
  end
end

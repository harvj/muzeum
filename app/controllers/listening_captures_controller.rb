class ListeningCapturesController < ApplicationController
  before_action :load_capture, only: %i[edit update reverse]

  def new
    prepare_program(params)
    render partial: "panel"
  end

  def edit
    input = @capture.evidence.fetch("input").with_indifferent_access
    input = input.merge(recording_id: params[:recording_id]) if input[:release_id].blank? && params[:recording_id].present?
    input = input.except(:recording_id) if input[:release_id].blank? && params[:choose] == "1"
    prepare_program(input)
    render partial: "panel"
  end

  def create
    save_capture
  end

  def update
    save_capture
  end

  def reverse
    NativeListening::Capture.record!(listener: current_user, fields: params.permit(:request_key), previous: @capture, reverse: true)
    head :no_content
  rescue NativeListening::Capture::Error => error
    render json: { error: error.message }, status: :unprocessable_entity
  end

  private

  def load_capture
    @capture = current_user.listening_captures.find(params[:id])
  end

  def save_capture
    fields = params.expect(listening_capture: [ :request_key, :local_time, :zone, :recording_id, :release_id, slot_ids: [] ])
    NativeListening::Capture.record!(listener: current_user, fields:, previous: @capture)
    head :no_content
  rescue NativeListening::Capture::Error => error
    render json: { error: error.message }, status: :unprocessable_entity
  end

  def prepare_program(input)
    @input = input
    @release = Release.where.not(catalog_verified_at: nil).find(input[:release_id]) if input[:release_id].present?
    @recording = Recording.find(input[:recording_id]) if input[:recording_id].present?
    if @release
      @slots = @release.catalog_track_slots.base_sequence.order(:medium, :position).includes(recording: :canonical_membership).to_a
      @layouts = NativeListening::SideLayout.for(@release, @slots)
    end
    @query = params[:q].to_s.strip.first(100)
    if @query.present? && !(@release || @recording)
      pattern = "%#{Recording.sanitize_sql_like(@query)}%"
      scopes = @capture ? [ Recording.all ] : [ Release.where.not(catalog_verified_at: nil), Recording.all ]
      @matches = scopes.flat_map do |scope|
        scope.where("title ILIKE ?", pattern).or(scope.where(id: CanonicalCatalog::Names.search_ids(scope.klass, pattern)))
          .order(:title, :id).limit(12).includes(:artists).to_a
      end
    end
  end
end

module PlaysReviewNavigation
  extend ActiveSupport::Concern

  REVIEW_ROUTES = %i[resolution_surface_path investigate_resolution_surface_path decide_resolution_surface_path attribute_surface_resolution_surface_path
    retrieve_contribution_resolution_surface_path search_publication_sources_resolution_surface_path contribution_resolution_surface_path prepare_contribution_resolution_surface_path submit_contribution_resolution_surface_path resume_contribution_resolution_surface_path
    defer_resolution_surface_path release_batch_resolution_surface_path confirm_release_batch_resolution_surface_path
    retain_configuration_resolution_surface_path select_reviewed_configuration_resolution_surface_path
    admit_adjacent_release_resolution_surface_path review_song_resolution_surface_path].freeze

  included do
    helper_method(*REVIEW_ROUTES, :plays_review_token, :plays_return_path)
  end

  REVIEW_ROUTES.each do |route|
    define_method(route) do |*args|
      options = args.extract_options!
      options = options.merge(plays_review: plays_review_token) if plays_review_token
      Rails.application.routes.url_helpers.public_send(route, *args, options)
    end
  end

  private

  def plays_review_token
    params[:plays_review] if plays_review_context
  end

  def plays_review_context
    return @plays_review_context if defined?(@plays_review_context)

    token = params[:plays_review]
    @plays_review_context = if token.is_a?(String) && token.bytesize <= 1600
      review = Rails.application.message_verifier(:plays_review).verified(token, purpose: current_user.id)
      review&.symbolize_keys
    end
  end

  def plays_return_path(confirmed: false)
    context = plays_review_context || (session[:plays_context]&.symbolize_keys unless confirmed)
    archive_path(**context.merge(restore: confirmed ? "resolved" : "1")) if context
  end
end

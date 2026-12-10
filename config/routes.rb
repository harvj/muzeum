Rails.application.routes.draw do
  get "application-shell", to: "application_shell#show", as: :application_shell
  get "guide", to: "guide#show"
  get "guide/concepts/:id", to: "guide#concept", as: :guide_concept
  get "site-art", to: "site_art#show"
  get "up" => "rails/health#show", as: :rails_health_check
  get "login", to: "sessions#login"
  resource :session, only: :destroy
  get "oidc/callback", to: "sessions#callback"
  resource :lastfm_account, only: :update
  resources :imports, only: :create
  get "archive", to: "home#show", as: :archive
  get "archive/plays/:id", to: "plays#show"
  post "archive/plays/:id/attribution", to: "plays#attribute", as: :attribute_archive_play
  resources :songs, only: %i[index show]
  resources :listening_captures, only: %i[new create edit update] do
    post :reverse, on: :member
  end
  patch "catalog/:kind/:id/names", to: "canonical_names#update", as: :canonical_names
  get "recordings/:id/identity", to: "recording_reviews#identity", as: :recording_identity
  post "recordings/:id/identity", to: "recording_reviews#reconcile"
  post "recordings/:id/identity/reverse", to: "recording_reviews#reverse", as: :reverse_recording_identity
  get "recordings/:id/description", to: "recording_reviews#description", as: :recording_description
  patch "recordings/:id/description", to: "recording_reviews#describe"
  delete "archive/plays/:id", to: "home#remove_play", as: :archive_play
  get "archive/summary", to: "home#summary", as: :archive_summary
  get "profiles/:profile", to: "public_profiles#show", as: :public_profile
  scope "profiles/:profile", as: :public_profile do
    %i[artists releases recordings].each do |section|
      resources section, only: %i[index show], controller: "canonical_library", defaults: { section: }
    end
  end
  get "dashboard", to: "home#updates", as: :dashboard_updates
  %i[artists releases recordings].each do |section|
    resources section, only: %i[index show], controller: "canonical_library", defaults: { section: } do
      post :import, on: :member
      get :musical_identity, on: :member, action: :edit_musical_identity
      patch :musical_identity, on: :member
      get :shared_musical_identity, on: :member, action: :edit_shared_musical_identity
      if section == :releases
        post :investigate_sides, on: :member
        post :retain_sides, on: :member
        patch :configuration, on: :member
        post :short_track_inference, on: :member
        patch :ranking, on: :member
        patch :track_listening, on: :member
        post :reclassify_edition_track, on: :member
      end
      patch :chronology, on: :member if section == :recordings
    end
  end
  get "resolution/releases/:id/edition-evidence", to: "canonical_library#edition_evidence",
    as: :release_edition_evidence, defaults: { section: :releases }
  post "resolution/releases/:id/investigate-history", to: "canonical_library#investigate_release_history",
    as: :investigate_release_history, defaults: { section: :releases }
  post "resolution/releases/:id/admit-edition-track", to: "canonical_library#admit_edition_track",
    as: :admit_edition_track_release, defaults: { section: :releases }
  resources :resolution_surfaces, path: "resolution", controller: "resolution_workspace", only: %i[index show] do
    post :search_publication_sources, on: :member
    get :contribution, on: :member
    post :retrieve_contribution, on: :member
    post :prepare_contribution, on: :member
    post :submit_contribution, on: :member
    post :resume_contribution, on: :member
    post :investigate, on: :member
    post :retain_configuration, on: :member
    post :select_reviewed_configuration, on: :member
    post :admit_adjacent_release, on: :member
    post :defer, on: :member
    post :decide, on: :member
    post :attribute_surface, on: :member
    get :independent_publication, on: :member
    post :retrieve_independent_publication, on: :member
    post :preview_independent_publication, on: :member
    post :confirm_independent_publication, on: :member
    post :review_song, on: :member
    get :release_batch, on: :member
    post :confirm_release_batch, on: :member
  end
  root "landing#show"
end

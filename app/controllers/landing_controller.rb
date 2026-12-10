class LandingController < ApplicationController
  skip_before_action :require_authentication

  def show
    @snapshot = PublicCatalogSnapshot.read
  end
end

class GuideController < ApplicationController
  skip_before_action :require_authentication

  def show
    @query = params[:q].to_s.strip.first(120)
    @category = params[:category].presence_in(Guide::Registry::CATEGORIES.map(&:id))
    @categories = Guide::Registry.search(@query, @category)
    @orientation = Guide::Registry::CONCEPTS.fetch("digital-music-shelf") if @query.blank? && !@category
  end

  def concept
    entry = Guide::Registry::CONCEPTS[params[:id]]
    return head :not_found unless entry

    render partial: "guide/context", locals: { concept: entry }
  end
end

class CanonicalNamesController < ApplicationController
  MODELS = { "artist" => Artist, "song" => Song, "recording" => Recording, "release" => Release }.freeze

  def update
    entity = MODELS.fetch(params[:kind]) { raise ActiveRecord::RecordNotFound }.find(params[:id])
    input = params.expect(canonical_name: [ :name, :locale, :kind, :source_url, :prefer, :preferred_name ])
    if input[:preferred_name].present?
      CanonicalCatalog::Names.prefer!(entity, listener: current_user, name: input[:preferred_name])
    else
      return head :forbidden unless current_user.managed_archive_grants.exists?

      CanonicalCatalog::Names.append!(entity, listener: current_user, name: input[:name], locale: input[:locale],
        kind: input[:kind], source_url: input[:source_url], prefer: input[:prefer] == "1")
    end
    redirect_to polymorphic_path(entity, anchor: "canonical-names"), notice: "Catalog names saved.", status: :see_other
  rescue ArgumentError => error
    redirect_to polymorphic_path(entity, anchor: "canonical-names"), alert: error.message, status: :see_other
  end
end

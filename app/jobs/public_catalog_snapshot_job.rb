class PublicCatalogSnapshotJob < ApplicationJob
  def perform
    PublicCatalogSnapshot.refresh!
  end
end

module GuideHelper
  def guide_reference(id, text = nil)
    concept = Guide::Registry::CONCEPTS.fetch(id)
    link_to text || concept.title, guide_path(anchor: concept.id), class: "utility-link",
      aria: { haspopup: "dialog" },
      data: { action: "guide-reference#open", url: guide_concept_path(concept.id), turbo_prefetch: false }
  end
end

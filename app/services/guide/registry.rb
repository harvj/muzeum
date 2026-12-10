module Guide
  module Registry
    Concept = Data.define(:id, :title, :text, :related)
    Category = Data.define(:id, :title, :concepts)

    CATEGORIES = YAML.safe_load_file(Rails.root.join("config/guide.yml")).map do |id, entry|
      concepts = entry.fetch("concepts").map do |slug, definition|
        Concept.new(slug, *definition.values_at("title", "text", "related"))
      end.freeze
      Category.new(id, entry.fetch("title"), concepts)
    end.freeze
    CONCEPTS = CATEGORIES.flat_map(&:concepts).index_by(&:id).freeze

    def self.search(query, category)
      terms = query.downcase.split
      CATEGORIES.filter_map do |group|
        next if category.present? && category != group.id

        concepts = group.concepts.select do |concept|
          text = "#{concept.title} #{concept.text}".downcase
          terms.all? { |term| text.include?(term) }
        end
        Category.new(group.id, group.title, concepts) if concepts.any?
      end
    end
  end
end

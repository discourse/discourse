# frozen_string_literal: true

module ::Documentation
  module Initializers
    class PreloadDocumentationIndexes < Initializer
      def apply
        plugin.register_modifier(:site_all_categories_cache_query) do |query|
          # sometimes the association is not loaded yet
          if SiteSetting.documentation_enabled &&
               Category.reflect_on_association(:doc_categories_index)
            query =
              query.includes(
                doc_categories_index: {
                  index_topic: :shared_draft,
                  sidebar_sections: {
                    sidebar_links: {
                      topic: %i[category shared_draft],
                    },
                  },
                },
              )
          end

          query
        end
      end
    end
  end
end

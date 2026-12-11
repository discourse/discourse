# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    module DataForm
      module Individual
        class << self
          def wrap(item_schema) = item_schema

          def pagination_links = {}
        end
      end

      module Collection
        class << self
          def wrap(item_schema) = { "type" => "array", "items" => item_schema }

          def pagination_links
            { "prev" => { "type" => %w[string null] }, "next" => { "type" => %w[string null] } }
          end
        end
      end

      module Nullable
        class << self
          def wrap(item_schema) = { "oneOf" => [item_schema, { "type" => "null" }] }

          def pagination_links = {}
        end
      end

      class << self
        def for_relationship(declaration) = declaration.to_many? ? Collection : Nullable
      end
    end
  end
end

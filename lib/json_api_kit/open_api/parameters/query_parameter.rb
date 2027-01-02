# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    class Parameters
      module QueryParameter
        class << self
          def scalar(name, schema)
            { "name" => name, "in" => "query", "schema" => schema }
          end

          def csv(name, enum: nil)
            array(name, items: { "type" => "string", "enum" => enum }.compact, explode: false)
          end

          def repeated(name, min_items:)
            array(name, items: { "type" => "string" }, explode: true, min_items:)
          end

          private

          def array(name, items:, explode:, min_items: nil)
            {
              "name" => name,
              "in" => "query",
              "style" => "form",
              "explode" => explode,
              "schema" => { "type" => "array", "items" => items, "minItems" => min_items }.compact,
            }
          end
        end
      end
    end
  end
end

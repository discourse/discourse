# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    class Parameters
      class Page
        def initialize(surface, glossary:)
          @surface = surface
          @glossary = glossary
        end

        def to_a
          [
            QueryParameter.scalar(
              page_name("size"),
              "type" => "integer",
              "minimum" => 1,
              "maximum" => surface.page_limits.max,
              "default" => surface.page_limits.size,
            ),
            QueryParameter.scalar(page_name("after"), "type" => "string"),
            QueryParameter.scalar(page_name("before"), "type" => "string"),
            QueryParameter.scalar(page_name("item_cursors"), "type" => "boolean"),
            *anchor_window_parameters,
          ]
        end

        private

        attr_reader :surface, :glossary

        def anchor_window_parameters
          return [] if surface.anchors.empty?

          [
            QueryParameter.scalar(page_name("before_size"), "type" => "integer", "minimum" => 0),
            QueryParameter.scalar(page_name("after_size"), "type" => "integer", "minimum" => 0),
            QueryParameter.scalar(page_name("include_anchor"), "type" => "boolean"),
            *surface.anchors.sort.map do |anchor|
              QueryParameter.scalar("page[#{anchor_key}][#{anchor}]", "type" => "string")
            end,
          ]
        end

        def anchor_key = @anchor_key ||= glossary.unscoped_member(declared: "anchor")

        def page_name(declared) = "page[#{glossary.unscoped_member(declared:)}]"
      end
    end
  end
end

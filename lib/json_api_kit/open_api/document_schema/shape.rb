# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    class DocumentSchema
      class Shape < Data.define(:role, :form, :representation, :link_policy)
        module Resource
          class << self
            def item_ref(resource_schema) = resource_schema.resource_ref

            def included_resources(surface) = surface.included_resources
          end
        end

        module Linkage
          class << self
            def item_ref(resource_schema) = resource_schema.identifier_ref

            def included_resources(_surface) = []
          end
        end

        module AddressableLinks
          class << self
            def links?(surface) = surface.addressable?
          end
        end

        module AlwaysLinks
          class << self
            def links?(_surface) = true
          end
        end

        SHAPES = {
          JsonApiKit::Document::Individual =>
            new(
              role: "Document",
              form: DataForm::Individual,
              representation: Resource,
              link_policy: AddressableLinks,
            ),
          JsonApiKit::Document::Collection =>
            new(
              role: "CollectionDocument",
              form: DataForm::Collection,
              representation: Resource,
              link_policy: AlwaysLinks,
            ),
          JsonApiKit::Document::RelatedResource =>
            new(
              role: "RelatedDocument",
              form: DataForm::Nullable,
              representation: Resource,
              link_policy: AlwaysLinks,
            ),
          JsonApiKit::Document::Relationship =>
            new(
              role: "ToManyLinkageDocument",
              form: DataForm::Collection,
              representation: Linkage,
              link_policy: AlwaysLinks,
            ),
          JsonApiKit::Document::Relationship::ToOne =>
            new(
              role: "ToOneLinkageDocument",
              form: DataForm::Nullable,
              representation: Linkage,
              link_policy: AlwaysLinks,
            ),
        }.freeze
        private_constant :SHAPES

        class << self
          def for(document_class)
            SHAPES.fetch(document_class) do
              raise ArgumentError, "unsupported document #{document_class}."
            end
          end
        end

        delegate :included_resources, to: :representation
        delegate :links?, to: :link_policy

        def data_schema(resource_schema) = form.wrap(representation.item_ref(resource_schema))

        def link_properties(self_link_ref) =
          { "self" => self_link_ref }.merge(form.pagination_links)
      end
    end
  end
end

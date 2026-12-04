# frozen_string_literal: true

module JsonApiKit
  class Document
    class RelationshipObject
      delegate :pages, :filtering, to: :linkage, private: true
      delegate :urls, :glossary, to: :client, private: true

      def initialize(linkage, client:, owner:, name:)
        @linkage = linkage
        @client = client
        @owner = owner
        @name = name
      end

      def to_h = links.then { it.empty? ? { data: } : { data:, links: it } }

      private

      attr_reader :linkage, :client, :owner, :name

      def data = linkage.collapse { identifier(it) }

      def identifier(record)
        ResourceIdentifier.new(record, glossary:).to_h
      end

      def links
        RecordAddress.for(owner, urls:).relationship_links(
          name,
          parameters: link_parameters,
          pages:,
        )
      end

      def link_parameters
        @link_parameters ||= {
          filter: filtering.transform_keys { it.member_name(glossary) },
        }.compact_blank
      end
    end
  end
end

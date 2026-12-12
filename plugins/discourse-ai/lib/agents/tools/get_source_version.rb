# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetSourceVersion < RepositoryReadTool
        def self.name
          "discourse_get_source_version"
        end

        def self.translation_key
          "get_source_version"
        end

        def self.signature
          signature_with_schema(
            description: "Get the site's version and the revision used by repository source reads.",
            parameters: [],
          )
        end

        def invoke
          { source: RepositorySource.version(guardian: repository_guardian) }
        rescue RepositorySource::Error => error
          repository_error(error)
        rescue Discourse::InvalidAccess
          repository_read_failure
        end
      end
    end
  end
end

# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetCurrentUser < RequesterOwnedReadTool
        def self.name
          "discourse_get_current_user"
        end

        def self.translation_key
          "get_current_user"
        end

        def self.signature
          signature_with_schema(
            description: "Get the identity of the person requesting this reply.",
            parameters: [],
          )
        end

        def invoke
          user = requester_guardian!.user
          {
            id: user.id,
            username: user.username,
            name: user.name,
            trust_level: user.trust_level,
            admin: user.admin?,
            moderator: user.moderator?,
          }
        rescue Discourse::InvalidAccess
          private_read_error
        end
      end
    end
  end
end

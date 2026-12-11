# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class UnsilenceUser < ClearUserRestrictionTool
        def self.name
          "discourse_unsilence_user"
        end

        def self.translation_key
          "unsilence_user"
        end

        def self.description
          "Remove a user silence after staff approval."
        end

        def self.operation
          :unsilence
        end
      end
    end
  end
end

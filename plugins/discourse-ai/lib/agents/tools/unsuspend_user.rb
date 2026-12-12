# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class UnsuspendUser < ClearUserRestrictionTool
        def self.name
          "discourse_unsuspend_user"
        end

        def self.translation_key
          "unsuspend_user"
        end

        def self.description
          "Remove a user suspension after staff approval."
        end

        def self.operation
          :unsuspend
        end
      end
    end
  end
end

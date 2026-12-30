# frozen_string_literal: true

module DiscourseAssign
  module UserOptionExtension
    extend ActiveSupport::Concern

    prepended do
      enum :notification_level_when_assigned,
           { do_nothing: 1, track_topic: 2, watch_topic: 3 },
           suffix: "when_assigned"

      # NULL means the user hasn't chosen, so the `assign_mailer` site setting applies
      enum :email_level_when_assigned,
           { never: 0, different_users: 1, always: 2 },
           scopes: false,
           instance_methods: false
    end
  end
end

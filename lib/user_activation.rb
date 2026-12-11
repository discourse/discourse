# frozen_string_literal: true

class UserActivation
  ACTIONS = %w[activate approve activate_and_approve deactivate].freeze

  def self.change(guardian, user, action:, context: {})
    raise Discourse::InvalidParameters.new(:action) if ACTIONS.exclude?(action)

    completed = action == "activate_and_approve" ? %w[activate approve] : [action]
    User.transaction do
      completed.each do |step|
        case step
        when "activate"
          UserActivator.activate(guardian, user)
        when "approve"
          UserApprover.approve(guardian, user)
        when "deactivate"
          UserDeactivator.deactivate(guardian, user, context:)
        end
      end
    end
    completed
  end
end

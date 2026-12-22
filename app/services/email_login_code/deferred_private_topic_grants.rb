# frozen_string_literal: true

module EmailLoginCode::DeferredPrivateTopicGrants
  private

  def verified_primary_email_for_active_user?(existing_user:, params:)
    existing_user&.active? && existing_user.email == params.email
  end

  def complete_private_topic_grants_for_verified_email(existing_user:, params:, except_invite: nil)
    existing_user.with_lock do
      if verified_primary_email_for_active_user?(existing_user:, params:)
        Invite.complete_private_topic_grants_for(
          existing_user,
          email_verified: true,
          except_invite:,
        )
      end
    end
  end
end

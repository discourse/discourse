# frozen_string_literal: true

# Site archival is a policy state (site_archived setting), orthogonal to the
# operational readonly stack. When archived, non-GET requests are blocked with
# Discourse::SiteArchived unless the action is declared with
# `allow_when_archived` or `allow_in_readonly_mode`. Archived is meant to be
# at least as permissive as readonly, so readonly exemptions carry over.
# Reads are always permitted.
#
# Controllers that should be fully exempt (e.g. AdminController) can
# `skip_before_action :block_if_archived`.
module ArchivedSiteMixin
  module ClassMethods
    def actions_allowed_when_archived
      @actions_allowed_when_archived ||= []
    end

    def allow_when_archived(*actions)
      actions_allowed_when_archived.concat(actions.map(&:to_sym))
    end

    def allowed_when_archived?(action)
      actions_allowed_when_archived.include?(action.to_sym)
    end
  end

  def block_if_archived
    return if request.get? || request.head?
    return unless SiteSetting.site_archived
    return if self.class.allowed_when_archived?(action_name)
    return if self.class.allowed_in_readonly_mode?(action_name)
    raise Discourse::SiteArchived
  end

  def self.included(base)
    base.extend(ClassMethods)
  end
end

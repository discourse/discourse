# frozen_string_literal: true

# Spike: what a feature's Overview tab shows. Only a
# feature with runtime state (numbers or setup steps, not just settings) has
# one. Its summary is a class whose `#as_json` returns the shared parts the
# Overview renders, each optional:
#
#   status:    { state: "on" | "off" | "needs_setup" | "error", label: }
#   facts:     [{ label:, value:, copy: }]
#   numbers:   [{ heading:, items: [{ label:, value:, formatted:, url: }] }]
#   checklist: [{ label:, complete:, url: }]
#   activity:  { items: [{ label:, at:, url: }], url: }
#   links:     [{ label:, url: }]
#
# A feature with `stats: true` (admin_features.yml) shows the `numbers` of its
# summary above the cards of its page (/admin/features/:feature).
#
# Moderators see a summary only where they can see the feature (`moderator`).
module AdminFeatureSummaries
  CORE = {
    "mcp-server" => "AdminFeatureSummaries::McpServer",
    "backups" => "AdminFeatureSummaries::Backups",
    "problem-checks" => "AdminFeatureSummaries::ProblemChecks",
  }

  # Plugins register theirs with `register_admin_feature_summary`. A
  # disabled plugin's feature still has one: it says the feature is off.
  def self.register(feature, class_name)
    plugin_summaries[feature.to_s] = class_name
  end

  def self.unregister(feature)
    plugin_summaries.delete(feature.to_s)
  end

  def self.features
    CORE.keys + plugin_summaries.keys
  end

  # The features whose Overview moderators see; the admin navigation shows
  # them the Overview tab from this list (registry.json).
  def self.moderator_features
    features.select { summary_class(_1).moderator? }
  end

  # The summary of `feature` for `guardian`'s user, or nil when there's none
  # they can see.
  def self.for(feature, guardian)
    summary = summary_class(feature)
    return if !summary

    summary.new(guardian) if guardian.is_admin? || (guardian.is_moderator? && summary.moderator?)
  end

  def self.summary_class(feature)
    (CORE[feature.to_s] || plugin_summaries[feature.to_s])&.constantize
  end
  private_class_method :summary_class

  def self.plugin_summaries
    @plugin_summaries ||= {}
  end
  private_class_method :plugin_summaries

  class Base
    def self.moderator? = false

    attr_reader :guardian

    def initialize(guardian)
      @guardian = guardian
    end

    private

    def t(key, **opts)
      I18n.t("admin_feature_summaries.#{key}", **opts)
    end
  end
end

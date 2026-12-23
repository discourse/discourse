# frozen_string_literal: true

# Spike: the features (or tabs of one, as `feature/tab`) that are switched off,
# or that nothing on the site uses yet, for Explore. The order is random but
# the same for everyone until the next Sunday (UTC); a feature that's taken
# into use leaves the others where they are.
module AdminUnusedFeatures
  # In use once there is a record.
  RECORDS = {
    "api-keys" => "ApiKey",
    "blog" => "Blog::Instance",
    "boards" => "Boards::Board",
    "composer/form-templates" => "FormTemplate",
    "concepts" => "InferredConcept",
    "embed-on-your-site" => "EmbeddableHost",
    "tags" => "Tag",
    "topic-voting" => "DiscourseTopicVoting::CategorySetting",
    "user-fields" => "UserField",
    "watched-words" => "WatchedWord",
    "webhooks" => "WebHook",
    "workflows" => "DiscourseWorkflows::Workflow",
  }

  def self.this_week(date = Time.now.utc.to_date)
    sunday = date.beginning_of_week(:sunday)
    ids.sort_by { |id| Digest::SHA256.hexdigest("#{sunday}/#{id}") }
  end

  def self.ids
    AdminFeatureData
      .as_json
      .dig("adminIa", "features")
      .flat_map do |feature|
        item = feature["item"]
        next [] if item["shortcut"]

        tabs = feature["tabs"] || []
        # Some features have an upcoming change for a switch, on their first tab.
        switch = item["toggleSetting"] || tabs.first&.dig("upcomingChange")
        next [item["id"]] if off?(switch) || unused?(item["id"])

        tabs.filter_map do |tab|
          id = "#{item["id"]}/#{tab["id"]}"
          id if off?(tab["toggleSetting"]) || unused?(id)
        end
      end
  end

  def self.off?(setting)
    setting.present? && SiteSetting.has_setting?(setting) && !SiteSetting.get(setting)
  end

  def self.unused?(id)
    return !solved_used? if id == "solved"
    return Group.where(automatic: false).none? if id == "groups"

    RECORDS[id]&.safe_constantize&.none? || false
  end

  def self.solved_used?
    SiteSetting.allow_solved_on_all_topics || SiteSetting.enable_solved_tags.present? ||
      DiscourseSolved::CategorySetting.exists?(enable_accepted_answers: true)
  end
  private_class_method :off?, :unused?, :solved_used?
end

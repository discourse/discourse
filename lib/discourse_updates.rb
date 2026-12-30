# frozen_string_literal: true

module DiscourseUpdates
  class << self
    def check_version
      attrs = {
        installed_version: Discourse::VERSION::STRING,
        installed_sha: (Discourse.git_version == "unknown" ? nil : Discourse.git_version),
        installed_describe: Discourse.full_version,
        git_branch: Discourse.git_branch,
        updated_at: updated_at,
      }

      unless updated_at.nil?
        attrs.merge!(
          latest_version: latest_version,
          latest_pretty_version: latest_pretty_version,
          latest_sha: latest_sha,
          missing_versions_count: missing_versions_count,
        )
      end

      version_info = DiscourseVersionCheck.new(attrs)

      # replace -commit_count with +commit_count
      if version_info.installed_describe =~ /-(\d+)-/
        version_info.installed_describe =
          version_info.installed_describe.gsub(/-(\d+)-.*/) { " +#{Regexp.last_match(1)}" }
      end

      if SiteSetting.version_checks?
        is_stale_data =
          (
            version_info.missing_versions_count == 0 &&
              version_info.latest_version != version_info.installed_version
          ) ||
            (
              version_info.missing_versions_count != 0 &&
                version_info.latest_version == version_info.installed_version
            )

        # Handle cases when version check data is old so we report something that makes sense
        if version_info.updated_at.nil? || last_installed_version != Discourse::VERSION::STRING || # never performed a version check # updated since the last version check
             is_stale_data
          Jobs.enqueue(:call_discourse_hub, all_sites: true)
          version_info.version_check_pending = true

          version_info.missing_versions_count = 0 unless version_info.updated_at.nil?
        end

        version_info.stale_data =
          version_info.version_check_pending || (updated_at && updated_at < 48.hours.ago) ||
            is_stale_data
      end

      version_info
    end

    # last_installed_version is the installed version at the time of the last version check
    def last_installed_version
      Discourse.redis.get last_installed_version_key
    end

    def last_installed_version=(arg)
      Discourse.redis.set(last_installed_version_key, arg)
    end

    def latest_version
      Discourse.redis.get latest_version_key
    end

    def latest_version=(arg)
      Discourse.redis.set(latest_version_key, arg)
    end

    def latest_pretty_version
      Discourse.redis.get latest_pretty_version_key
    end

    def latest_pretty_version=(arg)
      Discourse.redis.set(latest_pretty_version_key, arg)
    end

    def latest_sha
      Discourse.redis.get latest_sha_key
    end

    def latest_sha=(arg)
      Discourse.redis.set(latest_sha_key, arg)
    end

    def missing_versions_count
      Discourse.redis.get(missing_versions_count_key).try(:to_i)
    end

    def missing_versions_count=(arg)
      Discourse.redis.set(missing_versions_count_key, arg)
    end

    def updated_at
      t = Discourse.redis.get(updated_at_key)
      t ? Time.zone.parse(t) : nil
    end

    def updated_at=(time_with_zone)
      Discourse.redis.set updated_at_key, time_with_zone.as_json
    end

    def missing_versions=(versions)
      # delete previous list from redis
      prev_keys = Discourse.redis.lrange(missing_versions_list_key, 0, 4)
      if prev_keys
        Discourse.redis.del prev_keys
        Discourse.redis.del(missing_versions_list_key)
      end

      if versions.present?
        # store the list in redis
        version_keys = []
        versions[0, 5].each do |v|
          key = "#{missing_versions_key_prefix}:#{v["version"]}"
          Discourse.redis.mapped_hmset key, v.slice("version", "notes")
          version_keys << key
        end
        Discourse.redis.rpush missing_versions_list_key, version_keys
      end

      versions || []
    end

    def missing_versions
      keys = Discourse.redis.lrange(missing_versions_list_key, 0, 4) # max of 5 versions
      keys.present? ? keys.map { |k| Discourse.redis.hgetall(k) } : []
    end

    def current_version
      last_installed_version || Discourse::VERSION::STRING
    end

    def new_features(force_refresh: false)
      update_new_features if force_refresh

      entries =
        begin
          JSON.parse(Discourse.redis.get(new_features_key))
        rescue StandardError
          nil
        end
      return [] if entries.blank?

      entries.select! do |item|
        valid_version =
          item["discourse_version"].nil? ||
            Discourse.has_needed_version?(current_version, item["discourse_version"]) ||
            GitUtils.has_commit?(item["discourse_version"])

        valid_plugin_name =
          item["plugin_name"].blank? || Discourse.plugins_by_name[item["plugin_name"]].present?

        valid_version && valid_plugin_name
      rescue StandardError
        false
      end

      entries.sort_by { |item| Time.zone.parse(item["created_at"]).to_i }.reverse
    end

    def update_new_features(response_json = nil)
      response_json ||= new_features_response_json
      Discourse.redis.set(new_features_key, response_json)

      # Derived on write rather than on read: computing it filters the feed,
      # which can shell out to git once per entry.
      refresh_latest_new_feature_created_at!
    end

    def new_features_response_json
      response = FinalDestination::HTTP.get_response(URI(new_features_full_endpoint_url))
      unless response.code.to_i == 200
        raise FinalDestination::HTTPError.new("HTTP #{response.code}", status: response.code.to_i)
      end
      response.body
    end

    # The Permanent entries the daily notification covers. notify_at is when an
    # entry became worth notifying about; unread_at is the date the What's New
    # page uses for it, so an entry an admin already saw there is skipped.
    def notifiable_feature_dates(new_features)
      merge_new_features_with_upcoming_changes(new_features, permanent_only: true).map do |entry|
        unread_at = latest_feature_unread_at([entry])
        setting_name = entry[:upcoming_change_setting_name].to_s
        permanent_at =
          if setting_name.present? && SiteSetting.has_setting?(setting_name)
            UpcomingChanges.current_statuses.dig(setting_name, :changed_at)
          end
        { notify_at: [unread_at, permanent_at].compact.max, unread_at: }
      end
    end

    def unseen_notifiable_feature?(user_id, dates)
      last_viewed = get_last_viewed_feature_date(user_id)
      last_seen = new_features_last_seen(user_id)
      # Compare whole seconds, since Redis stores these times as strings.
      dates.any? do |date|
        (last_viewed.nil? || date[:notify_at].to_i > last_viewed.to_i) &&
          (last_seen.nil? || date[:unread_at].to_i > last_seen.to_i)
      end
    end

    def merge_new_features_with_upcoming_changes(new_features, permanent_only: false)
      upcoming_changes =
        if permanent_only
          UpcomingChanges.permanent_upcoming_changes
        else
          UpcomingChanges.whats_new_upcoming_changes
        end
      changes_by_name = upcoming_changes.index_by { |change| change[:setting].to_s }
      statuses = changes_by_name.empty? ? {} : UpcomingChanges.current_statuses
      # Wait for the transition to be recorded, so an admin can't see or be
      # marked as having seen an entry before its date is known.
      changes_by_name.select! do |setting_name, _change|
        status = statuses[setting_name] || {}
        next false if permanent_only && status[:status] != "permanent"
        status[:legacy_permanent] || status[:whats_new_at]
      end
      linked_changes = Set.new

      new_features.reject! do |feature|
        setting_name = feature[:upcoming_change_setting_name].to_s
        next false if setting_name.blank?

        eligible = changes_by_name.key?(setting_name) || retired_permanent_change?(setting_name)
        !eligible || !linked_changes.add?(setting_name)
      end

      return new_features if changes_by_name.empty?

      changes_by_name.each do |setting_name, change|
        next if linked_changes.include?(setting_name)

        status = statuses[setting_name] || {}
        date_key = status[:legacy_permanent] ? :changed_at : :whats_new_at
        released_at = status[date_key]

        new_features << {
          title: change[:humanized_name],
          description: change[:description],
          link: change[:upcoming_change][:learn_more_url],
          created_at: released_at,
          updated_at: released_at,
          released_at: released_at,
          screenshot_url: change.dig(:upcoming_change, :image, :url),
          upcoming_change_setting_name: change[:setting],
        }
      end

      new_features
        .sort_by do |item|
          if item[:created_at].is_a?(String)
            Time.zone.parse(item[:created_at]).to_i
          else
            item[:created_at].to_i
          end
        end
        .reverse
    end

    def has_unseen_features?(user_id)
      latest_ts = latest_new_feature_created_at
      if latest_ts.nil?
        enqueue_latest_new_feature_created_at_refresh
        return false
      end

      last_seen = new_features_last_seen(user_id)
      return true if last_seen.nil?

      latest_ts.to_i > last_seen.to_i
    end

    # Read-only on purpose. Deriving this value filters the feed, which can shell
    # out to git once per entry, so it is only ever computed in the background by
    # `refresh_latest_new_feature_created_at!`. A missing value means "nothing to
    # show yet", not "compute it now".
    def latest_new_feature_created_at
      cached = Discourse.redis.get(latest_new_feature_created_at_key)
      cached.present? ? Time.zone.parse(cached) : nil
    end

    # Must only be called from a background job, never while serving a request.
    def refresh_latest_new_feature_created_at!
      entries =
        merge_new_features_with_upcoming_changes(
          new_features&.map { |item| item.symbolize_keys } || [],
        )

      latest_at = latest_feature_unread_at(entries)
      if latest_at.nil?
        clear_latest_new_feature_created_at_cache
        return nil
      end

      Discourse.redis.set(latest_new_feature_created_at_key, latest_at.iso8601)
      latest_at
    end

    def clear_latest_new_feature_created_at_cache
      Discourse.redis.del(latest_new_feature_created_at_key)
    rescue Redis::CannotConnectError
    end

    # Nothing recomputes the timestamp between the daily job runs, so anything
    # that invalidates it (a deploy, an upcoming change changing status) queues a
    # refresh. Throttled because callers can be hit by every request.
    def enqueue_latest_new_feature_created_at_refresh
      return if !Discourse.redis.set(refresh_latest_new_feature_lock_key, 1, ex: 1.minute, nx: true)
      Jobs.enqueue(:refresh_latest_new_feature)
    rescue Redis::CannotConnectError
    end

    def new_features_last_seen(user_id)
      last_seen = Discourse.redis.get new_features_last_seen_key(user_id)
      return nil if last_seen.blank?
      Time.zone.parse(last_seen)
    end

    def mark_new_features_as_seen(user_id, entries: nil)
      entries ||=
        merge_new_features_with_upcoming_changes(
          new_features&.map { |item| item.symbolize_keys } || [],
        )
      last_seen = latest_feature_unread_at(entries)
      return nil if last_seen.nil?

      Discourse.redis.set(new_features_last_seen_key(user_id), last_seen.iso8601)
    end

    def get_last_viewed_feature_date(user_id)
      date = Discourse.redis.hget(last_viewed_feature_dates_for_users_key, user_id.to_s)
      return if date.blank?
      Time.zone.parse(date)
    end

    def bump_last_viewed_feature_date(user_id, feature_date)
      Discourse.redis.hset(last_viewed_feature_dates_for_users_key, user_id.to_s, feature_date.to_s)
    end

    def clean_state
      Discourse.redis.del(
        last_installed_version_key,
        latest_version_key,
        latest_pretty_version_key,
        latest_sha_key,
        missing_versions_count_key,
        updated_at_key,
        missing_versions_list_key,
        new_features_key,
        last_viewed_feature_dates_for_users_key,
        latest_new_feature_created_at_key,
        refresh_latest_new_feature_lock_key,
        *Discourse.redis.keys("#{missing_versions_key_prefix}*"),
        *Discourse.redis.keys(new_features_last_seen_key("*")),
      )
    end

    def new_features_full_endpoint_url
      "#{new_features_endpoint}#{new_features_endpoint_query_params}"
    end

    def new_features_endpoint
      return "https://meta.discourse.org/new-features.json" if Rails.env.production?
      ENV["DISCOURSE_NEW_FEATURES_ENDPOINT"] || "http://localhost:3000/new-features.json"
    end

    # We no longer delete new features on Meta, so we need to filter out old ones.
    # Maybe in future we can show even older ones in a separate Archived tab.
    def new_features_endpoint_query_params
      "?released_after=#{5.months.ago.end_of_month.to_date}"
    end

    private

    def latest_feature_unread_at(entries)
      entries
        .filter_map do |entry|
          item = entry.with_indifferent_access
          created_at = item[:created_at]
          created_at = Time.zone.parse(created_at) if created_at.is_a?(String)

          setting_name = item[:upcoming_change_setting_name].to_s
          next created_at if setting_name.blank? || !SiteSetting.has_setting?(setting_name)

          # An authored entry can predate the site's first chance to see it.
          visible_at = UpcomingChanges.current_statuses.dig(setting_name, :whats_new_at)
          [created_at, visible_at].compact.max
        end
        .max
    end

    def retired_permanent_change?(setting_name)
      return false if SiteSetting.has_setting?(setting_name)

      # Older permanent status events have no recorded display state.
      status = UpcomingChanges.current_statuses[setting_name]
      status&.dig(:status) == "permanent" && status[:was_conditionally_displayed] != false
    end

    def last_installed_version_key
      "last_installed_version"
    end

    def latest_version_key
      "discourse_latest_version"
    end

    def latest_pretty_version_key
      "discourse_latest_pretty_version"
    end

    def latest_sha_key
      "discourse_latest_sha"
    end

    def missing_versions_count_key
      "missing_versions_count"
    end

    def updated_at_key
      "last_version_check_at"
    end

    def missing_versions_list_key
      "missing_versions"
    end

    def missing_versions_key_prefix
      "missing_version"
    end

    def new_features_key
      "new_features"
    end

    def new_features_last_seen_key(user_id)
      "new_features_last_seen_user_#{user_id}"
    end

    def latest_new_feature_created_at_key
      "latest_new_feature_created_at"
    end

    def refresh_latest_new_feature_lock_key
      "refresh_latest_new_feature_lock"
    end

    def last_viewed_feature_dates_for_users_key
      "last_viewed_feature_dates_for_users_hash"
    end
  end
end

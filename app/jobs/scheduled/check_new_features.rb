# frozen_string_literal: true

module Jobs
  class CheckNewFeatures < ::Jobs::Scheduled
    every 1.day

    def execute(args)
      admin_ids = User.human_users.where(admin: true).pluck(:id)

      # Before we download the latest list from Meta:
      #
      # - Some admins have no "last time I looked at new features" stored yet.
      # - If we already have at least one new-feature item saved for this site,
      #   set that stored time for them to the newest thing we know about,
      #   including permanent upcoming changes (those might be newer than the
      #   saved Meta list).
      # - If we have no saved Meta items yet, do not set that time here. Only an
      #   upcoming change might exist; setting the time from that alone would
      #   make us think they are already up to date and we would skip sending the
      #   new-features notification.
      new_features_from_feed = DiscourseUpdates.new_features
      if new_features_from_feed.present?
        prev_most_recent_at = latest_notify_at(notifiable_feature_dates)
        if prev_most_recent_at
          admin_ids.each do |admin_id|
            if DiscourseUpdates.get_last_viewed_feature_date(admin_id).blank?
              DiscourseUpdates.bump_last_viewed_feature_date(admin_id, prev_most_recent_at)
            end
          end
        end
      end

      # This memoization may seem pointless, but it actually avoids us hitting
      # Meta repeatedly and getting rate-limited when this job is ran on a
      # multisite cluster.
      #
      # In multisite, the `execute` method (of the same instance) is called for
      # every site in the cluster.
      @new_features_json ||= DiscourseUpdates.new_features_response_json
      DiscourseUpdates.update_new_features(@new_features_json)

      # After the download is saved:
      #
      # - Notify an admin when an entry is newer than their stored "last
      #   notified" time and they haven't already seen it on the What's New page,
      #   for example as a Beta change that has since become Permanent.
      # - Then move their stored time up to the newest entry.
      dates = notifiable_feature_dates
      most_recent_at = latest_notify_at(dates)
      return if most_recent_at.nil?

      # On brand new sites (< 1h old), seed every admin's last viewed date to
      # the newest item so they don't get a back-catalog notification covering
      # features that pre-date the site. Genuinely new features arriving later
      # will still notify normally.
      if Migration::Helpers.new_site? && !Rails.env.development?
        admin_ids.each do |admin_id|
          DiscourseUpdates.bump_last_viewed_feature_date(admin_id, most_recent_at)
        end
        return
      end

      admin_ids.each do |admin_id|
        if DiscourseUpdates.unseen_notifiable_feature?(admin_id, dates)
          Notification.consolidate_or_create!(
            user_id: admin_id,
            notification_type: Notification.types[:new_features],
            data: {
            },
          )
        end

        last_viewed = DiscourseUpdates.get_last_viewed_feature_date(admin_id)
        if last_viewed.nil? || last_viewed.to_i < most_recent_at.to_i
          DiscourseUpdates.bump_last_viewed_feature_date(admin_id, most_recent_at)
        end
      end
    end

    private

    def notifiable_feature_dates
      DiscourseUpdates.notifiable_feature_dates(
        DiscourseUpdates.new_features&.map { |item| item.symbolize_keys } || [],
      )
    end

    def latest_notify_at(dates)
      dates.map { |date| date[:notify_at] }.max
    end
  end
end

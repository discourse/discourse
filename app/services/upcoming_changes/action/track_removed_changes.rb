# frozen_string_literal: true

# Intended to be called from UpcomingChanges::Track service,
# not standalone.
#
# Lookup any event_type: added (0) events and compare with removed (1) events
#   * If there are any added that are no longer in SiteSetting.upcoming_change_site_settings
#     with no corresponding removed (1) event, create a removed event for them and clean up
#     any admin notifications referencing those removed changes.
#
# We do not need to notify admins about removed changes.
class UpcomingChanges::Action::TrackRemovedChanges < Service::ActionBase
  # Every admin user that are not bots
  option :all_admins

  def call
    removed_changes =
      previously_added_changes.reject do |change_name|
        SiteSetting.upcoming_change_site_settings.include?(change_name) ||
          previously_removed_changes.include?(change_name)
      end

    return [] if removed_changes.empty?

    affected_user_ids = []

    UpcomingChangeEvent.transaction do
      removed_changes.each do |change_name|
        UpcomingChangeEvent.create!(event_type: :removed, upcoming_change_name: change_name)
      end

      affected_user_ids = cleanup_notifications(removed_changes)
    end

    if affected_user_ids.any?
      User.where(id: affected_user_ids).find_each(&:publish_notifications_state)
    end

    removed_changes
  end

  private

  def previously_added_changes
    @previously_added_changes ||=
      UpcomingChangeEvent.added.pluck(:upcoming_change_name).uniq.map(&:to_sym)
  end

  def previously_removed_changes
    @previously_removed_changes ||=
      UpcomingChangeEvent.removed.pluck(:upcoming_change_name).uniq.map(&:to_sym)
  end

  def upcoming_change_notification_types
    [
      Notification.types[:upcoming_change_available],
      Notification.types[:upcoming_change_automatically_promoted],
    ]
  end

  def cleanup_notifications(removed_changes)
    admin_ids = all_admins.respond_to?(:pluck) ? all_admins.pluck(:id) : all_admins.map(&:id)
    return [] if admin_ids.empty?

    removed_names = removed_changes.map(&:to_s).to_set
    ids_to_delete = []
    affected_user_ids = Set.new

    Notification
      .where(user_id: admin_ids, notification_type: upcoming_change_notification_types)
      .find_each do |notification|
        parsed_data = parse_notification_data(notification.data)
        next if parsed_data.nil?

        names =
          Array.wrap(
            parsed_data["upcoming_change_names"] || parsed_data["upcoming_change_name"],
          ).map(&:to_s)
        next if names.empty? || names.none? { |name| removed_names.include?(name) }

        affected_user_ids << notification.user_id

        kept_indices = names.each_index.reject { |index| removed_names.include?(names[index]) }
        if kept_indices.empty?
          ids_to_delete << notification.id
        else
          updated_data = build_pruned_notification_data(parsed_data, names, kept_indices)
          notification.update_columns(data: updated_data.to_json, updated_at: Time.zone.now)
        end
      end

    if ids_to_delete.any?
      ShelvedNotification.where(notification_id: ids_to_delete).delete_all
      Notification.where(id: ids_to_delete).delete_all
    end

    affected_user_ids.to_a
  end

  def parse_notification_data(data)
    parsed = JSON.parse(data)
    parsed if parsed.is_a?(Hash)
  rescue JSON::ParserError, TypeError
    nil
  end

  def build_pruned_notification_data(parsed_data, names, kept_indices)
    humanized_names =
      Array.wrap(
        parsed_data["upcoming_change_humanized_names"] ||
          parsed_data["upcoming_change_humanized_name"],
      )
    remaining_names = kept_indices.map { |index| names[index] }
    remaining_humanized_names = kept_indices.filter_map { |index| humanized_names[index] }

    existing_count = parsed_data["count"].to_i
    removed_count = names.size - remaining_names.size
    remaining_count =
      if existing_count > names.size && remaining_names.size >= 2
        [existing_count - removed_count, remaining_names.size].max
      else
        remaining_names.size
      end

    parsed_data.merge(
      "upcoming_change_names" => remaining_names,
      "upcoming_change_humanized_names" => remaining_humanized_names,
      "count" => remaining_count,
    )
  end
end

# frozen_string_literal: true

# Intended to be called from UpcomingChanges::Track service,
# not standalone.
#
# Lookup any previous event_type: status_changed (5) events for the change
#   * If there are none, create one for the current status
class UpcomingChanges::Action::TrackStatusChanges < Service::ActionBase
  # Every admin user that are not bots
  option :all_admins

  # All changes that were added at the same time, we
  # create a special status changed event for these with
  # no previous value.
  option :added_changes

  # All changes that were removed at the same time, we don't care about
  # their statuses anymore.
  option :removed_changes

  def call
    status_changes = {}

    SiteSetting.upcoming_change_site_settings.each do |change_name|
      if no_previous_status_event?(change_name)
        current_status = UpcomingChanges.change_status(change_name)
        record_status_change(change_name, nil, current_status)
        status_changes[change_name] = { previous_value: "N/A", new_value: current_status }
        next
      end

      next if added_changes.include?(change_name)
      next if removed_changes.include?(change_name)

      previous_status = previous_status_for(change_name)
      current_status = UpcomingChanges.change_status(change_name)

      if status_changed?(previous_status, current_status)
        record_status_change(change_name, previous_status, current_status)
        status_changes[change_name] = { previous_value: previous_status, new_value: current_status }
      end
    end

    sync_permanent_display_states
    sync_whats_new_dates

    UpcomingChanges.clear_caches!
    DiscourseUpdates.clear_latest_new_feature_created_at_cache

    status_changes
  end

  private

  def record_status_change(change_name, previous_status, current_status)
    # Run permanent change handlers first so a failure leaves the transition pending.
    if current_status == :permanent
      begin
        DiscourseEvent.trigger(:upcoming_change_became_permanent, change_name)
      rescue => err
        Discourse.warn_exception(
          err,
          message: "Failed to trigger upcoming_change_became_permanent for #{change_name}",
        )
        raise err
      end
    end

    whats_new_at =
      if shown_in_whats_new?(change_name, current_status)
        # A change already in What's New keeps its card date when it moves to a later status.
        latest_status_event(change_name)&.event_data&.dig("whats_new_at") || now_iso8601
      end
    event_data = { previous_value: previous_status, new_value: current_status, whats_new_at: }
    UpcomingChangeEvent.create!(
      event_type: :status_changed,
      upcoming_change_name: change_name,
      event_data:,
    )
  end

  # A change's What's New date is when its card last became visible, so a change
  # that was hidden, demoted, or listed only from Permanent gets an unread card
  # when it appears rather than one dated from an earlier transition.
  def sync_whats_new_dates
    SiteSetting.upcoming_change_site_settings.each do |change_name|
      event = latest_status_event(change_name)
      next if event.nil?

      whats_new_at = event.event_data["whats_new_at"]
      # Permanent events recorded before What's New listed Beta changes keep their old dates.
      next if event.event_data["new_value"] == "permanent" && !event.event_data.key?("whats_new_at")

      if shown_in_whats_new?(change_name, event.event_data["new_value"].to_sym)
        next if whats_new_at.present?
        whats_new_at = now_iso8601
      else
        next if event.event_data.key?("whats_new_at") && whats_new_at.nil?
        whats_new_at = nil
      end

      event.update!(event_data: event.event_data.merge("whats_new_at" => whats_new_at))
    end
  end

  def shown_in_whats_new?(change_name, status)
    UpcomingChanges::WHATS_NEW_STATUSES.include?(status) &&
      UpcomingChanges::ConditionalDisplay.should_display?(change_name)
  end

  def latest_status_event(change_name)
    UpcomingChangeEvent.status_changed.where(upcoming_change_name: change_name.to_s).last
  end

  def now_iso8601
    Time.current.utc.iso8601(6)
  end

  def previous_status_events
    @previous_status_events ||= UpcomingChangeEvent.status_changed.to_a
  end

  def no_previous_status_event?(change_name)
    previous_status_events.none? { |event| event.upcoming_change_name == change_name.to_s }
  end

  def previous_status_for(change_name)
    previous_status_events
      .select { |event| event.upcoming_change_name == change_name.to_s }
      .last
      .event_data[
      "new_value"
    ]
  end

  def status_changed?(previous_status, current_status)
    previous_status&.to_sym != current_status
  end

  # Once a permanent change's setting is removed its conditional display rule is
  # gone too, so we keep the latest result on its permanent status event for the
  # new features feed to respect.
  def sync_permanent_display_states
    permanent_change_names =
      SiteSetting.upcoming_change_site_settings.select do |change_name|
        UpcomingChanges.change_status(change_name) == :permanent
      end
    return if permanent_change_names.empty?

    latest_status_events =
      UpcomingChangeEvent
        .status_changed
        .where(upcoming_change_name: permanent_change_names)
        .group_by(&:upcoming_change_name)
        .transform_values(&:last)

    permanent_change_names.each do |change_name|
      event = latest_status_events[change_name.to_s]
      next if event&.event_data&.dig("new_value") != "permanent"

      was_conditionally_displayed = UpcomingChanges::ConditionalDisplay.should_display?(change_name)
      next if event.event_data["was_conditionally_displayed"] == was_conditionally_displayed

      event.update!(
        event_data:
          event.event_data.merge("was_conditionally_displayed" => was_conditionally_displayed),
      )
    end
  end
end

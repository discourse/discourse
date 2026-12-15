# frozen_string_literal: true
class AddStoredOneboxesToDiscoursePostEventEvents < ActiveRecord::Migration[8.1]
  def change
    add_column :discourse_post_event_events, :livestream_onebox, :text
    add_column :discourse_post_event_events, :livestream_onebox_url, :text
    add_column :discourse_post_event_events, :livestream_onebox_policy, :text
    add_column :discourse_post_event_events, :recording_onebox, :text
    add_column :discourse_post_event_events, :recording_onebox_url, :text
    add_column :discourse_post_event_events, :recording_onebox_policy, :text
  end
end

# frozen_string_literal: true

module DiscourseZendeskPlugin
  class IssuesController < ApplicationController
    include DiscourseZendeskPlugin::Helper

    requires_plugin PLUGIN_NAME
    requires_login

    def create
      guardian.ensure_can_create_zendesk_ticket!
      topic = Topic.find(params[:topic_id])
      guardian.ensure_can_see!(topic)

      if topic.custom_fields[DiscourseZendeskPlugin::ZENDESK_ID_FIELD].blank?
        first_post = topic.first_post
        if first_post.blank? || first_post.whisper?
          return render json: failed_json, status: :unprocessable_entity
        end

        create_ticket(first_post)
      end

      topic_view = ::TopicView.new(topic.id, current_user)
      topic_view_serializer =
        ::TopicViewSerializer.new(topic_view, scope: topic_view.guardian, root: false)
      render_json_dump topic_view_serializer
    end
  end
end

# frozen_string_literal: true

module DiscourseWorkflows
  class ChatConversation < ActiveRecord::Base
    TRIGGER_TYPE = "trigger:workflow_chat"

    self.table_name = "discourse_workflows_chat_conversations"

    belongs_to :channel, class_name: "Chat::Channel"
    belongs_to :user
    belongs_to :bot_user, class_name: "User"

    def self.chat_available?
      defined?(::Chat::Channel) && SiteSetting.chat_enabled
    end

    def self.bots
      User.where(id: ...0, active: true).not_suspended
    end

    # A draft trigger is for users who can manage workflows, a published one for members of one
    # of its allowed groups.
    def self.find_trigger(user, workflow_id:, trigger_node_id:, draft:)
      if draft
        return if !user.guardian.can_manage_workflows?

        workflow = Workflow.find_by(id: workflow_id)
        node = workflow&.find_node(trigger_node_id)
        return if node&.dig("type") != TRIGGER_TYPE

        PublishedTrigger.new(workflow:, workflow_version: nil, trigger_node: node)
      else
        trigger =
          Workflow::Action::FindPublishedTriggers.call(
            trigger_type: TRIGGER_TYPE,
            workflow_id:,
            trigger_node_id:,
          ).first
        trigger if trigger&.node_type&.available_to?(user, trigger.parameters)
      end
    end

    def trigger
      self.class.find_trigger(user, workflow_id:, trigger_node_id:, draft:)
    end
  end
end

# == Schema Information
#
# Table name: discourse_workflows_chat_conversations
#
#  id              :bigint           not null, primary key
#  draft           :boolean          default(FALSE), not null
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  bot_user_id     :bigint           not null
#  channel_id      :bigint           not null
#  trigger_node_id :string(100)      not null
#  user_id         :bigint           not null
#  workflow_id     :bigint           not null
#
# Indexes
#
#  index_discourse_workflows_chat_conversations_on_channel_id  (channel_id) UNIQUE
#

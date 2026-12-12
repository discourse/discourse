# frozen_string_literal: true

class AiToolAction < ActiveRecord::Base
  PRIVATE_TOOL_PARAMETER_KEYS = %w[
    approval_archive_data
    archive_data
    approval_audience_group_ids
    approval_audience_user_ids
    approval_previous_reaction
    approval_group_request_id
    approval_group_user_ids
    approval_recipient_group_id
    approval_recipient_group_ids
    approval_recipient_user_id
    approval_recipient_user_ids
    approval_reply_parent
    approval_restriction
    approval_user_id
  ].freeze

  belongs_to :ai_agent
  validates :tool_name, presence: true
  validates :bot_user_id, presence: true

  def self.public_parameters(parameters)
    parameters.reject { |key, _| PRIVATE_TOOL_PARAMETER_KEYS.include?(key.to_s) }
  end

  def public_tool_parameters
    self.class.public_parameters(tool_parameters)
  end

  def tool_class
    tools = DiscourseAi::Agents::Agent.all_available_tools
    tools.find { |tool| tool.name == tool_name } ||
      tools.find do |tool|
        tool < DiscourseAi::Agents::Tools::CategoryTool && tool::LEGACY_NAME == tool_name
      end
  end
end

# == Schema Information
#
# Table name: ai_tool_actions
#
#  id              :bigint           not null, primary key
#  tool_name       :string           not null
#  tool_options    :jsonb            not null
#  tool_parameters :jsonb            not null
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  ai_agent_id     :bigint           not null
#  bot_user_id     :integer          not null
#  post_id         :integer
#
# Indexes
#
#  index_ai_tool_actions_on_ai_agent_id  (ai_agent_id)
#
# Foreign Keys
#
#  fk_rails_...  (ai_agent_id => ai_agents.id)
#

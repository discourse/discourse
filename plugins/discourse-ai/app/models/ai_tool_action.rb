# frozen_string_literal: true

class AiToolAction < ActiveRecord::Base
  belongs_to :ai_agent
  validates :tool_name, presence: true
  validates :bot_user_id, presence: true

  def tool_class
    tools = DiscourseAi::Agents::Agent.all_available_tools
    tools.find { |tool| tool.name == tool_name } ||
      tools.find do |tool|
        tool < DiscourseAi::Agents::Tools::McpTool && tool::LEGACY_NAME == tool_name
      end
  end

  def redacted_tool_parameters
    keys = tool_class&.redacted_approval_parameters&.map(&:to_s)
    return tool_parameters if keys.blank? || !tool_parameters.is_a?(Hash)

    tool_parameters.each_with_object({}) do |(key, value), result|
      result[key] = keys.include?(key.to_s) && value.present? ? "[FILTERED]" : value
    end
  end

  def scrub_redacted_parameters!
    keys = tool_class&.redacted_approval_parameters&.map(&:to_s)
    return if keys.blank? || !tool_parameters.is_a?(Hash)

    scrubbed = redacted_tool_parameters
    update!(tool_parameters: scrubbed) if scrubbed != tool_parameters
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

# frozen_string_literal: true

class LocalizedAiAgentSerializer < ApplicationSerializer
  root "ai_agent"

  attributes :id,
             :name,
             :description,
             :enabled,
             :system,
             :priority,
             :tools,
             :on_demand_tool_ids,
             :automatic_image_tools,
             :system_prompt,
             :allowed_group_ids,
             :temperature,
             :thinking_effort,
             :top_p,
             :default_llm_id,
             :user_id,
             :can_have_bot_user?,
             :vision_enabled,
             :vision_max_pixels,
             :rag_chunk_tokens,
             :rag_chunk_overlap_tokens,
             :rag_conversation_chunks,
             :rag_llm_model_id,
             :show_thinking,
             :forced_tool_count,
             :allow_chat_channel_mentions,
             :allow_chat_direct_messages,
             :allow_topic_mentions,
             :allow_personal_messages,
             :force_default_llm,
             :max_turn_tokens,
             :compression_threshold,
             :require_approval,
             :mcp_server_ids,
             :mcp_server_tool_names,
             :mcp_servers,
             :subagent_ids,
             :subagent_tool_token_count,
             :response_format,
             :examples,
             :features

  has_one :user, serializer: BasicUserSerializer, embed: :object
  has_many :rag_uploads, serializer: UploadSerializer, embed: :object
  has_many :rag_document_sources, serializer: RagDocumentSourceSerializer, embed: :object
  has_one :default_llm, serializer: BasicLlmModelSerializer, embed: :object

  def include_on_demand_tool_ids?
    on_demand_tool_ids.present?
  end

  def on_demand_tool_ids
    @on_demand_tool_ids ||=
      if object.system?
        agent_class = DiscourseAi::Agents::Agent.system_agents_by_id[object.id]
        Array(agent_class&.on_demand_tools).map { |tool| tool.to_s.demodulize }
      else
        []
      end
  end

  def include_automatic_image_tools?
    !object.automatic_image_tools.nil?
  end

  def rag_uploads
    source_upload_ids = object.rag_document_sources.filter_map(&:upload_id).to_set
    object.uploads.reject { |upload| source_upload_ids.include?(upload.id) }
  end

  def name
    object.class_instance.name
  end

  def description
    object.class_instance.description
  end

  def default_llm
    LlmModel.find_by(id: object.default_llm_id)
  end

  def features
    object.features.map do |feature|
      { id: feature.module_id, module_name: feature.module_name, name: feature.name }
    end
  end

  def mcp_server_ids
    enabled_mcp_server_assignments.filter_map(&:ai_mcp_server_id)
  end

  def mcp_server_tool_names
    enabled_mcp_server_assignments.each_with_object({}) do |assignment, hash|
      next if assignment.all_tools_enabled?

      hash[assignment.ai_mcp_server_id.to_s] = assignment.selected_tool_names
    end
  end

  def subagent_tool_token_count
    AiAgent.subagent_tool_token_count
  end

  def mcp_servers
    sorted_enabled_mcp_server_assignments.map do |assignment|
      server = assignment.ai_mcp_server
      {
        id: server.id,
        name: server.name,
        tool_count: server.tool_count,
        token_count: server.token_count,
        selected_tool_names: assignment.selected_tool_names,
        selected_tool_count: assignment.tool_count,
        selected_token_count: assignment.token_count,
        all_tools_enabled: assignment.all_tools_enabled?,
        last_health_status: server.last_health_status,
        last_checked_at: server.last_checked_at,
      }
    end
  end

  private

  def enabled_mcp_server_assignments
    @enabled_mcp_server_assignments ||=
      object.ai_agent_mcp_servers.select { |assignment| assignment.ai_mcp_server&.enabled? }
  end

  def sorted_enabled_mcp_server_assignments
    @sorted_enabled_mcp_server_assignments ||=
      enabled_mcp_server_assignments.sort_by { |assignment| assignment.ai_mcp_server.name.downcase }
  end
end

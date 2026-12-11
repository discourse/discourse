# frozen_string_literal: true

class AiAgent < ActiveRecord::Base
  # TODO remove tool_details from ignored_columns 01-02-2027
  # question_consolidator_llm_id is intentionally ignored after the RAG tool
  # migration; the column can be dropped in a later schema cleanup.
  # TODO remove max_context_posts and execution_mode from ignored_columns 01-01-2027
  self.ignored_columns = %i[
    tool_details
    question_consolidator_llm_id
    max_context_posts
    execution_mode
  ]

  # Between the regular migration (which creates ai_agents as a VIEW over
  # ai_personas) and the post-migration (which does the actual rename_table),
  # PostgreSQL views don't expose primary-key metadata, causing
  # ActiveRecord::UnknownPrimaryKey. Declaring it explicitly avoids this.
  self.primary_key = "id"

  # places a hard limit, so per site we cache a maximum of 500 classes
  MAX_AGENTS_PER_SITE = 500
  MAX_SUBAGENTS = 20
  MAX_RAG_DOCUMENT_SOURCES = 100
  TOOL_CONFIGURATION_COLUMNS = %i[
    tools
    default_llm_id
    force_default_llm
    vision_enabled
    subagent_ids
  ].freeze

  attr_reader :pending_rag_upload_ids_queued_on_save

  validates :name, presence: true, uniqueness: true, length: { maximum: 100 }
  validates :description, presence: true, length: { maximum: 2000 }
  validates :system_prompt, presence: true, length: { maximum: 10_000_000 }, unless: :external_bot?
  validate :fixed_engine, on: :update
  validate :external_bot_configuration, if: :external_bot?
  validate :bot_user_not_already_connected,
           if: :will_save_change_to_user_id?,
           unless: :external_bot?
  validate :system_agent_unchangeable, on: :update, if: :system
  validate :well_formated_examples
  validates :max_turn_tokens,
            numericality: {
              greater_than: 0,
              maximum: 10_000_000,
            },
            allow_nil: true
  validates :compression_threshold,
            presence: true,
            numericality: {
              greater_than_or_equal_to: 20,
              less_than_or_equal_to: 99,
            }
  # leaves some room for growth but sets a maximum to avoid memory issues
  # we may want to revisit this in the future
  validates :vision_max_pixels, numericality: { greater_than: 0, maximum: 4_000_000 }
  validates :thinking_effort,
            inclusion: {
              in: ["default", *DiscourseAi::Completions::ThinkingConfig::VALUES],
            },
            allow_nil: true

  validates :rag_chunk_tokens, numericality: { greater_than: 0, maximum: 50_000 }
  validates :rag_chunk_overlap_tokens, numericality: { greater_than: -1, maximum: 200 }
  validates :rag_conversation_chunks, numericality: { greater_than: 0, maximum: 1000 }
  validates :forced_tool_count, numericality: { greater_than: -2, maximum: 100_000 }

  validate :validate_tool_configuration
  validate :subagent_ids_are_valid
  validate :rag_document_sources_count_within_limit
  validate :bot_user_supported, if: :user_id_changed?

  has_many :rag_document_fragments, dependent: :destroy, as: :target
  has_many :rag_document_sources, dependent: :destroy, as: :target
  has_many :ai_agent_mcp_servers, dependent: :destroy
  has_many :ai_mcp_servers, through: :ai_agent_mcp_servers

  belongs_to :created_by, class_name: "User"
  belongs_to :user

  belongs_to :default_llm, class_name: "LlmModel"
  belongs_to :title_llm_model, class_name: "LlmModel"
  belongs_to :rag_llm_model, class_name: "LlmModel"

  has_many :upload_references, as: :target, dependent: :destroy
  has_many :uploads, through: :upload_references

  accepts_nested_attributes_for :rag_document_sources, allow_destroy: true

  before_validation :set_default_compression_threshold
  before_validation :normalize_subagent_ids
  before_validation :normalize_external_bot, if: :external_bot?

  after_update :regenerate_rag_fragments
  after_update :sync_spam_detection_model, if: :saved_change_to_default_llm_id?
  # RAG workers lock the agent before its sources. Take the same lock before dependent destroys.
  before_destroy(prepend: true) { self.class.lock.exists?(id) }
  before_destroy :ensure_not_system
  after_destroy :remove_destroyed_agent_from_subagents
  after_destroy :sync_bot_user_activation
  after_save :sync_bot_user_activation,
             if: -> { saved_change_to_enabled? || saved_change_to_user_id? }

  def self.agent_cache
    @agent_cache ||= DiscourseAi::MultisiteHash.new("agent_cache")
  end

  scope :ordered, -> { order("priority DESC, lower(name) ASC") }
  scope :with_user, -> { where.not(user_id: nil) }
  scope :with_llm_replies, -> { where(external_bot: false) }

  def allowed_group_ids
    ids = super
    return ids unless SiteSetting.granular_anonymous_and_logged_in_groups_permissions

    # Preserve stored permissions so opting out restores the original group selection.
    ids
      .map { |id| id == Group::AUTO_GROUPS[:everyone] ? Group::AUTO_GROUPS[:logged_in_users] : id }
      .uniq
  end

  def self.all_agents(enabled_only: true)
    key =
      if SiteSetting.granular_anonymous_and_logged_in_groups_permissions
        :value_everyone_disallowed
      else
        :value_everyone_allowed
      end
    agents =
      agent_cache[key] ||= all_agent_records(enabled_only: false).reject(&:external_bot?).map(
        &:class_instance
      )

    if enabled_only
      agents.select(&:enabled)
    else
      agents
    end
  end

  def self.subagent_tool_token_count
    agent_cache[:subagent_tool_token_count] ||= begin
      tokenizer = DiscourseAi::Tokenizer::OpenAiCl100kTokenizer
      catalog =
        AiAgent
          .with_llm_replies
          .ordered
          .limit(MAX_AGENTS_PER_SITE)
          .pluck(:id, :name, :description)
          .sort_by do |id, name, description|
            -tokenizer.size("#{id}: #{name} #{description.to_s.truncate(300)}")
          end
          .first(MAX_SUBAGENTS)
          .to_h { |id, name, description| [id, { name: name, description: description }] }

      DiscourseAi::Agents::Tools::SpawnAgent.class_instance_from_catalog(nil, catalog).token_count
    end
  end

  def self.all_agent_records(enabled_only: true)
    agent_cache[:records] ||= AiAgent
      .ordered
      .includes(:user, ai_agent_mcp_servers: :ai_mcp_server)
      .all
      .limit(MAX_AGENTS_PER_SITE)
      .to_a

    if enabled_only
      agent_cache[:records].select(&:enabled)
    else
      agent_cache[:records]
    end
  end

  def self.find_by_id_from_cache(agent_id)
    return nil if agent_id.nil?

    # Try to find in record cache first
    cached_agent = all_agent_records(enabled_only: false).find { |p| p.id == agent_id.to_i }
    return cached_agent if cached_agent

    # Fallback to database if not found in cache (e.g., in tests or if cache is stale)
    find_by(id: agent_id.to_i)
  end

  def self.external_for_conversation(id, user:)
    return if id.blank? || user.blank?

    agent = find_by_id_from_cache(id)
    agent if agent&.external_bot? && agent.enabled? && user.in_any_groups?(agent.allowed_group_ids)
  end

  def self.agent_users(user: nil)
    key =
      if SiteSetting.granular_anonymous_and_logged_in_groups_permissions
        :agent_users_everyone_disallowed
      else
        :agent_users_everyone_allowed
      end
    agent_users =
      agent_cache[key] ||= AiAgent
        .where(enabled: true)
        .joins(:user)
        .includes(:user)
        .filter_map do |agent|
          next if agent.external_bot? && !agent.interactive_speaker?
          {
            id: agent.id,
            user_id: agent.user_id,
            external_bot: agent.external_bot?,
            username: agent.user.username_lower,
            allowed_group_ids: agent.allowed_group_ids,
            default_llm_id: agent.default_llm_id,
            force_default_llm: agent.force_default_llm,
            allow_chat_channel_mentions: agent.allow_chat_channel_mentions,
            allow_chat_direct_messages: agent.allow_chat_direct_messages,
            allow_topic_mentions: agent.allow_topic_mentions,
            allow_personal_messages: agent.allow_personal_messages,
          }
        end

    if user
      agent_users.select { |agent_user| user.in_any_groups?(agent_user[:allowed_group_ids]) }
    else
      agent_users
    end
  end

  def self.allowed_modalities(
    user: nil,
    allow_chat_channel_mentions: false,
    allow_chat_direct_messages: false,
    allow_topic_mentions: false,
    allow_personal_messages: false
  )
    permission_key =
      if SiteSetting.granular_anonymous_and_logged_in_groups_permissions
        "everyone_disallowed"
      else
        "everyone_allowed"
      end
    index =
      "modality-#{permission_key}-#{allow_chat_channel_mentions}-#{allow_chat_direct_messages}-#{allow_topic_mentions}-#{allow_personal_messages}"

    agents =
      agent_cache[index.to_sym] ||= agent_users.select do |agent|
        next true if allow_chat_channel_mentions && agent[:allow_chat_channel_mentions]
        next true if allow_chat_direct_messages && agent[:allow_chat_direct_messages]
        next true if allow_topic_mentions && agent[:allow_topic_mentions]
        next true if allow_personal_messages && agent[:allow_personal_messages]
        false
      end

    if user
      agents.select { |u| user.in_any_groups?(u[:allowed_group_ids]) }
    else
      agents
    end
  end

  after_commit :bump_cache

  def bump_cache
    self.class.agent_cache.flush!
    return if !DiscourseAi::AiHelper::Assistant.prompt_agent_ids.include?(id)
    DiscourseAi::AiHelper::Assistant.clear_prompt_cache!
  end

  def save_for_import!
    @importing = true
    save!
  ensure
    @importing = false
  end

  def with_requested_rag_upload_ids(upload_ids)
    @requested_rag_upload_ids = upload_ids
    self.class.transaction { yield }
  ensure
    @requested_rag_upload_ids = nil
  end

  def self.lock_tool_configuration
    # lock tool assignments and callable-name changes in the same order
    DB.exec("SELECT pg_advisory_xact_lock(hashtext('discourse-ai-tool-configuration'))")
  end

  def self.configured_tool_ids(tools)
    Array(tools).map do |tool|
      tool_id = (tool.is_a?(Array) ? tool.first : tool).to_s
      tool_id.start_with?("custom-") ? tool_id.delete_prefix("custom-").to_i : tool_id
    end
  end

  def self.configured_tool_class(tool_id)
    DiscourseAi::Agents::Agent.builtin_tool_by_name(tool_id) ||
      DiscourseAi::Agents::Agent.external_tool_by_name(tool_id.to_s)
  end

  def self.builtin_tool_ids_by_function_name(tool_ids)
    return {} if tool_ids.empty?

    configurable_tools =
      DiscourseAi::Agents::Agent.all_available_tools(include_unavailable: true).to_set

    tool_ids.each_with_object({}) do |tool_id, ids_by_name|
      tool_class = configured_tool_class(tool_id)
      next if !configurable_tools.include?(tool_class)

      name = tool_class.signature[:name].to_s.downcase
      (ids_by_name[name] ||= []) << tool_id
    end
  end

  def self.named_native_tool_id(name)
    native_tools = DiscourseAi::Completions::NativeTools
    if name.in?([native_tools::WEB_SEARCH, native_tools::WEB_FETCH])
      "#{native_tools::PREFIX}#{name}"
    end
  end

  def self.claude_native_tool_model_ids(model_ids)
    LlmModel
      .where(id: model_ids.compact.uniq)
      .select(:id, :provider, :name, :provider_params)
      .filter_map do |model|
        if DiscourseAi::Completions::Dialects::Claude.can_translate?(model) &&
             !model.lookup_custom_param("disable_native_tools")
          model.id
        end
      end
      .to_set
  end

  def self.document_search_available?(agent_id)
    DiscourseAi::Embeddings.enabled? && agent_id.present? &&
      UploadReference.exists?(target_type: "AiAgent", target_id: agent_id)
  end

  def self.agent_with_tool_name_conflict(tool_id, function_name)
    name = function_name.downcase
    assigned_agents = where(<<~SQL, "^custom-0*#{tool_id}$")
        EXISTS (
          SELECT 1
          FROM json_array_elements(
            CASE WHEN json_typeof(tools) = 'array' THEN tools ELSE '[]'::json END
          ) AS configured(tool)
          WHERE (CASE json_typeof(tool)
                   WHEN 'array' THEN tool->>0
                   WHEN 'string' THEN tool#>>'{}'
                 END) ~ ?
        )
      SQL

    if name == DiscourseAi::Agents::Tools::ViewImage.name
      return assigned_agents.select(:id, :name).first
    end

    if name == DiscourseAi::Agents::Tools::SearchUploadedDocuments.name
      uploaded_agents = UploadReference.where(target_type: "AiAgent").select(:target_id)
      source_agents = RagDocumentSource.where(target_type: "AiAgent").select(:target_id)
      if (
           agent_with_documents =
             assigned_agents
               .where(id: uploaded_agents)
               .or(assigned_agents.where(id: source_agents))
               .select(:id, :name)
               .first
         )
        return agent_with_documents
      end
    end

    native_id = named_native_tool_id(name)

    assigned_agents
      .select(:id, :name, :tools, :subagent_ids, :default_llm_id)
      .find_in_batches do |agents|
        configured_ids =
          agents.to_h { |agent| [agent, configured_tool_ids(agent.tools) - [tool_id]] }
        custom_ids, builtin_ids =
          configured_ids.values.flatten.uniq.partition { |id| id.is_a?(Integer) }

        conflicting_ids = Array(builtin_tool_ids_by_function_name(builtin_ids)[name]).to_set
        AiTool
          .where(id: custom_ids)
          .pluck(:id, :name, :tool_name)
          .each do |id, display_name, tool_name|
            conflicting_ids << id if (tool_name.presence || display_name).casecmp?(name)
          end

        if native_id
          candidate_llm_ids =
            agents.filter_map do |agent|
              agent.default_llm_id if configured_ids.fetch(agent).include?(native_id)
            end
          native_models = claude_native_tool_model_ids(candidate_llm_ids)
        end

        conflict =
          agents.find do |agent|
            ids = configured_ids.fetch(agent)
            (name == DiscourseAi::Agents::Tools::SpawnAgent.name && agent.subagent_ids.present?) ||
              (
                native_id && ids.include?(native_id) && native_models.include?(agent.default_llm_id)
              ) || ids.any? { |id| conflicting_ids.include?(id) }
          end
        return conflict if conflict
      end

    nil
  end

  def validate_tool_configuration
    changed_columns =
      TOOL_CONFIGURATION_COLUMNS.select { |column| will_save_change_to_attribute?(column) }
    previous = TOOL_CONFIGURATION_COLUMNS.to_h { |column| [column, attribute_in_database(column)] }

    adding_documents =
      @requested_rag_upload_ids.present? ||
        rag_document_sources.target.any? do |source|
          source.new_record? && !source.marked_for_destruction?
        end
    if changed_columns.present? || adding_documents
      self.class.lock_tool_configuration
      if persisted? && (stored = self.class.where(id:).pick(*TOOL_CONFIGURATION_COLUMNS))
        previous = TOOL_CONFIGURATION_COLUMNS.zip(stored).to_h
      end
    end

    configuration = previous.merge(changed_columns.to_h { |column| [column, self[column]] })
    forced_default_llm_preconditions(configuration)
    tools_can_not_be_duplicated(configuration, previous, adding_documents:)
    native_tools_require_supported_forced_llm(configuration)
    subagents_can_not_use_spawn_agent(configuration)
  end

  def tools_can_not_be_duplicated(configuration, previous, adding_documents:)
    tools = configuration[:tools]
    return unless tools.is_a?(Array)

    seen_tools = Set.new
    custom_tool_ids = Set.new
    builtin_tool_ids = []
    native_tool_ids_by_name = {}

    tools.each do |tool|
      tool_id = tool.is_a?(Array) ? tool.first : tool
      custom_id = tool_id.delete_prefix("custom-").to_i if tool_id.start_with?("custom-")

      if !seen_tools.add?(tool_id)
        custom_name = AiTool.where(id: custom_id).pick(:name) if custom_id
        label =
          if custom_name
            I18n.t("discourse_ai.tools.custom_name", name: custom_name.capitalize)
          else
            tool_id
          end
        errors.add(:tools, :duplicate_tool, tool: label)
        break
      end

      if custom_id
        custom_tool_ids.add(custom_id)
      elsif DiscourseAi::Completions::NativeTools.prefixed?(tool_id)
        name = DiscourseAi::Completions::NativeTools.strip_prefix(tool_id)
        native_tool_ids_by_name[name] = tool_id if self.class.named_native_tool_id(name)
      else
        builtin_tool_ids << tool_id
      end
    end

    return if errors.any? || custom_tool_ids.empty?

    previous_tool_ids = self.class.configured_tool_ids(previous[:tools]).to_set
    enabling_vision = configuration[:vision_enabled] && !previous[:vision_enabled]
    if !adding_documents && !enabling_vision && builtin_tool_ids.empty? &&
         native_tool_ids_by_name.empty? && custom_tool_ids.one? &&
         previous_tool_ids.include?(custom_tool_ids.first)
      return
    end

    native_models =
      if native_tool_ids_by_name.present?
        self.class.claude_native_tool_model_ids(
          [configuration[:default_llm_id], previous[:default_llm_id]],
        )
      else
        Set.new
      end
    uses_named_native_tools = native_models.include?(configuration[:default_llm_id])
    previously_used_named_native_tools = native_models.include?(previous[:default_llm_id])

    builtin_tool_ids_by_name = self.class.builtin_tool_ids_by_function_name(builtin_tool_ids)
    reserved_tool_name = DiscourseAi::Agents::Tools::ViewImage.name
    custom_tool_names = {}
    AiTool
      .where(id: custom_tool_ids)
      .pluck(:id, :name, :tool_name)
      .each do |id, name, tool_name|
        function_name = tool_name.presence || name
        normalized_name = function_name.downcase
        newly_selected = !previous_tool_ids.include?(id)

        legacy_vision_import =
          @importing && (function_name == reserved_tool_name || !configuration[:vision_enabled])
        if normalized_name == reserved_tool_name && !legacy_vision_import &&
             (newly_selected || (enabling_vision && function_name != reserved_tool_name))
          errors.add(:tools, :reserved_tool_name, tool: name, tool_name: function_name)
          break
        end

        builtin_tool_id =
          builtin_tool_ids_by_name[normalized_name]&.find do |tool_id|
            matches_configuration_id = tool_id.casecmp?(function_name)
            # legacy exports can include pairs that passed the configuration id check
            next false if @importing && !matches_configuration_id

            newly_selected || !previous_tool_ids.include?(tool_id) ||
              (tool_name.present? && matches_configuration_id)
          end
        if normalized_name == DiscourseAi::Agents::Tools::SearchUploadedDocuments.name &&
             (newly_selected || (adding_documents && !document_search_configured?)) &&
             document_search_configured_after_save?
          builtin_tool_id = I18n.t("discourse_ai.ai_bot.tool_summary.search_uploaded_documents")
        end
        native_tool_id = native_tool_ids_by_name[normalized_name]
        if native_tool_id && uses_named_native_tools &&
             (
               newly_selected || !previous_tool_ids.include?(native_tool_id) ||
                 !previously_used_named_native_tools
             )
          builtin_tool_id = DiscourseAi::Completions::NativeTools.find(native_tool_id).name
        end
        if builtin_tool_id
          errors.add(
            :tools,
            :conflicting_tool_names,
            builtin_tool: builtin_tool_id,
            custom_tool: I18n.t("discourse_ai.tools.custom_name", name: name.capitalize),
            tool_name: function_name,
          )
          break
        end

        custom_tool_key = @importing ? function_name : normalized_name
        other_name, other_newly_selected = custom_tool_names[custom_tool_key]
        if other_name && (newly_selected || other_newly_selected)
          errors.add(
            :tools,
            :conflicting_custom_tool_names,
            first: other_name,
            second: name,
            tool_name: function_name,
          )
          break
        end
        custom_tool_names[custom_tool_key] = [name, newly_selected]
      end
  end

  def native_tools_require_supported_forced_llm(configuration)
    tools = configuration[:tools]
    return unless tools.is_a?(Array)

    native_ids =
      tools.filter_map do |tool|
        inner_name, _, _ = tool.is_a?(Array) ? tool : [tool, nil]
        next unless DiscourseAi::Completions::NativeTools.prefixed?(inner_name)
        DiscourseAi::Completions::NativeTools.strip_prefix(inner_name)
      end

    return if native_ids.empty?

    model_id = configuration[:default_llm_id]
    model = model_id == default_llm_id ? default_llm : LlmModel.find_by(id: model_id)
    if !configuration[:force_default_llm] || model.blank?
      errors.add(:tools, I18n.t("discourse_ai.ai_bot.agents.native_tool_requires_forced_llm"))
      return
    end

    supported = DiscourseAi::Completions::NativeTools.supported_ids_for(model)
    if (native_ids - supported).present?
      errors.add(:tools, I18n.t("discourse_ai.ai_bot.agents.native_tool_unsupported_by_llm"))
    end
  end

  def subagent_ids=(ids)
    @subagent_ids_contained_invalid_value = Array(ids).any? { |id| normalize_subagent_id(id).nil? }
    super
  end

  def class_instance
    raise ArgumentError, "External agents do not run language models" if external_bot?

    attributes = %i[
      id
      user_id
      system
      mentionable
      default_llm_id
      vision_enabled
      vision_max_pixels
      rag_conversation_chunks
      allow_chat_channel_mentions
      allow_chat_direct_messages
      allow_topic_mentions
      allow_personal_messages
      force_default_llm
      name
      description
      allowed_group_ids
      show_thinking
      thinking_effort
      enabled
      max_turn_tokens
      compression_threshold
      require_approval
      subagent_ids
    ]

    instance_attributes = {}
    attributes.each do |attr|
      value = attr == :allowed_group_ids ? allowed_group_ids : self[attr]
      instance_attributes[attr] = value
    end

    instance_attributes[:username] = user&.username_lower

    options = {}
    force_tool_use = []
    native_tools = []

    tools =
      self.tools.filter_map do |element|
        klass = nil

        element = [element] if element.is_a?(String)

        inner_name, current_options, should_force_tool_use =
          element.is_a?(Array) ? element : [element, nil]

        if DiscourseAi::Completions::NativeTools.prefixed?(inner_name)
          id = DiscourseAi::Completions::NativeTools.strip_prefix(inner_name)
          native_tools << id if DiscourseAi::Completions::NativeTools.valid?(id)
          next
        elsif inner_name.start_with?("custom-")
          custom_tool_id = inner_name.split("-", 2).last.to_i
          if AiTool.exists?(id: custom_tool_id, enabled: true)
            klass = DiscourseAi::Agents::Tools::Custom.class_instance(custom_tool_id)
          end
        else
          klass = self.class.configured_tool_class(inner_name)
          options[klass] = current_options if klass && current_options
        end

        force_tool_use << klass if should_force_tool_use && klass
        klass
      end

    reserved_names =
      tools.filter_map do |tool|
        function_name = tool.signature[:name].to_s
        if tool.custom? && function_name == DiscourseAi::Agents::Tools::ViewImage.name
          force_tool_use.delete(tool)
        end
        function_name.downcase.presence
      end
    reserved_names << DiscourseAi::Agents::Tools::SpawnAgent.name if subagent_ids.present?
    ActiveRecord::Associations::Preloader.new(
      records: [self],
      associations: {
        ai_agent_mcp_servers: :ai_mcp_server,
      },
    ).call
    enabled_mcp_server_assignments =
      ai_agent_mcp_servers.select { |assignment| assignment.ai_mcp_server&.enabled? }
    enabled_mcp_servers = enabled_mcp_server_assignments.map(&:ai_mcp_server)
    selected_tool_names_by_server =
      enabled_mcp_server_assignments.each_with_object({}) do |assignment, hash|
        next if assignment.all_tools_enabled?

        hash[assignment.ai_mcp_server_id] = assignment.selected_tool_names
      end

    tools.concat(
      DiscourseAi::Mcp::ToolRegistry.tool_classes_for_servers(
        enabled_mcp_servers,
        reserved_names: reserved_names,
        selected_tool_names_by_server: selected_tool_names_by_server,
      ),
    )
    instance_attributes[:mcp_server_ids] = enabled_mcp_servers.map(&:id)

    agent_class = DiscourseAi::Agents::Agent.system_agents_by_id[id]
    if agent_class
      return(
        # we need a new copy so we don't leak information
        # across sites
        Class.new(agent_class) do
          # required for localization
          define_singleton_method(:to_s) { agent_class.to_s }
          instance_attributes.each do |key, value|
            # description/name are localized
            define_singleton_method(key) { value } if key != :description && key != :name
          end
          define_method(:thinking_effort) { self.class.thinking_effort }
          define_method(:options) { options }
          define_method(:native_tools) { native_tools }
        end
      )
    end

    ai_agent_id = id

    Class.new(DiscourseAi::Agents::Agent) do
      instance_attributes.each { |key, value| define_singleton_method(key) { value } }

      define_singleton_method(:to_s) do
        "#<#{self.class.name} @name=#{name} @allowed_group_ids=#{allowed_group_ids.join(",")}>"
      end

      define_singleton_method(:inspect) { to_s }

      define_method(:initialize) do |*args, **kwargs|
        @ai_agent = AiAgent.find_by(id: ai_agent_id)
        super(*args, **kwargs)
      end

      define_method(:tools) { tools }
      define_method(:native_tools) { native_tools }
      define_method(:force_tool_use) { force_tool_use }
      define_method(:forced_tool_count) { @ai_agent&.forced_tool_count }
      define_method(:options) { options }
      define_method(:temperature) { @ai_agent&.temperature }
      define_method(:top_p) { @ai_agent&.top_p }
      define_method(:thinking_effort) { @ai_agent&.thinking_effort }
      define_method(:system_prompt) { @ai_agent&.system_prompt || "You are a helpful bot." }
      define_method(:uploads) { @ai_agent&.uploads }
      define_method(:response_format) { @ai_agent&.response_format }
      define_method(:examples) { @ai_agent&.examples }
    end
  end

  def self.automatic_user_provisioning_enabled?
    SiteSetting.discourse_ai_enabled && SiteSetting.ai_bot_enabled
  end

  def self.ensure_users!
    return if !automatic_user_provisioning_enabled?

    where(enabled: true).find_each { |agent| agent.ensure_user! if agent.needs_user? }
  end

  def self.detach_user!(user_id)
    return if where(user_id: user_id).update_all(user_id: nil) == 0

    agent_cache.flush!
    DiscourseAi::AiHelper::Assistant.clear_prompt_cache!
  end

  def supports_bot_user?
    return true if !system

    !!DiscourseAi::Agents::Agent.system_agents_by_id[id]&.supports_bot_user?
  end

  def can_have_bot_user?
    user.present? || supports_bot_user?
  end

  def interactive_speaker?
    user&.active? && user.interactive_bot? && !user.staff?
  end

  def needs_user?
    self.class.automatic_user_provisioning_enabled? && provisions_bot_user?
  end

  def provisions_bot_user?
    !external_bot? && enabled? && supports_bot_user? &&
      (
        force_default_llm? || allow_topic_mentions? || allow_personal_messages? ||
          allow_chat_direct_messages? || allow_chat_channel_mentions?
      )
  end

  def ensure_user!
    with_lock do
      reload
      return user if user_id.present? && User.exists?(user_id)

      create_user_without_lock!
    end
  end

  def create_user!
    return create_user_without_lock! if new_record?

    with_lock do
      reload
      raise "User already exists" if user_id && User.exists?(user_id)

      create_user_without_lock!
    end
  end

  def set_default_compression_threshold
    self.compression_threshold ||= 80
  end

  def regenerate_rag_fragments
    @pending_rag_upload_ids_queued_on_save = []
    return unless saved_change_to_rag_chunk_tokens? || saved_change_to_rag_chunk_overlap_tokens?

    pending_upload_ids = DB.query_single(<<~SQL, agent_id: id)
      WITH removed AS (
        DELETE FROM rag_document_fragments
        WHERE target_type = 'AiAgent' AND target_id = :agent_id
        RETURNING upload_id
      )
      SELECT DISTINCT pending_upload_id
      FROM rag_document_sources
      WHERE target_type = 'AiAgent' AND target_id = :agent_id
        AND pending_upload_id IN (SELECT upload_id FROM removed)
    SQL

    return if pending_upload_ids.empty? || !DiscourseAi::Embeddings.enabled?

    pending_upload_ids.each do |upload_id|
      Jobs.enqueue(:digest_rag_upload, target_id: id, target_type: "AiAgent", upload_id:)
    end
    @pending_rag_upload_ids_queued_on_save = pending_upload_ids
  end

  # This system agent discovers its tools at runtime rather than using the stored selection.
  def automatic_image_tools
    return unless system? && class_instance <= DiscourseAi::Agents::PostIllustrator

    AiTool
      .where(enabled: true, is_image_generation_tool: true)
      .order(:name)
      .pluck(:id, :name)
      .map { |id, name| { id:, name: } }
  end

  def has_image_generation_tool?
    agent_klass = class_instance.new
    agent_klass.tools.any? do |tool_klass|
      if tool_klass.respond_to?(:custom?) && tool_klass.custom?
        ai_tool = AiTool.find_by(id: tool_klass.tool_id)
        ai_tool&.image_generation_tool?
      else
        false
      end
    end
  end

  def features
    DiscourseAi::Configuration::Feature.find_features_using(agent_id: id)
  end

  private

  def document_search_configured?
    upload_references.exists? || rag_document_sources.exists?
  end

  def document_search_configured_after_save?
    if @requested_rag_upload_ids && DiscourseAi::Embeddings.enabled?
      return true if @requested_rag_upload_ids.present?
      return rag_document_sources.any? { |source| !source.marked_for_destruction? }
    end

    sources = rag_document_sources.to_a
    return true if sources.any? { |source| !source.marked_for_destruction? }

    removed_upload_ids =
      sources.flat_map { |source| [source.upload_id, source.pending_upload_id].compact }
    upload_references.where.not(upload_id: removed_upload_ids).exists?
  end

  def sync_bot_user_activation
    return if external_bot?

    user_ids = [user_id]
    user_ids.concat(saved_change_to_user_id) if !destroyed? && saved_change_to_user_id?

    User
      .bot_users
      .where(id: user_ids.compact.uniq)
      .order(:id)
      .lock
      .each do |bot_user|
        next if bot_user.is_system_user? || bot_user.staff?

        active = self.class.where(user_id: bot_user.id, enabled: true).exists?
        bot_user.update!(active:) if bot_user.active? != active
      end
  end

  # Spam scans use an explicit model setting, so agent edits must update it too.
  # Clearing the agent default preserves the model selected for spam detection.
  def sync_spam_detection_model
    return if default_llm_id.blank?

    settings = AiModerationSetting.spam
    settings.update!(llm_model_id: default_llm_id) if settings&.ai_agent_id == id
  end

  def create_user_without_lock!
    if external_bot? || !supports_bot_user?
      raise I18n.t("discourse_ai.ai_bot.agents.bot_user_unsupported")
    end

    user =
      User.new(
        email: "#{SecureRandom.hex}@does-not-exist.invalid",
        name: name.to_s.titleize,
        username: UserNameSuggester.suggest("#{name}_bot"),
        active: enabled?,
        approved: true,
        trust_level: TrustLevel[4],
        id: ::BotUser.new(DiscourseAi::PLUGIN_NAME).next_id,
      )
    transaction do
      user.save!(validate: false)
      update!(user_id: user.id)
    end
    user
  end

  # External bots handle every conversation they receive, so access is governed by groups alone.
  def normalize_external_bot
    assign_attributes(
      system_prompt: "",
      allow_personal_messages: true,
      allow_topic_mentions: true,
      allow_chat_direct_messages: true,
      allow_chat_channel_mentions: true,
    )
  end

  def normalize_subagent_ids
    self[:subagent_ids] = Array(self[:subagent_ids])
      .filter_map { |id| normalize_subagent_id(id) }
      .uniq
  end

  def normalize_subagent_id(id)
    return id if id.is_a?(Integer)
    id.to_i if id.is_a?(String) && id.match?(/\A-?\d+\z/)
  end

  def subagent_ids_are_valid
    if @subagent_ids_contained_invalid_value
      errors.add(:subagent_ids, I18n.t("discourse_ai.ai_bot.agents.invalid_subagent_ids"))
    end

    return if subagent_ids.blank?

    if subagent_ids.length > MAX_SUBAGENTS
      errors.add(
        :subagent_ids,
        I18n.t("discourse_ai.ai_bot.agents.too_many_subagents", max: MAX_SUBAGENTS),
      )
    end

    if subagent_ids.include?(id)
      errors.add(:subagent_ids, I18n.t("discourse_ai.ai_bot.agents.subagent_self"))
    end

    missing_ids = subagent_ids - AiAgent.with_llm_replies.where(id: subagent_ids).pluck(:id)
    if missing_ids.present?
      errors.add(
        :subagent_ids,
        I18n.t("discourse_ai.ai_bot.agents.subagents_not_found", ids: missing_ids.join(", ")),
      )
    end
  end

  def subagents_can_not_use_spawn_agent(configuration)
    return if configuration[:subagent_ids].blank?

    if configured_tool_function_names(configuration[:tools]).any? { |name|
         name.to_s.casecmp?("spawn_agent")
       }
      errors.add(:tools, I18n.t("discourse_ai.ai_bot.agents.subagent_tool_collision"))
    end
  end

  def rag_document_sources_count_within_limit
    count = rag_document_sources.reject(&:marked_for_destruction?).size
    return if count <= MAX_RAG_DOCUMENT_SOURCES

    errors.add(
      :base,
      I18n.t(
        "discourse_ai.ai_bot.agents.too_many_rag_document_sources",
        max: MAX_RAG_DOCUMENT_SOURCES,
      ),
    )
  end

  def configured_tool_function_names(tools)
    custom_ids, builtin_ids =
      self.class.configured_tool_ids(tools).uniq.partition { |id| id.is_a?(Integer) }
    names =
      AiTool
        .where(id: custom_ids)
        .pluck(:name, :tool_name)
        .map { |name, tool_name| tool_name.presence || name }
    if builtin_ids.any? { |tool_id|
         self.class.configured_tool_class(tool_id) == DiscourseAi::Agents::Tools::SpawnAgent
       }
      names << DiscourseAi::Agents::Tools::SpawnAgent.name
    end
    names.concat(self.class.builtin_tool_ids_by_function_name(builtin_ids).keys)
  end

  def remove_destroyed_agent_from_subagents
    affected_agents = AiAgent.where("? = ANY(subagent_ids)", id)
    affected_agents.update_all(
      AiAgent.sanitize_sql_array(["subagent_ids = array_remove(subagent_ids, ?)", id]),
    )
  end

  def fixed_engine
    errors.add(:external_bot, :invalid) if will_save_change_to_external_bot?
    errors.add(:user_id, :invalid) if external_bot? && will_save_change_to_user_id?
  end

  def external_bot_configuration
    if new_record? || will_save_change_to_user_id? || (enabled? && will_save_change_to_enabled?)
      if !interactive_speaker?
        errors.add(:base, I18n.t("discourse_ai.ai_bot.agents.interactive_bot_required"))
      elsif LlmModel.exists?(user_id:)
        errors.add(:base, I18n.t("discourse_ai.ai_bot.agents.bot_already_connected"))
      else
        bot_user_not_already_connected
      end
    end
    errors.add(:title_llm_model_id, :invalid) if title_llm_model_id && title_llm_model.blank?
  end

  def bot_user_not_already_connected
    return if user_id.blank?

    # The partial index cannot prevent a concurrent regular agent from sharing this bot.
    User.where(id: [user_id, user_id_in_database].compact).order(:id).lock.load
    connections = self.class.where(user_id:).where.not(id:)
    connections = connections.where(external_bot: true) if !external_bot?
    if connections.exists?
      errors.add(:base, I18n.t("discourse_ai.ai_bot.agents.bot_already_connected"))
    end
  end

  def bot_user_supported
    return if user_id.blank? || supports_bot_user?

    errors.add(:base, I18n.t("discourse_ai.ai_bot.agents.bot_user_unsupported"))
  end

  def forced_default_llm_preconditions(configuration)
    if configuration[:force_default_llm] && configuration[:default_llm_id].blank?
      errors.add(:base, I18n.t("discourse_ai.ai_bot.agents.forced_default_llm_required"))
    end
  end

  def system_agent_unchangeable
    error_msg = I18n.t("discourse_ai.ai_bot.agents.cannot_edit_system_agent")

    if top_p_changed? || temperature_changed? || system_prompt_changed? || name_changed? ||
         description_changed? || subagent_ids_changed?
      errors.add(:base, error_msg)
    elsif tools_changed?
      old_tools = tools_change[0]
      new_tools = tools_change[1]

      old_tool_names = old_tools.map { |t| t.is_a?(Array) ? t[0] : t }.to_set
      new_tool_names = new_tools.map { |t| t.is_a?(Array) ? t[0] : t }.to_set

      errors.add(:base, error_msg) if old_tool_names != new_tool_names
    elsif response_format_changed?
      old_format = response_format_change[0].map { |f| f["key"] }.to_set
      new_format = response_format_change[1].map { |f| f["key"] }.to_set

      errors.add(:base, error_msg) if old_format != new_format
    elsif examples_changed?
      old_examples = examples_change[0].flatten.to_set
      new_examples = examples_change[1].flatten.to_set

      errors.add(:base, error_msg) if old_examples != new_examples
    end
  end

  def ensure_not_system
    if system
      errors.add(:base, I18n.t("discourse_ai.ai_bot.agents.cannot_delete_system_agent"))
      throw :abort
    end
  end

  def well_formated_examples
    return if examples.blank?

    if examples.is_a?(Array) &&
         examples.all? { |e| e.is_a?(Array) && e.length == 2 && e.all?(&:present?) }
      return
    end

    errors.add(:examples, I18n.t("discourse_ai.agents.malformed_examples"))
  end
end

# == Schema Information
#
# Table name: ai_agents
#
#  id                          :bigint           not null, primary key
#  allow_chat_channel_mentions :boolean          default(FALSE), not null
#  allow_chat_direct_messages  :boolean          default(FALSE), not null
#  allow_personal_messages     :boolean          default(TRUE), not null
#  allow_topic_mentions        :boolean          default(FALSE), not null
#  allowed_group_ids           :integer          default([]), not null, is an Array
#  compression_threshold       :integer          default(80), not null
#  description                 :string(2000)     not null
#  enabled                     :boolean          default(TRUE), not null
#  examples                    :jsonb
#  external_bot                :boolean          default(FALSE), not null
#  force_default_llm           :boolean          default(FALSE), not null
#  forced_tool_count           :integer          default(-1), not null
#  max_turn_tokens             :integer
#  name                        :string(100)      not null
#  priority                    :boolean          default(FALSE), not null
#  rag_chunk_overlap_tokens    :integer          default(10), not null
#  rag_chunk_tokens            :integer          default(374), not null
#  rag_conversation_chunks     :integer          default(10), not null
#  require_approval            :boolean          default(FALSE), not null
#  response_format             :jsonb
#  show_thinking               :boolean          default(TRUE), not null
#  subagent_ids                :bigint           default([]), not null, is an Array
#  system                      :boolean          default(FALSE), not null
#  system_prompt               :string(10000000) not null
#  temperature                 :float
#  thinking_effort             :string
#  tools                       :json             not null
#  top_p                       :float
#  vision_enabled              :boolean          default(FALSE), not null
#  vision_max_pixels           :integer          default(1048576), not null
#  created_at                  :datetime         not null
#  updated_at                  :datetime         not null
#  created_by_id               :integer
#  default_llm_id              :bigint
#  rag_llm_model_id            :bigint
#  title_llm_model_id          :bigint
#  user_id                     :integer
#
# Indexes
#
#  index_ai_agents_on_name     (name) UNIQUE
#  index_ai_agents_on_user_id  (user_id) UNIQUE WHERE external_bot
#

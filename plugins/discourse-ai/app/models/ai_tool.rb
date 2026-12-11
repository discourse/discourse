# frozen_string_literal: true

class AiTool < ActiveRecord::Base
  CUSTOM_CONTEXT_HOOK = "customContext"
  CUSTOM_SYSTEM_MESSAGE_HOOK = "customSystemMessage"
  SECRET_ALIAS_PATTERN = /\A[a-zA-Z0-9_]+\z/
  LEGACY_ARRAY_ITEM_TYPES = %w[array null object].freeze

  validates :name, presence: true, length: { maximum: 100 }, uniqueness: true
  validates :tool_name, presence: true, length: { maximum: 100 }
  validates :description, presence: true, length: { maximum: 1000 }
  validates :summary, presence: true, length: { maximum: 255 }
  validates :script, presence: true, length: { maximum: 100_000 }
  validates :created_by_id, presence: true
  validates :rag_chunk_tokens, numericality: { greater_than: 0 }
  validates :rag_chunk_overlap_tokens, numericality: { greater_than_or_equal_to: 0 }
  belongs_to :created_by, class_name: "User"
  belongs_to :rag_llm_model, class_name: "LlmModel"
  has_many :rag_document_fragments, dependent: :destroy, as: :target
  has_many :upload_references, as: :target, dependent: :destroy
  has_many :uploads, through: :upload_references
  has_many :secret_bindings,
           class_name: "AiToolSecretBinding",
           dependent: :destroy,
           inverse_of: :ai_tool
  before_save :set_image_generation_tool_flag
  before_update :regenerate_rag_fragments

  ALPHANUMERIC_PATTERN = /\A[a-zA-Z0-9_]+\z/

  validates :tool_name,
            format: {
              with: ALPHANUMERIC_PATTERN,
              message: I18n.t("discourse_ai.tools.name.characters"),
            }

  validate :validate_parameters_enum
  validate :validate_parameter_item_types
  validate :validate_secret_contracts
  validate :validate_assigned_function_name, on: :update

  def signature
    {
      name: function_call_name,
      description: description,
      parameters: parameters.map(&:symbolize_keys),
    }
  end

  # Backwards compatibility: if tool_name is not set (existing custom tools), use name
  def function_call_name
    tool_name.presence || name
  end

  def deferable?
    # keep possible prompt hooks upfront without running the script
    script.present? && !script.include?(CUSTOM_CONTEXT_HOOK) &&
      !script.include?(CUSTOM_SYSTEM_MESSAGE_HOOK)
  end

  def runner(parameters, llm:, bot_user:, context: nil, secret_bindings: nil)
    DiscourseAi::Agents::ToolRunner.new(
      parameters: parameters,
      llm: llm,
      bot_user: bot_user,
      context: context,
      tool: self,
      secret_bindings: secret_bindings,
    )
  end

  after_commit :bump_agent_cache

  def bump_agent_cache
    AiAgent.agent_cache.flush!
  end

  def regenerate_rag_fragments
    if rag_chunk_tokens_changed? || rag_chunk_overlap_tokens_changed?
      RagDocumentFragment.where(target: self).delete_all
    end
  end

  def image_generation_tool?
    is_image_generation_tool
  end

  def secret_contract_for(alias_name)
    return nil if alias_name.blank?

    normalized_alias = alias_name.to_s
    Array(secret_contracts).find do |contract|
      contract.is_a?(Hash) && contract.fetch("alias", contract[:alias]) == normalized_alias
    end
  end

  def secret_aliases
    Array(secret_contracts).filter_map do |contract|
      next if !contract.is_a?(Hash)

      contract.fetch("alias", contract[:alias]).to_s
    end
  end

  def missing_secret_aliases(bindings: nil)
    source_bindings = bindings || secret_bindings
    bound_aliases =
      source_bindings.each_with_object(Set.new) do |binding, aliases|
        alias_name =
          if binding.respond_to?(:[])
            binding[:alias] || binding["alias"]
          else
            binding.alias
          end
        secret_id =
          if binding.respond_to?(:[])
            binding[:ai_secret_id] || binding["ai_secret_id"]
          else
            binding.ai_secret_id
          end
        next if alias_name.blank? || secret_id.blank?

        aliases << alias_name.to_s
      end

    secret_aliases.reject { |alias_name| bound_aliases.include?(alias_name) }
  end

  def resolve_secret(alias_name, bindings: nil, secrets_cache: nil)
    normalized_alias = alias_name.to_s
    contract = secret_contract_for(normalized_alias)
    return nil, :alias_not_declared if contract.nil?

    source_bindings = bindings || secret_bindings
    binding =
      source_bindings.find do |item|
        if item.respond_to?(:[])
          (item[:alias] || item["alias"]).to_s == normalized_alias
        else
          item.alias.to_s == normalized_alias
        end
      end

    return nil, :missing_binding if binding.nil?

    secret_id =
      if binding.respond_to?(:[])
        (binding[:ai_secret_id] || binding["ai_secret_id"]).to_i
      else
        binding.ai_secret_id.to_i
      end
    secret = secrets_cache ? secrets_cache[secret_id] : AiSecret.find_by(id: secret_id)
    return nil, :secret_not_found if secret.nil?

    [secret.secret, nil]
  end

  def prune_orphan_bindings!
    valid = secret_aliases
    secret_bindings.where.not(alias: valid).destroy_all
  end

  def replace_secret_bindings!(bindings, created_by: nil)
    return if bindings.nil?

    normalized_bindings = normalize_secret_bindings(bindings)

    transaction do
      secret_bindings.destroy_all

      normalized_bindings.each do |binding|
        next if binding[:ai_secret_id].blank?

        secret_bindings.create!(
          alias: binding[:alias],
          ai_secret_id: binding[:ai_secret_id],
          created_by: created_by,
        )
      end
    end
  end

  private

  def normalize_secret_bindings(bindings)
    unless bindings.is_a?(Array)
      raise ArgumentError, I18n.t("discourse_ai.tools.secret_bindings.invalid_payload")
    end

    bindings.map do |binding|
      unless binding.respond_to?(:[])
        raise ArgumentError, I18n.t("discourse_ai.tools.secret_bindings.invalid_payload")
      end

      alias_name = (binding[:alias] || binding["alias"]).to_s
      secret_id = (binding[:ai_secret_id] || binding["ai_secret_id"]).presence

      { alias: alias_name, ai_secret_id: secret_id&.to_i }
    end
  end

  def set_image_generation_tool_flag
    has_prompt_parameter = parameters.is_a?(Array) && parameters.any? { |p| p["name"] == "prompt" }
    has_upload_create = script.include?("upload.create")
    has_chain_set_custom_raw = script.include?("chain.setCustomRaw")

    self.is_image_generation_tool =
      has_prompt_parameter && has_upload_create && has_chain_set_custom_raw
  end

  def validate_assigned_function_name
    return if !will_save_change_to_tool_name? && !will_save_change_to_name?

    AiAgent.lock_tool_configuration
    old_display_name, old_tool_name = self.class.where(id:).pick(:name, :tool_name)
    old_name = old_tool_name.presence || old_display_name
    new_tool_name = will_save_change_to_tool_name? ? tool_name : old_tool_name
    new_display_name = will_save_change_to_name? ? name : old_display_name
    new_name = new_tool_name.presence || new_display_name
    return if new_name.blank? || new_name == old_name
    if new_name.casecmp?(old_name) &&
         new_name.downcase != DiscourseAi::Agents::Tools::ViewImage.name
      return
    end

    if (agent = AiAgent.agent_with_tool_name_conflict(id, new_name))
      errors.add(:tool_name, :conflicts_with_agent, agent: agent.name)
    end
  end

  def validate_parameters_enum
    return unless parameters.is_a?(Array)

    parameters.each_with_index do |param, index|
      next if !param.is_a?(Hash) || !param.key?("enum")
      enum_values = param["enum"]

      if enum_values.empty?
        errors.add(
          :parameters,
          "Parameter '#{param["name"]}' at index #{index}: enum cannot be empty",
        )
        next
      end

      if enum_values.uniq.length != enum_values.length
        errors.add(
          :parameters,
          "Parameter '#{param["name"]}' at index #{index}: enum values must be unique",
        )
      end
    end
  end

  def validate_parameter_item_types
    return unless parameters.is_a?(Array)

    importing = Array(validation_context).include?(:import)
    saved_parameters = Array(parameters_in_database).dup
    supported_types = DiscourseAi::Completions::ToolDefinition::ParameterDefinition::ALLOWED_TYPES

    parameters.each do |param|
      next if !param.is_a?(Hash) || param["item_type"].nil?
      if param["type"] == "array"
        item_type = param["item_type"]
        if LEGACY_ARRAY_ITEM_TYPES.include?(item_type)
          next if importing

          saved_index =
            saved_parameters.index do |saved|
              saved.is_a?(Hash) &&
                saved.values_at("name", "type", "item_type") ==
                  param.values_at("name", "type", "item_type")
            end
          if saved_index
            saved_parameters.delete_at(saved_index)
            next
          end
        elsif supported_types.any? { |type| type.to_s == item_type }
          next
        end
      end

      errors.add(
        :parameters,
        I18n.t("discourse_ai.tools.invalid_parameter_item_type", name: param["name"]),
      )
    end
  end

  def validate_secret_contracts
    return if secret_contracts.blank?

    unless secret_contracts.is_a?(Array)
      errors.add(:secret_contracts, I18n.t("discourse_ai.tools.secret_contracts.invalid_payload"))
      return
    end

    aliases = []

    Array(secret_contracts).each_with_index do |contract, index|
      unless contract.is_a?(Hash)
        errors.add(
          :secret_contracts,
          I18n.t("discourse_ai.tools.secret_contracts.invalid_contract", index: index),
        )
        next
      end

      alias_name = contract.fetch("alias", contract[:alias]).to_s

      if alias_name.blank?
        errors.add(
          :secret_contracts,
          I18n.t("discourse_ai.tools.secret_contracts.alias_required", index: index),
        )
        next
      end

      if alias_name.length > 100
        errors.add(
          :secret_contracts,
          I18n.t("discourse_ai.tools.secret_contracts.alias_too_long", alias: alias_name),
        )
      end

      unless alias_name.match?(SECRET_ALIAS_PATTERN)
        errors.add(
          :secret_contracts,
          I18n.t("discourse_ai.tools.secret_contracts.alias_invalid", alias: alias_name),
        )
      end

      if aliases.include?(alias_name)
        errors.add(
          :secret_contracts,
          I18n.t("discourse_ai.tools.secret_contracts.alias_not_unique", alias: alias_name),
        )
      else
        aliases << alias_name
      end
    end
  end

  # Load a JavaScript file from the ai_tool_scripts directory
  def self.load_script(filename)
    path = File.join(__dir__, "../../lib/ai_tool_scripts", filename)
    File.read(path)
  end

  def self.preamble
    load_script("preamble.js")
  end

  def self.presets
    (
      [
        {
          preset_id: "browse_web_jina",
          name: "Browse Web",
          tool_name: "browse_web",
          description: "Browse the web as a markdown document",
          parameters: [
            { name: "url", type: "string", required: true, description: "The URL to browse" },
          ],
          script: "#{preamble}\n#{load_script("presets/browse_web_jina.js")}",
        },
        {
          preset_id: "exchange_rate",
          name: "Exchange Rate",
          tool_name: "exchange_rate",
          description: "Get current exchange rates for various currencies",
          parameters: [
            {
              name: "base_currency",
              type: "string",
              required: true,
              description: "The base currency code (e.g., USD, EUR)",
            },
            {
              name: "target_currency",
              type: "string",
              required: true,
              description: "The target currency code (e.g., EUR, JPY)",
            },
            { name: "amount", type: "number", description: "Amount to convert eg: 123.45" },
          ],
          script: "#{preamble}\n#{load_script("presets/exchange_rate.js")}",
          summary: "Get current exchange rates between two currencies",
        },
        {
          preset_id: "stock_quote",
          name: "Stock Quote (AlphaVantage)",
          tool_name: "stock_quote",
          description: "Get real-time stock quote information using AlphaVantage API",
          parameters: [
            {
              name: "symbol",
              type: "string",
              required: true,
              description: "The stock symbol (e.g., AAPL, GOOGL)",
            },
          ],
          secret_contracts: [{ alias: "alphavantage_api_key" }],
          script: "#{preamble}\n#{load_script("presets/stock_quote.js")}",
          summary: "Get real-time stock quotes using AlphaVantage API",
        },
      ] + image_generation_presets +
        [
          {
            preset_id: "empty_tool",
            script: "#{preamble}\n#{load_script("presets/empty_tool.js")}",
          },
        ]
    ).map do |preset|
      preset[:preset_name] = I18n.t("discourse_ai.tools.presets.#{preset[:preset_id]}.name")
      preset
    end
  end

  def self.image_urls_parameter
    {
      name: "image_urls",
      type: "array",
      item_type: "string",
      required: false,
      description:
        "Optional array of image upload short URLs for image editing mode (e.g. upload://abc123def456.jpeg)",
    }
  end

  def self.openai_image_preset(preset_id:, tool_name:, model:, model_name:, strength:)
    {
      preset_id:,
      name: model_name,
      provider: "OpenAI",
      model_name:,
      tool_name:,
      description: "Generate and edit images using OpenAI's #{model_name}, best for #{strength}",
      parameters: [
        {
          name: "prompt",
          type: "string",
          required: true,
          description: "The text prompt for image generation",
        },
        {
          name: "size",
          type: "string",
          required: false,
          description:
            "Image size: 1024x1024 (square), 1536x1024 (landscape) or 1024x1536 (portrait)",
        },
        {
          name: "quality",
          type: "string",
          required: false,
          description: "Image quality: low, medium, high or auto (default)",
        },
        image_urls_parameter,
      ],
      secret_contracts: [{ alias: "openai_api_key" }],
      script:
        "#{preamble}\nconst model = #{model.to_json};\n#{load_script("presets/image_generation/openai.js")}",
      summary: "Generate images with OpenAI #{model_name}",
      category: "image_generation",
    }
  end

  def self.gemini_image_preset(preset_id:, tool_name:, model:, name:, strength:)
    {
      preset_id:,
      name:,
      provider: "Google",
      model_name: name,
      tool_name:,
      description: "Generate and edit images using Google's #{name}, best for #{strength}",
      parameters: [
        {
          name: "prompt",
          type: "string",
          required: true,
          description: "The text prompt for image generation",
        },
        {
          name: "aspect_ratio",
          type: "string",
          required: false,
          description: "Aspect ratio such as 1:1 (default), 16:9, 9:16, 4:3, 3:4 or 21:9",
        },
        image_urls_parameter,
      ],
      secret_contracts: [{ alias: "google_api_key" }],
      script:
        "#{preamble}\nconst model = #{model.to_json};\n#{load_script("presets/image_generation/gemini.js")}",
      summary: "Generate images with Google #{name}",
      category: "image_generation",
    }
  end

  def self.image_generation_presets
    [
      { preset_id: "image_generation_category", is_category: true, category: "image_generation" },
      {
        preset_id: "image_generation_custom",
        name: "Custom",
        tool_name: "image_generation_custom",
        description: "Configure a custom image generation API",
        parameters: [
          {
            name: "prompt",
            type: "string",
            required: true,
            description: "The text prompt for image generation",
          },
        ],
        script: "#{preamble}\n#{load_script("presets/image_generation/custom.js")}",
        summary: "Custom image generation",
        category: "image_generation",
      },
      openai_image_preset(
        preset_id: "image_generation_openai",
        tool_name: "image_generation_openai",
        model: "gpt-image-2.6-flare",
        model_name: "GPT Image 2.6 Flare",
        strength: "fast, high quality everyday images",
      ),
      openai_image_preset(
        preset_id: "image_generation_openai_sunburst",
        tool_name: "image_generation_openai_sunburst",
        model: "gpt-image-2.6-sunburst",
        model_name: "GPT Image 2.6 Sunburst",
        strength: "detailed images and precise edits",
      ),
      gemini_image_preset(
        preset_id: "image_generation_gemini",
        tool_name: "image_generation_gemini",
        model: "gemini-nano-banana-2.1",
        name: "Nano Banana 2.1",
        strength: "fast, efficient image generation and editing",
      ),
      gemini_image_preset(
        preset_id: "image_generation_gemini_pro",
        tool_name: "image_generation_gemini_pro",
        model: "gemini-3-pro-image",
        name: "Nano Banana Pro",
        strength: "complex compositions and accurate text in images",
      ),
      {
        preset_id: "image_generation_flux",
        name: "FLUX 1.1 Pro",
        provider: "Together.ai",
        model_name: "FLUX 1.1 Pro",
        tool_name: "image_generation",
        description:
          "Generate images using the FLUX 1.1 Pro model from Black Forest Labs via Together.ai",
        parameters: [
          {
            name: "prompt",
            type: "string",
            required: true,
            description: "The text prompt for image generation",
          },
          {
            name: "seed",
            type: "number",
            required: false,
            description: "Optional seed for random number generation",
          },
          {
            name: "image_urls",
            type: "array",
            item_type: "string",
            required: false,
            description:
              "Optional array of image upload short URLs for image editing mode (e.g. upload://abc123def456.jpeg)",
          },
        ],
        secret_contracts: [{ alias: "together_api_key" }],
        script: "#{preamble}\n#{load_script("presets/image_generation/flux_together.js")}",
        summary: "Generate images with FLUX 1.1 Pro",
        category: "image_generation",
      },
      {
        preset_id: "image_generation_flux2",
        name: "FLUX 2 Pro",
        provider: "Black Forest Labs",
        model_name: "FLUX 2 Pro",
        tool_name: "image_generation_flux2",
        description:
          "Generate and edit images using FLUX 2 Pro directly via Black Forest Labs API. Supports multi-image editing.",
        parameters: [
          {
            name: "prompt",
            type: "string",
            required: true,
            description: "The text prompt for image generation or editing",
          },
          {
            name: "seed",
            type: "number",
            required: false,
            description: "Optional seed for reproducible results",
          },
          {
            name: "image_urls",
            type: "array",
            item_type: "string",
            required: false,
            description:
              "Optional array of image upload short URLs for image editing mode (e.g. upload://abc123def456.jpeg)",
          },
        ],
        secret_contracts: [{ alias: "bfl_api_key" }],
        script: "#{preamble}\n#{load_script("presets/image_generation/flux_2_bfl.js")}",
        summary: "Generate and edit images with FLUX 2 Pro",
        category: "image_generation",
      },
    ]
  end
end

# == Schema Information
#
# Table name: ai_tools
#
#  id                       :bigint           not null, primary key
#  description              :string           not null
#  enabled                  :boolean          default(TRUE), not null
#  is_image_generation_tool :boolean          default(FALSE), not null
#  name                     :string           not null
#  parameters               :jsonb            not null
#  rag_chunk_overlap_tokens :integer          default(10), not null
#  rag_chunk_tokens         :integer          default(374), not null
#  script                   :text             not null
#  secret_contracts         :jsonb            not null
#  summary                  :string           not null
#  tool_name                :string(100)      default(""), not null
#  created_at               :datetime         not null
#  updated_at               :datetime         not null
#  created_by_id            :integer          not null
#  rag_llm_model_id         :bigint
#

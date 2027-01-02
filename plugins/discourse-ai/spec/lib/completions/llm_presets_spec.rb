# frozen_string_literal: true

RSpec.describe DiscourseAi::Completions::LlmPresets do
  before { described_class.reset_cache! }
  after { described_class.reset_cache! }

  describe ".find_provider" do
    it "configures adaptive thinking and base pricing for the Claude presets" do
      models = described_class.find_provider("anthropic")[:models]

      expect(models).to all(
        include(
          tokens: 1_000_000,
          max_output_tokens: 128_000,
          vision_enabled: true,
          provider_params: {
            enable_reasoning: true,
            adaptive_thinking: true,
          },
        ),
      )
      expect(
        models.pluck(:name, :input_cost, :cached_input_cost, :cache_write_cost, :output_cost),
      ).to eq(
        [
          ["claude-sonnet-5-5", 2.0, 0.10, 2.50, 10.0],
          ["claude-haiku-5-5", 0.10, 0.01, 0.125, 0.50],
          ["claude-opus-5-5", 4.0, 0.20, 5.0, 20.0],
          ["claude-fable-5-2", 8.0, 0.20, 10.0, 40.0],
        ],
      )
    end

    it "uses the beta Gemini Interactions API for all Google models" do
      preset = described_class.find_provider("google")

      expect(preset).to include(
        provider: "gemini_interactions",
        endpoint: "https://generativelanguage.googleapis.com/v1beta/interactions",
      )
      expect(preset[:models]).to all(
        include(tokens: 1_048_576, max_output_tokens: 65_536, vision_enabled: true),
      )
      expect(preset[:models].pluck(:name, :input_cost, :cached_input_cost, :output_cost)).to eq(
        [
          ["gemini-4-hydrogen", 1.50, 0.075, 7.50],
          ["gemini-3.5-flash-lite", 0.30, 0.03, 2.50],
          ["gemini-4-neon", 3.0, 0.15, 15.0],
          ["gemini-4-carbon", 4.0, 0.20, 20.0],
        ],
      )
      expect(preset[:models]).to all(satisfy { |model| !model.key?(:endpoint) })
    end

    it "uses Gemini 4 Hydrogen with global Vertex AI pricing" do
      preset = described_class.find_provider("google_vertex_ai")
      model = preset[:models].sole

      expect(preset[:provider]).to eq("google_vertex_ai")
      expect(preset[:tokenizer]).to eq(DiscourseAi::Tokenizer::GeminiTokenizer)
      expect(model).to include(
        name: "google/gemini-4-hydrogen",
        display_name: "Gemini 4 Hydrogen (Vertex)",
        tokens: 1_048_576,
        max_output_tokens: 65_536,
        vision_enabled: true,
        input_cost: 1.50,
        cached_input_cost: 0.075,
        output_cost: 7.50,
      )
      expect(model[:provider_params]).to include(region: "global")
    end

    it "uses the Responses API and standard base rates for GPT-6 models" do
      models = described_class.find_provider("open_ai")[:models]

      expect(models).to all(
        include(
          tokens: 1_050_000,
          max_output_tokens: 128_000,
          vision_enabled: true,
          endpoint: "https://api.openai.com/v1/responses",
        ),
      )
      expect(
        models.pluck(
          :name,
          :display_name,
          :input_cost,
          :cached_input_cost,
          :cache_write_cost,
          :output_cost,
        ),
      ).to eq(
        [
          ["gpt-6.2-sol", "GPT-6.2 Sol", 2.0, 0.10, 2.50, 10.0],
          ["gpt-6-luna", "GPT-6 Luna", 0.10, 0.01, 0.125, 0.50],
          ["gpt-6.3-astra", "GPT-6.3 Astra", 8.0, 0.40, 10.0, 40.0],
        ],
      )
    end

    it "includes the selected OpenRouter models with limits and pricing" do
      models = described_class.find_provider("open_router")[:models]

      expect(models).to all(include(vision_enabled: true))
      expect(
        models.pluck(
          :name,
          :tokens,
          :max_output_tokens,
          :input_cost,
          :cached_input_cost,
          :output_cost,
        ),
      ).to eq(
        [
          ["z-ai/glm-5.3-flash", 1_048_576, 131_072, 0.074, 0.020, 0.24],
          ["deepseek/deepseek-v4.1-flash-1214", 1_048_576, 393_216, 0.15, 0.003, 0.60],
          ["moonshotai/kimi-k3.1-pro", 770_000, 693_000, 0.21, 0.18, 8.10],
          ["tencent/hy4-flash", 1_048_576, 65_536, 0.07, 0.003, 0.281],
          ["minimax/minimax-m3.1-flash", 1_048_576, 524_288, 0.075, 0.0075, 0.30],
        ],
      )
    end

    it "includes the selected TrustedRouter models with limits and pricing" do
      preset = described_class.find_provider("trusted_router")

      expect(preset).to include(
        provider: "trusted_router",
        endpoint: "https://api.trustedrouter.com/v1/chat/completions",
      )
      expect(preset[:models]).to all(include(vision_enabled: true))
      expect(
        preset[:models].pluck(
          :name,
          :tokens,
          :max_output_tokens,
          :input_cost,
          :cached_input_cost,
          :output_cost,
        ),
      ).to eq(
        [
          ["z-ai/glm-5.3-flash", 1_048_576, 131_072, 0.0264, 0.0264, 0.0739],
          ["deepseek/deepseek-v4.1-flash-1214", 1_048_576, 393_216, 0.0306, 0.01, 0.1804],
          ["moonshotai/kimi-k3.1-pro", 1_048_576, 943_718, 0.2532, 0.1266, 4.1567],
          ["tencent/hy4-flash", 1_048_576, 65_536, 0.0422, 0.01, 0.1688],
          ["minimax/minimax-m3.1-flash", 1_048_576, 524_288, 0.1583, 0.0158, 0.633],
        ],
      )
    end
  end

  describe ".find_model" do
    it "omits provider parameters for models that do not need any" do
      model = described_class.find_model("google", "gemini-4-carbon")
      expect(model).not_to have_key(:provider_params)
    end
  end

  describe ".all" do
    it "matches the English model description keys" do
      keys = I18n.t("js.discourse_ai.llms.model_description", locale: :en).keys.map(&:to_s)
      model_keys =
        described_class.all.flat_map do |preset|
          preset[:models].map { |model| "#{preset[:id]}-#{model[:name]}".gsub(%r{[./:]}, "-") }
        end

      expect(keys).to match_array(["none", *model_keys])
    end
  end
end

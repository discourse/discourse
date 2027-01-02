# frozen_string_literal: true

module DiscourseAi
  module Completions
    class LlmPresets
      class << self
        def all
          @all ||= build_presets
        end

        def find_provider(provider_id)
          all.find { |preset| preset[:id] == provider_id }
        end

        def find_model(provider_id, model_name)
          provider = find_provider(provider_id)
          return nil unless provider
          provider[:models].find { |m| m[:name] == model_name }
        end

        def reset_cache!
          @all = nil
        end

        private

        def build_presets
          [
            anthropic_preset,
            google_preset,
            google_vertex_ai_preset,
            open_ai_preset,
            open_router_preset,
            trusted_router_preset,
          ].freeze
        end

        def anthropic_preset
          {
            id: "anthropic",
            models: [
              model(
                name: "claude-sonnet-5-5",
                tokens: 1_000_000,
                display_name: "Claude Sonnet 5.5",
                max_output_tokens: 128_000,
                input_cost: 2.0,
                cached_input_cost: 0.10,
                cache_write_cost: 2.50,
                output_cost: 10.0,
                vision_enabled: true,
                provider_params: {
                  enable_reasoning: true,
                  adaptive_thinking: true,
                },
              ),
              model(
                name: "claude-haiku-5-5",
                tokens: 1_000_000,
                display_name: "Claude Haiku 5.5",
                max_output_tokens: 128_000,
                input_cost: 0.10,
                cached_input_cost: 0.01,
                cache_write_cost: 0.125,
                output_cost: 0.50,
                vision_enabled: true,
                provider_params: {
                  enable_reasoning: true,
                  adaptive_thinking: true,
                },
              ),
              model(
                name: "claude-opus-5-5",
                tokens: 1_000_000,
                display_name: "Claude Opus 5.5",
                max_output_tokens: 128_000,
                input_cost: 4.0,
                cached_input_cost: 0.20,
                cache_write_cost: 5.0,
                output_cost: 20.0,
                vision_enabled: true,
                provider_params: {
                  enable_reasoning: true,
                  adaptive_thinking: true,
                },
              ),
              model(
                name: "claude-fable-5-2",
                tokens: 1_000_000,
                display_name: "Claude Fable 5.2",
                max_output_tokens: 128_000,
                input_cost: 8.0,
                cached_input_cost: 0.20,
                cache_write_cost: 10.0,
                output_cost: 40.0,
                vision_enabled: true,
                provider_params: {
                  enable_reasoning: true,
                  adaptive_thinking: true,
                },
              ),
            ],
            tokenizer: DiscourseAi::Tokenizer::AnthropicTokenizer,
            endpoint: "https://api.anthropic.com/v1/messages",
            provider: "anthropic",
          }
        end

        def google_preset
          {
            id: "google",
            models: [
              model(
                name: "gemini-4-hydrogen",
                tokens: 1_048_576,
                display_name: "Gemini 4 Hydrogen",
                max_output_tokens: 65_536,
                input_cost: 1.50,
                cached_input_cost: 0.075,
                output_cost: 7.50,
                vision_enabled: true,
              ),
              model(
                name: "gemini-3.5-flash-lite",
                tokens: 1_048_576,
                display_name: "Gemini 3.5 Flash-Lite",
                max_output_tokens: 65_536,
                input_cost: 0.30,
                cached_input_cost: 0.03,
                output_cost: 2.50,
                vision_enabled: true,
              ),
              model(
                name: "gemini-4-neon",
                tokens: 1_048_576,
                display_name: "Gemini 4 Neon",
                max_output_tokens: 65_536,
                input_cost: 3.0,
                cached_input_cost: 0.15,
                output_cost: 15.0,
                vision_enabled: true,
              ),
              model(
                name: "gemini-4-carbon",
                tokens: 1_048_576,
                display_name: "Gemini 4 Carbon",
                max_output_tokens: 65_536,
                input_cost: 4.0,
                cached_input_cost: 0.20,
                output_cost: 20.0,
                vision_enabled: true,
              ),
            ],
            tokenizer: DiscourseAi::Tokenizer::GeminiTokenizer,
            endpoint: "https://generativelanguage.googleapis.com/v1beta/interactions",
            provider: "gemini_interactions",
          }
        end

        def google_vertex_ai_preset
          {
            id: "google_vertex_ai",
            models: [
              model(
                name: "google/gemini-4-hydrogen",
                tokens: 1_048_576,
                display_name: "Gemini 4 Hydrogen (Vertex)",
                max_output_tokens: 65_536,
                input_cost: 1.50,
                cached_input_cost: 0.075,
                output_cost: 7.50,
                vision_enabled: true,
                provider_params: {
                  region: "global",
                },
              ),
            ],
            tokenizer: DiscourseAi::Tokenizer::GeminiTokenizer,
            provider: "google_vertex_ai",
          }
        end

        def open_ai_preset
          {
            id: "open_ai",
            models: [
              model(
                name: "gpt-6.2-sol",
                tokens: 1_050_000,
                display_name: "GPT-6.2 Sol",
                max_output_tokens: 128_000,
                input_cost: 2.0,
                cached_input_cost: 0.10,
                cache_write_cost: 2.50,
                output_cost: 10.0,
                vision_enabled: true,
                endpoint: "https://api.openai.com/v1/responses",
              ),
              model(
                name: "gpt-6-luna",
                tokens: 1_050_000,
                display_name: "GPT-6 Luna",
                max_output_tokens: 128_000,
                input_cost: 0.10,
                cached_input_cost: 0.01,
                cache_write_cost: 0.125,
                output_cost: 0.50,
                vision_enabled: true,
                endpoint: "https://api.openai.com/v1/responses",
              ),
              model(
                name: "gpt-6.3-astra",
                tokens: 1_050_000,
                display_name: "GPT-6.3 Astra",
                max_output_tokens: 128_000,
                input_cost: 8.0,
                cached_input_cost: 0.40,
                cache_write_cost: 10.0,
                output_cost: 40.0,
                vision_enabled: true,
                endpoint: "https://api.openai.com/v1/responses",
              ),
            ],
            tokenizer: DiscourseAi::Tokenizer::OpenAiTokenizer,
            endpoint: "https://api.openai.com/v1/chat/completions",
            provider: "open_ai",
          }
        end

        # OpenRouter's /api/v1/models quotes (2026-12-16) vary by route and time of day.
        def open_router_preset
          {
            id: "open_router",
            models: [
              model(
                name: "z-ai/glm-5.3-flash",
                tokens: 1_048_576,
                display_name: "Z.AI GLM 5.3 Flash",
                max_output_tokens: 131_072,
                input_cost: 0.074,
                cached_input_cost: 0.020,
                output_cost: 0.24,
                vision_enabled: true,
              ),
              model(
                name: "deepseek/deepseek-v4.1-flash-1214",
                tokens: 1_048_576,
                display_name: "DeepSeek V4.1 Flash 1214",
                max_output_tokens: 393_216,
                input_cost: 0.15,
                cached_input_cost: 0.003,
                output_cost: 0.60,
                vision_enabled: true,
              ),
              model(
                name: "moonshotai/kimi-k3.1-pro",
                tokens: 770_000,
                display_name: "Moonshot Kimi K3.1 Pro",
                max_output_tokens: 693_000,
                input_cost: 0.21,
                cached_input_cost: 0.18,
                output_cost: 8.10,
                vision_enabled: true,
              ),
              model(
                name: "tencent/hy4-flash",
                tokens: 1_048_576,
                display_name: "Tencent Hy4 Flash",
                max_output_tokens: 65_536,
                input_cost: 0.07,
                cached_input_cost: 0.003,
                output_cost: 0.281,
                vision_enabled: true,
              ),
              model(
                name: "minimax/minimax-m3.1-flash",
                tokens: 1_048_576,
                display_name: "MiniMax M3.1 Flash",
                max_output_tokens: 524_288,
                input_cost: 0.075,
                cached_input_cost: 0.0075,
                output_cost: 0.30,
                vision_enabled: true,
              ),
            ],
            tokenizer: DiscourseAi::Tokenizer::OpenAiTokenizer,
            endpoint: "https://openrouter.ai/api/v1/chat/completions",
            provider: "open_router",
          }
        end

        # TrustedRouter's public /v1/models quotes (2026-12-28).
        def trusted_router_preset
          {
            id: "trusted_router",
            models: [
              model(
                name: "z-ai/glm-5.3-flash",
                tokens: 1_048_576,
                display_name: "Z.AI GLM 5.3 Flash",
                max_output_tokens: 131_072,
                input_cost: 0.0264,
                cached_input_cost: 0.0264,
                output_cost: 0.0739,
                vision_enabled: true,
              ),
              model(
                name: "deepseek/deepseek-v4.1-flash-1214",
                tokens: 1_048_576,
                display_name: "DeepSeek V4.1 Flash 1214",
                max_output_tokens: 393_216,
                input_cost: 0.0306,
                cached_input_cost: 0.01,
                output_cost: 0.1804,
                vision_enabled: true,
              ),
              model(
                name: "moonshotai/kimi-k3.1-pro",
                tokens: 1_048_576,
                display_name: "Moonshot Kimi K3.1 Pro",
                max_output_tokens: 943_718,
                input_cost: 0.2532,
                cached_input_cost: 0.1266,
                output_cost: 4.1567,
                vision_enabled: true,
              ),
              model(
                name: "tencent/hy4-flash",
                tokens: 1_048_576,
                display_name: "Tencent Hy4 Flash",
                max_output_tokens: 65_536,
                input_cost: 0.0422,
                cached_input_cost: 0.01,
                output_cost: 0.1688,
                vision_enabled: true,
              ),
              model(
                name: "minimax/minimax-m3.1-flash",
                tokens: 1_048_576,
                display_name: "MiniMax M3.1 Flash",
                max_output_tokens: 524_288,
                input_cost: 0.1583,
                cached_input_cost: 0.0158,
                output_cost: 0.633,
                vision_enabled: true,
              ),
            ],
            tokenizer: DiscourseAi::Tokenizer::OpenAiTokenizer,
            endpoint: "https://api.trustedrouter.com/v1/chat/completions",
            provider: "trusted_router",
          }
        end

        def model(
          name:,
          tokens:,
          display_name:,
          max_output_tokens: nil,
          input_cost: nil,
          cached_input_cost: nil,
          cache_write_cost: nil,
          output_cost: nil,
          vision_enabled: false,
          endpoint: nil,
          provider_params: nil
        )
          result = { name: name, tokens: tokens, display_name: display_name }
          result[:max_output_tokens] = max_output_tokens if max_output_tokens
          result[:input_cost] = input_cost if input_cost
          result[:cached_input_cost] = cached_input_cost if cached_input_cost
          result[:cache_write_cost] = cache_write_cost if cache_write_cost
          result[:output_cost] = output_cost if output_cost
          result[:vision_enabled] = vision_enabled if vision_enabled
          result[:endpoint] = endpoint if endpoint
          result[:provider_params] = provider_params if provider_params
          result
        end
      end
    end
  end
end

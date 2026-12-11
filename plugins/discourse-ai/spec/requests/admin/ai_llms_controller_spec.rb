# frozen_string_literal: true

RSpec.describe DiscourseAi::Admin::AiLlmsController do
  fab!(:admin)

  before do
    enable_current_plugin
    sign_in(admin)
    SiteSetting.ai_bot_enabled = true
  end

  describe "GET #index" do
    fab!(:llm_model)
    fab!(:llm_model2, :llm_model)
    fab!(:ai_agent) do
      Fabricate(
        :ai_agent,
        name: "Cool agent",
        force_default_llm: true,
        default_llm_id: llm_model2.id,
      )
    end

    fab!(:group)
    fab!(:quota) { Fabricate(:llm_quota, llm_model: llm_model, group: group) }
    fab!(:quota2) { Fabricate(:llm_quota, llm_model: llm_model, group: Fabricate(:group)) }

    it "includes quotas in serialized response" do
      get "/admin/plugins/discourse-ai/ai-llms.json"

      expect(response.status).to eq(200)

      llms = response.parsed_body["ai_llms"]
      expect(llms.length).to eq(2)

      model = llms.find { |m| m["id"] == llm_model.id }
      expect(model["llm_quotas"]).to be_present
      expect(model["llm_quotas"].length).to eq(2)
      expect(model["llm_quotas"].map { |q| q["id"] }).to contain_exactly(quota.id, quota2.id)
    end

    it "includes all available providers metadata" do
      get "/admin/plugins/discourse-ai/ai-llms.json"
      expect(response).to be_successful

      expect(response.parsed_body["meta"]["providers"]).to contain_exactly(
        *DiscourseAi::Completions::Llm.provider_names,
      )
    end

    it "includes provider capabilities metadata" do
      get "/admin/plugins/discourse-ai/ai-llms.json"
      expect(response).to be_successful

      capabilities = response.parsed_body["meta"]["provider_capabilities"]
      expect(capabilities.dig("google_vertex_ai", "requires_configured_url")).to eq(false)
      expect(capabilities.dig("aws_bedrock", "requires_configured_url")).to eq(false)
      expect(capabilities.dig("aws_bedrock_converse", "requires_configured_url")).to eq(false)
      expect(capabilities.dig("anthropic", "requires_configured_url")).to eq(true)
    end

    it "includes OpenAI reasoning controls metadata" do
      get "/admin/plugins/discourse-ai/ai-llms.json"
      expect(response).to be_successful

      open_ai_params = response.parsed_body.dig("meta", "provider_params", "open_ai")
      expect(open_ai_params["reasoning_effort"]).to include(
        "type" => "enum",
        "values" => %w[default none minimal low medium high xhigh max],
        "default" => "default",
      )
      expect(open_ai_params["reasoning_mode"]).to include(
        "type" => "enum",
        "values" => %w[default standard pro],
        "default" => "default",
      )

      azure_params = response.parsed_body.dig("meta", "provider_params", "azure")
      expect(azure_params["reasoning_effort"]).to include(
        "type" => "enum",
        "values" => %w[default none minimal low medium high xhigh max],
        "default" => "default",
      )
      expect(azure_params).not_to have_key("reasoning_mode")
    end

    it "includes vLLM reasoning controls metadata" do
      get "/admin/plugins/discourse-ai/ai-llms.json"
      expect(response).to be_successful

      vllm_params = response.parsed_body.dig("meta", "provider_params", "vllm")
      expect(vllm_params["reasoning_parser"]["values"]).to contain_exactly(
        { "id" => "default", "name" => "Server default" },
        { "id" => "deepseek_r1", "name" => "deepseek_r1" },
        { "id" => "qwen3", "name" => "qwen3" },
        { "id" => "deepseek_v3", "name" => "deepseek_v3" },
        { "id" => "deepseek_v4", "name" => "deepseek_v4" },
        { "id" => "gemma4", "name" => "gemma4" },
        { "id" => "granite", "name" => "granite" },
        { "id" => "glm45", "name" => "glm45" },
        { "id" => "hunyuan_a13b", "name" => "hunyuan_a13b" },
        { "id" => "cohere_command3", "name" => "cohere_command3" },
        { "id" => "ernie45", "name" => "ernie45" },
        { "id" => "holo2", "name" => "holo2" },
        { "id" => "minimax_m2_append_think", "name" => "minimax_m2_append_think" },
      )
      expect(vllm_params["thinking_override"]["values"]).to contain_exactly(
        { "id" => "default", "name" => "Server default" },
        { "id" => "on", "name" => "Force on" },
        { "id" => "off", "name" => "Force off" },
      )
      expect(vllm_params["reasoning_effort"]["values"]).to contain_exactly(
        { "id" => "default", "name" => "Server default" },
        { "id" => "none", "name" => "None" },
        { "id" => "low", "name" => "Low" },
        { "id" => "medium", "name" => "Medium" },
        { "id" => "high", "name" => "High" },
      )
      expect(vllm_params["thinking_token_budget"]["type"]).to eq("number")
      expect(vllm_params).not_to have_key("enable_thinking")
    end

    it "includes Gemini service tier metadata" do
      get "/admin/plugins/discourse-ai/ai-llms.json"
      expect(response).to be_successful

      google_params = response.parsed_body.dig("meta", "provider_params", "google")
      expect(google_params["service_tier"]).to include(
        "type" => "enum",
        "values" => %w[default standard flex priority],
        "default" => "default",
      )
    end

    it "lists enabled features on appropriate LLMs" do
      SiteSetting.ai_bot_enabled = true
      SiteSetting.ai_bot_enabled_llms = llm_model.id.to_s
      fake_model = assign_fake_provider_to(:ai_default_llm_model)

      # setting the setting calls the model
      DiscourseAi::Completions::Llm.with_prepared_responses(["OK"]) do
        SiteSetting.ai_helper_proofreader_agent = ai_agent.id
        SiteSetting.ai_helper_enabled = true
      end

      DiscourseAi::Completions::Llm.with_prepared_responses(["OK"]) do
        SiteSetting.ai_summarization_enabled = true
      end

      DiscourseAi::Completions::Llm.with_prepared_responses(["OK"]) do
        SiteSetting.ai_embeddings_semantic_search_enabled = true
      end

      get "/admin/plugins/discourse-ai/ai-llms.json"

      llms = response.parsed_body["ai_llms"]

      model_json = llms.find { |m| m["id"] == llm_model.id }
      expect(model_json["used_by"]).to contain_exactly(
        { "type" => "ai_bot", "id" => DiscourseAi::Configuration::Module::BOT_ID },
      )

      model2_json = llms.find { |m| m["id"] == llm_model2.id }

      expect(model2_json["used_by"]).to contain_exactly(
        { "type" => "ai_agent", "name" => "Cool agent", "id" => ai_agent.id },
        {
          "type" => "ai_helper",
          "name" => "Proofread text",
          "id" => DiscourseAi::Configuration::Module::AI_HELPER_ID,
        },
      )

      model3_json = llms.find { |m| m["id"] == fake_model.id }

      expect(model3_json["used_by"]).to contain_exactly(
        {
          "type" => "ai_summarization",
          "id" => DiscourseAi::Configuration::Module::SUMMARIZATION_ID,
        },
        {
          "type" => "ai_embeddings_semantic_search",
          "id" => DiscourseAi::Configuration::Module::EMBEDDINGS_ID,
        },
      )
    end
  end

  describe "POST #create" do
    let(:valid_attrs) do
      {
        display_name: "My cool LLM",
        name: "gpt-3.5",
        provider: "open_ai",
        url: "https://test.test/v1/chat/completions",
        api_key: "test",
        tokenizer: "DiscourseAi::Tokenizer::OpenAiTokenizer",
        max_prompt_tokens: 16_000,
      }
    end

    context "with quotas" do
      let(:group) { Fabricate(:group) }
      let(:quota_params) do
        [
          {
            group_id: group.id,
            max_tokens: 1000,
            max_usages: 10,
            max_cost: "1.25",
            duration_seconds: 86_400,
          },
        ]
      end

      it "creates model with quotas" do
        post "/admin/plugins/discourse-ai/ai-llms.json",
             params: {
               ai_llm: valid_attrs.merge(llm_quotas: quota_params),
             }

        expect(response.status).to eq(201)
        created_model = LlmModel.last
        expect(created_model.llm_quotas.count).to eq(1)
        quota = created_model.llm_quotas.first
        expect(quota.max_tokens).to eq(1000)
        expect(quota.max_cost).to eq(BigDecimal("1.25"))
        expect(quota.group_id).to eq(group.id)
      end
    end

    context "with valid attributes" do
      it "maps legacy create requests to native or disabled mode" do
        post "/admin/plugins/discourse-ai/ai-llms.json",
             params: {
               ai_llm: valid_attrs.merge(display_name: "Legacy native", vision_enabled: true),
             }
        native = LlmModel.find(response.parsed_body.dig("ai_llm", "id"))

        post "/admin/plugins/discourse-ai/ai-llms.json",
             params: {
               ai_llm: valid_attrs.merge(display_name: "Legacy disabled", vision_enabled: false),
             }
        disabled = LlmModel.find(response.parsed_body.dig("ai_llm", "id"))

        expect([native.vision_mode, disabled.vision_mode]).to eq(%w[native disabled])
      end

      it "rejects a null explicit vision mode" do
        post "/admin/plugins/discourse-ai/ai-llms.json",
             params: {
               ai_llm: valid_attrs.merge(vision_mode: nil, vision_enabled: true),
             }

        expect(response).to have_http_status(:unprocessable_entity)
        expect(LlmModel.where(display_name: valid_attrs[:display_name])).not_to exist
      end

      it "creates disabled, native, and delegated vision modes" do
        native_target = Fabricate(:llm_model, vision_enabled: true)

        post "/admin/plugins/discourse-ai/ai-llms.json",
             params: {
               ai_llm: valid_attrs.merge(display_name: "Disabled", vision_mode: "disabled"),
             }
        disabled = LlmModel.find(response.parsed_body.dig("ai_llm", "id"))

        post "/admin/plugins/discourse-ai/ai-llms.json",
             params: {
               ai_llm: valid_attrs.merge(display_name: "Native", vision_mode: "native"),
             }
        native = LlmModel.find(response.parsed_body.dig("ai_llm", "id"))

        post "/admin/plugins/discourse-ai/ai-llms.json",
             params: {
               ai_llm:
                 valid_attrs.merge(
                   display_name: "Delegated",
                   vision_mode: "delegated",
                   vision_llm_model_id: native_target.id,
                 ),
             }
        delegated = LlmModel.find(response.parsed_body.dig("ai_llm", "id"))

        expect([disabled.vision_mode, native.vision_mode, delegated.vision_mode]).to eq(
          %w[disabled native delegated],
        )
        expect(delegated.vision_llm_model).to eq(native_target)
      end

      it "creates a new LLM model" do
        post "/admin/plugins/discourse-ai/ai-llms.json", params: { ai_llm: valid_attrs }
        response_body = response.parsed_body

        created_model = response_body["ai_llm"]

        expect(created_model["display_name"]).to eq(valid_attrs[:display_name])
        expect(created_model["name"]).to eq(valid_attrs[:name])
        expect(created_model["provider"]).to eq(valid_attrs[:provider])
        expect(created_model["tokenizer"]).to eq(valid_attrs[:tokenizer])
        expect(created_model["max_prompt_tokens"]).to eq(valid_attrs[:max_prompt_tokens])

        model = LlmModel.find(created_model["id"])
        expect(model.display_name).to eq(valid_attrs[:display_name])
      end

      it "stores cache_write_cost" do
        attrs = valid_attrs.merge(cache_write_cost: 0.25)

        post "/admin/plugins/discourse-ai/ai-llms.json", params: { ai_llm: attrs }

        expect(response.status).to eq(201)
        expect(LlmModel.last.cache_write_cost).to eq(0.25)
        expect(response.parsed_body["ai_llm"]["cache_write_cost"]).to eq(0.25)
      end

      it "stores allowed_attachment_types" do
        attrs = valid_attrs.merge(allowed_attachment_types: %w[pdf docx])

        post "/admin/plugins/discourse-ai/ai-llms.json", params: { ai_llm: attrs }

        expect(response.status).to eq(201)
        model = LlmModel.last
        expect(model.allowed_attachment_types).to contain_exactly("pdf", "docx")
        expect(response.parsed_body["ai_llm"]["allowed_attachment_types"]).to contain_exactly(
          "pdf",
          "docx",
        )
      end

      it "logs staff action when creating an LLM model" do
        # Log the creation
        post "/admin/plugins/discourse-ai/ai-llms.json", params: { ai_llm: valid_attrs }
        expect(response.status).to eq(201)

        # Now verify the log was created with the right subject
        history =
          UserHistory.where(
            action: UserHistory.actions[:custom_staff],
            custom_type: "create_ai_llm_model",
          ).last
        expect(history).to be_present
        expect(history.subject).to eq(valid_attrs[:display_name]) # Verify subject is set to display_name
      end

      it "creates an LLM without a user while bot conversations are configured" do
        selectable_model = Fabricate(:llm_model)
        SiteSetting.ai_bot_enabled = true
        SiteSetting.ai_bot_enabled_llms = selectable_model.id.to_s

        expect do
          post "/admin/plugins/discourse-ai/ai-llms.json", params: { ai_llm: valid_attrs }
        end.not_to change { User.count }

        expect(LlmModel.last.user_id).to be_nil
      end

      it "stores provider-specific config params" do
        provider_params = { organization: "Discourse" }

        post "/admin/plugins/discourse-ai/ai-llms.json",
             params: {
               ai_llm: valid_attrs.merge(provider_params: provider_params),
             }

        created_model = LlmModel.last

        expect(created_model.lookup_custom_param("organization")).to eq(
          provider_params[:organization],
        )
      end

      it "stores reasoning configuration for custom model names" do
        provider_params = { reasoning_effort: "max", reasoning_mode: "pro" }
        attrs =
          valid_attrs.merge(
            name: "future-reasoning-deployment",
            url: "https://api.openai.com/v1/responses",
            provider_params: provider_params,
          )

        post "/admin/plugins/discourse-ai/ai-llms.json", params: { ai_llm: attrs }

        expect(response.status).to eq(201)
        expect(LlmModel.last.provider_params).to eq(provider_params.stringify_keys)
      end

      it "allows standard reasoning mode with Chat Completions" do
        attrs = valid_attrs.merge(provider_params: { reasoning_mode: "standard" })

        post "/admin/plugins/discourse-ai/ai-llms.json", params: { ai_llm: attrs }

        expect(response.status).to eq(201)
        expect(LlmModel.last.provider_params["reasoning_mode"]).to eq("standard")
      end

      it "does not store nested hash values in provider_params" do
        provider_params = { organization: { nested: "injected_value" } }

        post "/admin/plugins/discourse-ai/ai-llms.json",
             params: {
               ai_llm: valid_attrs.merge(provider_params: provider_params),
             }

        expect(response.status).to eq(201)
        created_model = LlmModel.last
        expect(created_model.lookup_custom_param("organization")).not_to be_a(Hash)
      end

      it "ignores parameters not associated with that provider" do
        provider_params = { access_key_id: "random_key" }

        post "/admin/plugins/discourse-ai/ai-llms.json",
             params: {
               ai_llm: valid_attrs.merge(provider_params: provider_params),
             }

        created_model = LlmModel.last

        expect(created_model.lookup_custom_param("access_key_id")).to be_nil
      end
    end

    context "with invalid attributes" do
      it "rejects pro reasoning mode without a Responses API configuration" do
        attrs = valid_attrs.merge(provider_params: { reasoning_mode: "pro" })

        post "/admin/plugins/discourse-ai/ai-llms.json", params: { ai_llm: attrs }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to contain_exactly(
          I18n.t("discourse_ai.llm_models.reasoning_mode_requirements"),
        )
      end

      it "doesn't create a model" do
        post "/admin/plugins/discourse-ai/ai-llms.json",
             params: {
               ai_llm: valid_attrs.except(:url),
             }

        created_model = LlmModel.last

        expect(created_model).to be_nil
      end
    end

    context "with provider-specific params" do
      it "doesn't create a model if a Bedrock param is missing" do
        post "/admin/plugins/discourse-ai/ai-llms.json",
             params: {
               ai_llm:
                 valid_attrs.merge(
                   provider: "aws_bedrock",
                   provider_params: {
                     region: "us-east-1",
                   },
                 ),
             }

        created_model = LlmModel.last

        expect(response.status).to eq(422)
        expect(created_model).to be_nil
      end

      it "creates the model if all required provider params are present" do
        post "/admin/plugins/discourse-ai/ai-llms.json",
             params: {
               ai_llm:
                 valid_attrs.merge(
                   provider: "aws_bedrock",
                   provider_params: {
                     region: "us-east-1",
                     access_key_id: "test",
                   },
                 ),
             }

        created_model = LlmModel.last

        expect(response.status).to eq(201)
        expect(created_model.lookup_custom_param("region")).to eq("us-east-1")
        expect(created_model.lookup_custom_param("access_key_id")).to eq("test")
      end

      it "supports boolean values" do
        post "/admin/plugins/discourse-ai/ai-llms.json",
             params: {
               ai_llm:
                 valid_attrs.merge(
                   provider: "vllm",
                   provider_params: {
                     disable_system_prompt: true,
                   },
                 ),
             }

        created_model = LlmModel.last

        expect(response.status).to eq(201)
        expect(created_model.lookup_custom_param("disable_system_prompt")).to eq(true)
      end

      it "stores vLLM reasoning provider params" do
        post "/admin/plugins/discourse-ai/ai-llms.json",
             params: {
               ai_llm:
                 valid_attrs.merge(
                   provider: "vllm",
                   provider_params: {
                     reasoning_parser: "qwen3",
                     thinking_override: "off",
                     reasoning_effort: "medium",
                     thinking_token_budget: "1024",
                     enable_thinking: true,
                     unknown_param: "ignored",
                   },
                 ),
             }

        created_model = LlmModel.last

        expect(response.status).to eq(201)
        expect(created_model.provider_params).to include(
          "reasoning_parser" => "qwen3",
          "thinking_override" => "off",
          "reasoning_effort" => "medium",
          "thinking_token_budget" => "1024",
        )
        expect(created_model.provider_params).not_to include("enable_thinking", "unknown_param")
      end

      it "sanitizes vLLM params when reasoning parser is inactive" do
        post "/admin/plugins/discourse-ai/ai-llms.json",
             params: {
               ai_llm:
                 valid_attrs.merge(
                   provider: "vllm",
                   provider_params: {
                     reasoning_parser: "default",
                     thinking_override: "on",
                     reasoning_effort: "high",
                     thinking_token_budget: "1024",
                   },
                 ),
             }

        created_model = LlmModel.last

        expect(response.status).to eq(201)
        expect(created_model.provider_params["thinking_override"]).to eq("default")
        expect(created_model.provider_params["reasoning_effort"]).to eq("default")
        expect(created_model.provider_params["thinking_token_budget"]).to be_nil
      end

      it "casts hash-form checkbox fields to booleans" do
        post "/admin/plugins/discourse-ai/ai-llms.json",
             params: {
               ai_llm:
                 valid_attrs.merge(
                   provider: "anthropic",
                   provider_params: {
                     enable_reasoning: "true",
                     adaptive_thinking: "false",
                   },
                 ),
             }

        expect(response.status).to eq(201)
        created_model = LlmModel.last
        expect(created_model.provider_params["enable_reasoning"]).to eq(true)
        expect(created_model.provider_params["adaptive_thinking"]).to eq(false)
      end

      it "sanitizes dependent params when parent is inactive" do
        post "/admin/plugins/discourse-ai/ai-llms.json",
             params: {
               ai_llm:
                 valid_attrs.merge(
                   provider: "anthropic",
                   provider_params: {
                     enable_reasoning: false,
                     adaptive_thinking: true,
                     reasoning_tokens: 10_000,
                   },
                 ),
             }

        expect(response.status).to eq(201)
        created_model = LlmModel.last
        expect(created_model.provider_params["adaptive_thinking"]).to be_nil
        expect(created_model.provider_params["reasoning_tokens"]).to be_nil
      end
    end
  end

  describe "PUT #update" do
    fab!(:llm_model)

    context "with valid update params" do
      let(:update_attrs) { { provider: "anthropic" } }

      it "preserves legacy delegated updates and clears stale targets when switching modes" do
        native_target = Fabricate(:llm_model, vision_enabled: true)
        llm_model.update!(vision_llm_model: native_target)

        put "/admin/plugins/discourse-ai/ai-llms/#{llm_model.id}.json",
            params: {
              ai_llm: {
                vision_enabled: false,
              },
            }
        expect(llm_model.reload.vision_mode).to eq("delegated")

        put "/admin/plugins/discourse-ai/ai-llms/#{llm_model.id}.json",
            params: {
              ai_llm: {
                display_name: "Still delegated",
              },
            }
        expect(llm_model.reload.vision_mode).to eq("delegated")

        put "/admin/plugins/discourse-ai/ai-llms/#{llm_model.id}.json",
            params: {
              ai_llm: {
                vision_enabled: true,
              },
            }
        expect(llm_model.reload.vision_mode).to eq("delegated")

        replacement_target = Fabricate(:llm_model, vision_enabled: true)
        put "/admin/plugins/discourse-ai/ai-llms/#{llm_model.id}.json",
            params: {
              ai_llm: {
                vision_llm_model_id: replacement_target.id,
              },
            }
        expect(llm_model.reload.vision_llm_model).to eq(replacement_target)

        put "/admin/plugins/discourse-ai/ai-llms/#{llm_model.id}.json",
            params: {
              ai_llm: {
                vision_mode: "native",
                vision_llm_model_id: native_target.id,
              },
            }

        expect(llm_model.reload.vision_mode).to eq("native")
        expect(llm_model.vision_llm_model_id).to be_nil
      end

      context "with quotas" do
        it "updates quotas correctly" do
          group1 = Fabricate(:group)
          group2 = Fabricate(:group)
          group3 = Fabricate(:group)

          _quota1 =
            Fabricate(
              :llm_quota,
              llm_model: llm_model,
              group: group1,
              max_tokens: 1000,
              max_usages: 10,
              duration_seconds: 86_400,
            )
          _quota2 =
            Fabricate(
              :llm_quota,
              llm_model: llm_model,
              group: group2,
              max_tokens: 2000,
              max_usages: 20,
              duration_seconds: 86_400,
            )

          put "/admin/plugins/discourse-ai/ai-llms/#{llm_model.id}.json",
              params: {
                ai_llm: {
                  llm_quotas: [
                    {
                      group_id: group1.id,
                      max_tokens: 1500,
                      max_usages: 15,
                      max_cost: "1.50",
                      duration_seconds: 43_200,
                    },
                    {
                      group_id: group3.id,
                      max_tokens: 3000,
                      max_usages: 30,
                      max_cost: "3.00",
                      duration_seconds: 86_400,
                    },
                  ],
                },
              }

          expect(response.status).to eq(200)

          llm_model.reload
          expect(llm_model.llm_quotas.count).to eq(2)

          updated_quota1 = llm_model.llm_quotas.find_by(group: group1)
          expect(updated_quota1.max_tokens).to eq(1500)
          expect(updated_quota1.max_usages).to eq(15)
          expect(updated_quota1.max_cost).to eq(BigDecimal("1.5"))
          expect(updated_quota1.duration_seconds).to eq(43_200)

          expect(llm_model.llm_quotas.find_by(group: group2)).to be_nil

          new_quota = llm_model.llm_quotas.find_by(group: group3)
          expect(new_quota).to be_present
          expect(new_quota.max_tokens).to eq(3000)
          expect(new_quota.max_usages).to eq(30)
          expect(new_quota.max_cost).to eq(BigDecimal("3.0"))
          expect(new_quota.duration_seconds).to eq(86_400)
        end

        it "returns validation errors for invalid quota limits" do
          group1 = Fabricate(:group)
          group2 = Fabricate(:group)
          quota =
            Fabricate(
              :llm_quota,
              llm_model: llm_model,
              group: group1,
              max_tokens: 1000,
              max_usages: nil,
              max_cost: "1.50",
              duration_seconds: 86_400,
            )
          other_quota = Fabricate(:llm_quota, llm_model: llm_model, group: group2)

          put "/admin/plugins/discourse-ai/ai-llms/#{llm_model.id}.json",
              params: {
                ai_llm: {
                  llm_quotas: [
                    {
                      group_id: group1.id,
                      max_tokens: 0,
                      max_usages: nil,
                      max_cost: "1.50",
                      duration_seconds: 86_400,
                    },
                  ],
                },
              }

          expect(response.status).to eq(422)
          expect(response.parsed_body["errors"]).to include("Max tokens must be greater than 0")
          expect(quota.reload.max_tokens).to eq(1000)
          expect(LlmQuota.exists?(other_quota.id)).to eq(true)
        end

        it "clears optional quota limits when blank values are submitted" do
          group = Fabricate(:group)
          quota =
            Fabricate(
              :llm_quota,
              llm_model: llm_model,
              group: group,
              max_tokens: 1000,
              max_usages: 10,
              max_cost: "1.50",
              duration_seconds: 86_400,
            )

          put "/admin/plugins/discourse-ai/ai-llms/#{llm_model.id}.json",
              params: {
                ai_llm: {
                  llm_quotas: [
                    {
                      group_id: group.id,
                      max_tokens: "",
                      max_usages: "",
                      max_cost: "2.50",
                      duration_seconds: 86_400,
                    },
                  ],
                },
              }

          expect(response.status).to eq(200)
          expect(quota.reload.max_tokens).to be_nil
          expect(quota.max_usages).to be_nil
          expect(quota.max_cost).to eq(BigDecimal("2.5"))
        end
      end

      it "updates the model" do
        put "/admin/plugins/discourse-ai/ai-llms/#{llm_model.id}.json",
            params: {
              ai_llm: update_attrs,
            }

        expect(response.status).to eq(200)
        expect(llm_model.reload.provider).to eq(update_attrs[:provider])
      end

      it "logs staff action when updating an LLM model" do
        # The initial provider is different from the update
        original_provider = llm_model.provider
        display_name = llm_model.display_name

        # Perform the update
        put "/admin/plugins/discourse-ai/ai-llms/#{llm_model.id}.json",
            params: {
              ai_llm: update_attrs,
            }

        expect(response.status).to eq(200)

        # Now verify the log was created with the right subject
        history =
          UserHistory.where(
            action: UserHistory.actions[:custom_staff],
            custom_type: "update_ai_llm_model",
          ).last
        expect(history).to be_present
        expect(history.subject).to eq(display_name) # Verify subject is set to display_name
      end

      it "returns a 404 if there is no model with the given Id" do
        put "/admin/plugins/discourse-ai/ai-llms/9999999.json"

        expect(response.status).to eq(404)
      end

      it "does not create a user when an LLM becomes selectable" do
        SiteSetting.ai_bot_enabled_llms = llm_model.id.to_s

        expect do
          put "/admin/plugins/discourse-ai/ai-llms/#{llm_model.id}.json",
              params: {
                ai_llm: update_attrs,
              }
        end.not_to change { User.count }

        expect(llm_model.reload.user_id).to be_nil
      end

      it "preserves a legacy user when an LLM is no longer selectable" do
        legacy_user = Fabricate(:user)
        llm_model.update_columns(user_id: legacy_user.id)
        SiteSetting.ai_bot_enabled_llms = ""

        put "/admin/plugins/discourse-ai/ai-llms/#{llm_model.id}.json",
            params: {
              ai_llm: update_attrs,
            }

        expect(llm_model.reload.user_id).to eq(legacy_user.id)
        expect(legacy_user.reload).to be_active
      end
    end

    context "with invalid update params" do
      it "doesn't update the model" do
        put "/admin/plugins/discourse-ai/ai-llms/#{llm_model.id}.json",
            params: {
              ai_llm: {
                url: "",
              },
            }

        expect(response.status).to eq(422)
      end
    end

    context "with provider-specific params" do
      it "updates provider-specific config params" do
        provider_params = { organization: "Discourse" }

        put "/admin/plugins/discourse-ai/ai-llms/#{llm_model.id}.json",
            params: {
              ai_llm: {
                provider_params: provider_params,
              },
            }

        expect(llm_model.reload.lookup_custom_param("organization")).to eq(
          provider_params[:organization],
        )
      end

      it "ignores parameters not associated with that provider" do
        provider_params = { access_key_id: "random_key" }

        put "/admin/plugins/discourse-ai/ai-llms/#{llm_model.id}.json",
            params: {
              ai_llm: {
                provider_params: provider_params,
              },
            }

        expect(llm_model.reload.lookup_custom_param("access_key_id")).to be_nil
      end
    end
  end

  describe "POST #test" do
    let(:test_attrs) do
      {
        name: "llama3",
        provider: "hugging_face",
        url: "https://test.test/v1/chat/completions",
        api_key: "test",
        tokenizer: "DiscourseAi::Tokenizer::Llama3Tokenizer",
        max_prompt_tokens: 2_000,
      }
    end

    it "does not route via GET to prevent CSRF" do
      DiscourseAi::Completions::Llm.with_prepared_responses(%w[a a]) do
        get "/admin/plugins/discourse-ai/ai-llms/test.json", params: { ai_llm: test_attrs }
        expect(response.status).to eq(404)
      end
    end

    context "when we can contact the model" do
      it "returns a success true flag" do
        DiscourseAi::Completions::Llm.with_prepared_responses(%w[a a]) do
          post "/admin/plugins/discourse-ai/ai-llms/test.json", params: { ai_llm: test_attrs }

          expect(response).to be_successful
          expect(response.parsed_body["success"]).to eq(true)
        end
      end
    end

    context "when we cannot contact the model" do
      it "returns a success false flag and the error message" do
        error_message = {
          error:
            "Input validation error: `inputs` tokens + `max_new_tokens` must be <= 1512. Given: 30 `inputs` tokens and 3984 `max_new_tokens`",
          error_type: "validation",
        }

        error =
          DiscourseAi::Completions::Endpoints::Base::CompletionFailed.new(error_message.to_json)

        DiscourseAi::Completions::Llm.with_prepared_responses([error]) do
          post "/admin/plugins/discourse-ai/ai-llms/test.json", params: { ai_llm: test_attrs }

          expect(response).to be_successful
          expect(response.parsed_body["success"]).to eq(false)
          expect(response.parsed_body["error"]).to eq(error_message.to_json)
          expect(response.parsed_body["failed_mode"]).to eq("non_streaming")
        end
      end

      it "reports a streaming failure when only the streaming probe fails" do
        error = DiscourseAi::Completions::Endpoints::Base::CompletionFailed.new("stream broken")

        DiscourseAi::Completions::Llm.with_prepared_responses(["a", error]) do
          post "/admin/plugins/discourse-ai/ai-llms/test.json", params: { ai_llm: test_attrs }

          expect(response).to be_successful
          expect(response.parsed_body["success"]).to eq(false)
          expect(response.parsed_body["error"]).to eq("stream broken")
          expect(response.parsed_body["failed_mode"]).to eq("streaming")
        end
      end
    end

    context "when config is invalid" do
      it "returns a success false with the validation error" do
        post "/admin/plugins/discourse-ai/ai-llms/test.json",
             params: {
               ai_llm: test_attrs.except(:max_prompt_tokens),
             }

        expect(response).to be_successful
        expect(response.parsed_body["success"]).to eq(false)
        expect(response.parsed_body["validation_errors"]).to contain_exactly(
          "Context window is not a number",
        )
      end
    end

    context "when testing a seeded model" do
      fab!(:seeded_llm) { Fabricate(:fake_model, id: -200) }

      it "tests the existing model directly instead of using params" do
        DiscourseAi::Completions::Llm.with_prepared_responses(%w[a a]) do
          post "/admin/plugins/discourse-ai/ai-llms/test.json",
               params: {
                 ai_llm: {
                   id: seeded_llm.id,
                 },
               }

          expect(response).to be_successful
          expect(response.parsed_body["success"]).to eq(true)
        end
      end
    end
  end

  describe "DELETE #destroy" do
    fab!(:llm_model)

    it "destroys the requested ai_agent" do
      expect {
        delete "/admin/plugins/discourse-ai/ai-llms/#{llm_model.id}.json"

        expect(response).to have_http_status(:no_content)
      }.to change(LlmModel, :count).by(-1)
    end

    it "logs staff action when deleting an LLM model" do
      # Capture the model details before deletion for comparison
      model_display_name = llm_model.display_name

      # Delete the model
      delete "/admin/plugins/discourse-ai/ai-llms/#{llm_model.id}.json"
      expect(response).to have_http_status(:no_content)

      # Now verify the log was created with the right subject
      history =
        UserHistory.where(
          action: UserHistory.actions[:custom_staff],
          custom_type: "delete_ai_llm_model",
        ).last
      expect(history).to be_present
      expect(history.subject).to eq(model_display_name) # Verify subject is set to display_name
    end

    it "returns a conflict when another model delegates vision to the target" do
      llm_model.update!(vision_enabled: true)
      dependent =
        Fabricate(:llm_model, display_name: "Dependent model", vision_llm_model: llm_model)

      delete "/admin/plugins/discourse-ai/ai-llms/#{llm_model.id}.json"

      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body["errors"].join).to include(dependent.display_name)
    end

    it "clears the site default only after the administrator confirms" do
      SiteSetting.ai_bot_enabled = false
      site_default = assign_fake_provider_to(:ai_default_llm_model)
      model_path = "/admin/plugins/discourse-ai/ai-llms/#{site_default.id}"

      get "#{model_path}/deletion.json"

      expect(response.parsed_body).to eq("clear_site_default" => true)

      delete "#{model_path}.json"

      expect(response).to have_http_status(:conflict)
      expect(SiteSetting.ai_default_llm_model).to eq(site_default.id.to_s)

      delete "#{model_path}.json", params: { clear_site_default: true }

      expect(response).to have_http_status(:no_content)
      expect(SiteSetting.ai_default_llm_model).to eq("")
      expect(SiteSetting.history_for(:ai_default_llm_model).last.acting_user_id).to eq(admin.id)
      expect(LlmModel.exists?(site_default.id)).to eq(false)
    end

    it "preserves the site default if a feature starts using it after confirmation is shown" do
      SiteSetting.ai_bot_enabled = false
      site_default = assign_fake_provider_to(:ai_default_llm_model)
      model_path = "/admin/plugins/discourse-ai/ai-llms/#{site_default.id}"
      get "#{model_path}/deletion.json"
      expect(response.parsed_body).to eq("clear_site_default" => true)

      SiteSetting.ai_ask_ai_enabled = true
      delete "#{model_path}.json", params: { clear_site_default: true }

      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body["errors"]).to eq(
        [I18n.t("discourse_ai.llm.delete_site_default_in_use")],
      )
      expect(SiteSetting.ai_default_llm_model).to eq(site_default.id.to_s)
      expect(LlmModel.exists?(site_default.id)).to eq(true)
    end

    it "blocks deletion of a model used to read images from agent uploads" do
      llm_model.update!(vision_enabled: true)
      agent = Fabricate(:ai_agent, rag_llm_model: llm_model)

      get "/admin/plugins/discourse-ai/ai-llms/#{llm_model.id}/deletion.json"

      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body["errors"].join).to include(agent.name)
    end

    context "with llms configured" do
      fab!(:ai_agent) { Fabricate(:ai_agent, default_llm_id: llm_model.id) }

      it "validates the model is not in use" do
        delete "/admin/plugins/discourse-ai/ai-llms/#{llm_model.id}.json"
        expect(response.status).to eq(409)
        expect(llm_model.reload).to eq(llm_model)
      end

      it "reassigns agents to the confirmed site default before deleting the model" do
        site_default = assign_fake_provider_to(:ai_default_llm_model)
        title_agent =
          Fabricate(
            :ai_agent,
            external_bot: true,
            user: Fabricate(:bot, interactive_bot: true),
            title_llm_model: llm_model,
          )
        ai_agent.update!(force_default_llm: true)
        model_path = "/admin/plugins/discourse-ai/ai-llms/#{llm_model.id}"

        get "#{model_path}/deletion.json"

        expect(response.parsed_body).to include(
          "replacement_model" => {
            "id" => site_default.id,
            "name" => site_default.display_name,
          },
          "agent_names" => [ai_agent.name, title_agent.name].sort,
        )
        token = response.parsed_body.fetch("agent_list_token")

        new_default = assign_fake_provider_to(:ai_default_llm_model)
        delete "#{model_path}.json",
               params: {
                 replacement_model_id: site_default.id,
                 agent_list_token: token,
               }

        expect(response).to have_http_status(:conflict)
        expect(ai_agent.reload.default_llm_id).to eq(llm_model.id)

        get "#{model_path}/deletion.json"
        delete "#{model_path}.json",
               params: {
                 replacement_model_id: new_default.id,
                 agent_list_token: response.parsed_body.fetch("agent_list_token"),
               }

        expect(response).to have_http_status(:no_content)
        expect(ai_agent.reload).to have_attributes(
          default_llm_id: new_default.id,
          force_default_llm: true,
        )
        expect(title_agent.reload.title_llm_model_id).to eq(new_default.id)
        expect(LlmModel.exists?(llm_model.id)).to eq(false)
      end

      it "requires a new confirmation when another agent starts using the model" do
        site_default = assign_fake_provider_to(:ai_default_llm_model)
        model_path = "/admin/plugins/discourse-ai/ai-llms/#{llm_model.id}"
        get "#{model_path}/deletion.json"
        token = response.parsed_body.fetch("agent_list_token")

        added_agent = Fabricate(:ai_agent, default_llm: llm_model)
        delete "#{model_path}.json",
               params: {
                 replacement_model_id: site_default.id,
                 agent_list_token: token,
               }

        expect(response).to have_http_status(:conflict)
        expect(response.parsed_body["errors"]).to eq(
          [I18n.t("discourse_ai.llm.delete_agents_changed")],
        )
        expect(added_agent.reload.default_llm_id).to eq(llm_model.id)
        expect(ai_agent.reload.default_llm_id).to eq(llm_model.id)
      end

      it "keeps the model and agent selections when an agent cannot use the site default" do
        model = Fabricate(:gemini_model)
        ai_agent.update!(default_llm: model)
        tool_agent =
          Fabricate(
            :ai_agent,
            default_llm: model,
            force_default_llm: true,
            tools: ["native-web_search"],
          )
        site_default = assign_fake_provider_to(:ai_default_llm_model)

        get "/admin/plugins/discourse-ai/ai-llms/#{model.id}/deletion.json"
        delete "/admin/plugins/discourse-ai/ai-llms/#{model.id}.json",
               params: {
                 replacement_model_id: site_default.id,
                 agent_list_token: response.parsed_body.fetch("agent_list_token"),
               }

        expect(response).to have_http_status(:conflict)
        expect(response.parsed_body["errors"].join).to include(tool_agent.name)
        expect(ai_agent.reload.default_llm_id).to eq(model.id)
        expect(LlmModel.exists?(model.id)).to eq(true)
      end
    end

    it "preserves a legacy user when deleting the model" do
      legacy_user = Fabricate(:user)
      llm_model.update_columns(user_id: legacy_user.id)

      delete "/admin/plugins/discourse-ai/ai-llms/#{llm_model.id}.json"

      expect(response).to have_http_status(:no_content)
      expect(legacy_user.reload).to be_present
    end
  end
end

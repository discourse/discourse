# frozen_string_literal: true

RSpec.describe LlmModel do
  before { enable_current_plugin }

  describe "user association" do
    fab!(:model, :llm_model)
    fab!(:legacy_user, :user)

    it "rejects new attachments and replacement of a legacy attachment" do
      new_model = Fabricate.build(:llm_model, user: legacy_user)
      expect(new_model).not_to be_valid

      model.update_columns(user_id: legacy_user.id)
      expect(model).to be_valid

      replacement = Fabricate(:user)
      model.user = replacement
      expect(model).not_to be_valid
    end

    it "allows clearing a legacy attachment" do
      model.update_columns(user_id: legacy_user.id)

      expect { model.update!(user: nil) }.to change { model.reload.user_id }.from(
        legacy_user.id,
      ).to(nil)
      expect(
        UserCustomField.exists?(
          user_id: legacy_user.id,
          name: DiscourseAi::AiBot::HISTORICAL_AI_USER_CUSTOM_FIELD,
        ),
      ).to eq(true)
    end

    it "preserves the identity of a legacy model user when the model is deleted" do
      model.update_columns(user_id: legacy_user.id)

      model.destroy!

      expect(
        UserCustomField.exists?(
          user_id: legacy_user.id,
          name: DiscourseAi::AiBot::HISTORICAL_AI_USER_CUSTOM_FIELD,
        ),
      ).to eq(true)
    end
  end

  describe "api_key" do
    fab!(:llm_model, :seeded_model)

    it "uses the environment variable instead of the database value for a seeded LLM" do
      ENV["DISCOURSE_AI_SEEDED_LLM_API_KEY_2"] = "blabla"
      expect(llm_model.api_key).to eq("blabla")
    ensure
      ENV.delete("DISCOURSE_AI_SEEDED_LLM_API_KEY_2")
    end

    context "with a plugin modifier" do
      fab!(:custom_model, :llm_model)
      let(:plugin) { Plugin::Instance.new }
      let(:modifier) { Proc.new { |key, model| "plugin-key-#{model.id.abs}-#{key}" } }

      before do
        DiscoursePluginRegistry.register_modifier(
          plugin,
          LlmModel::SEEDED_API_KEY_MODIFIER,
          &modifier
        )
      end

      after do
        DiscoursePluginRegistry.unregister_modifier(
          plugin,
          LlmModel::SEEDED_API_KEY_MODIFIER,
          &modifier
        )
      end

      it "lets the plugin supply the key for a seeded LLM" do
        expect(llm_model.api_key).to eq("plugin-key-2-DSC")
      end

      it "prefers the environment variable over the plugin" do
        ENV["DISCOURSE_AI_SEEDED_LLM_API_KEY_2"] = "blabla"
        expect(llm_model.api_key).to eq("blabla")
      ensure
        ENV.delete("DISCOURSE_AI_SEEDED_LLM_API_KEY_2")
      end

      it "leaves admin-created LLMs alone" do
        expect(custom_model.api_key).to eq("123")
      end

      it "sends the plugin key in completion requests" do
        model =
          Fabricate(
            :seeded_model,
            id: -3,
            provider: "open_ai",
            url: "https://cdck.test/v1/chat/completions",
          )
        stub_request(:post, "https://cdck.test/v1/chat/completions").to_return(
          status: 200,
          body: { choices: [{ message: { content: "hi" } }] }.to_json,
        )

        model.to_llm.generate("hello", user: Discourse.system_user)

        expect(WebMock).to have_requested(:post, "https://cdck.test/v1/chat/completions").with(
          headers: {
            "Authorization" => "Bearer plugin-key-3-DSC",
          },
        )
      end
    end
  end

  describe "#credit_system_enabled?" do
    fab!(:seeded_model)
    fab!(:regular_model, :llm_model)

    it "returns false for non-seeded models" do
      expect(regular_model.credit_system_enabled?).to be false
    end

    it "returns false for seeded models without credit allocation" do
      expect(seeded_model.credit_system_enabled?).to be false
    end

    it "returns true for seeded models with credit allocation" do
      Fabricate(:llm_credit_allocation, llm_model: seeded_model)
      expect(seeded_model.credit_system_enabled?).to be true
    end
  end

  describe "AWS Bedrock provider validation" do
    fab!(:bedrock_model, :bedrock_model)

    it "requires either access_key_id or role_arn" do
      # Should fail with neither
      bedrock_model.provider_params = { region: "us-east-1" }
      expect(bedrock_model.valid?).to be false
      expect(bedrock_model.errors[:base]).to include(
        I18n.t("discourse_ai.llm_models.bedrock_missing_auth"),
      )
    end

    it "is valid with access_key_id only" do
      bedrock_model.provider_params = { region: "us-east-1", access_key_id: "test_key" }
      expect(bedrock_model.valid?).to be true
    end

    it "is valid with role_arn only" do
      bedrock_model.provider_params = {
        region: "us-east-1",
        role_arn: "arn:aws:iam::123:role/test",
      }
      expect(bedrock_model.valid?).to be true
    end
  end

  describe "Google Vertex AI provider validation" do
    def build_vertex_model(provider_params)
      Fabricate.build(
        :llm_model,
        provider: "google_vertex_ai",
        tokenizer: "DiscourseAi::Tokenizer::GeminiTokenizer",
        name: "google/gemini-3.5-flash",
        url: nil,
        api_key: nil,
        provider_params: provider_params,
      )
    end

    it "does not require a URL or API key" do
      model = build_vertex_model(project_id: "discourse-project", region: "global")

      expect(model).to be_valid
    end

    it "requires region and project_id" do
      model = build_vertex_model({})

      expect(model).not_to be_valid
      expect(model.errors[:base]).to include(
        I18n.t("discourse_ai.llm_models.missing_provider_param", param: "region"),
        I18n.t("discourse_ai.llm_models.missing_provider_param", param: "project_id"),
      )
    end

    it "rejects regions that could redirect requests to another host" do
      model = build_vertex_model(project_id: "discourse-project", region: "evil.example/")

      expect(model).not_to be_valid
      expect(model.errors[:base]).to include(
        I18n.t("discourse_ai.llm_models.invalid_provider_param", param: "region"),
      )
    end

    it "rejects project ids that don't match the GCP format" do
      model = build_vertex_model(project_id: "Bad Project!", region: "us-central1")

      expect(model).not_to be_valid
      expect(model.errors[:base]).to include(
        I18n.t("discourse_ai.llm_models.invalid_provider_param", param: "project_id"),
      )
    end
  end

  describe "#estimated_cost_for_tokens" do
    it "calculates request, response, cache read, and cache write cost" do
      model =
        Fabricate.build(
          :llm_model,
          input_cost: 3.0,
          output_cost: 15.0,
          cached_input_cost: 0.3,
          cache_write_cost: 3.75,
        )

      cost =
        model.estimated_cost_for_tokens(
          request_tokens: 1_000_000,
          response_tokens: 100_000,
          cache_read_tokens: 10_000,
          cache_write_tokens: 1_000,
        )

      expect(cost).to eq(BigDecimal("4.50675"))
    end

    it "returns nil when no costs are configured" do
      model =
        Fabricate.build(
          :llm_model,
          input_cost: nil,
          output_cost: nil,
          cached_input_cost: nil,
          cache_write_cost: 0,
        )

      expect(
        model.estimated_cost_for_tokens(
          request_tokens: 1_000_000,
          response_tokens: 100_000,
          cache_read_tokens: 10_000,
          cache_write_tokens: 1_000,
        ),
      ).to be_nil
    end
  end

  describe "vision delegation" do
    fab!(:native_model) do
      Fabricate(:llm_model, display_name: "Native vision", vision_enabled: true)
    end

    it "represents disabled, native, and delegated modes without changing native capability" do
      disabled_model = Fabricate(:llm_model)
      delegated_model = Fabricate(:llm_model, vision_llm_model: native_model)

      expect(disabled_model.vision_mode).to eq("disabled")
      expect(native_model.vision_mode).to eq("native")
      expect(delegated_model.vision_mode).to eq("delegated")
      expect(delegated_model).to be_delegated_vision
      expect(delegated_model).not_to be_vision_enabled
    end

    it "rejects native delegation, self-reference, and non-native targets" do
      disabled_target = Fabricate(:llm_model, display_name: "Disabled target")
      model = Fabricate.build(:llm_model, vision_enabled: true, vision_llm_model: native_model)
      expect(model).not_to be_valid

      model = Fabricate(:llm_model)
      model.vision_llm_model = model
      expect(model).not_to be_valid

      model.vision_llm_model = disabled_target
      expect(model).not_to be_valid
    end

    it "rejects delegation chains" do
      delegate = Fabricate(:llm_model, vision_llm_model: native_model)
      model = Fabricate.build(:llm_model, vision_llm_model: delegate)

      expect(model).not_to be_valid
    end

    it "reports configured delegation but fails closed for a missing target" do
      model = Fabricate(:llm_model, vision_llm_model: native_model)
      model.update_column(:vision_llm_model_id, 99_999_999)
      model.reload

      expect(model.vision_mode).to eq("delegated")
      expect(model).not_to be_delegated_vision
    end

    it "protects a vision target from deletion and demotion" do
      dependent = Fabricate(:llm_model, display_name: "Text model", vision_llm_model: native_model)

      expect(native_model.destroy).to eq(false)
      expect(native_model.errors.full_messages.join).to include(dependent.display_name)
      expect(native_model.update(vision_enabled: false)).to eq(false)
      expect(native_model.errors.full_messages.join).to include(dependent.display_name)
    end
  end

  describe "allowed_attachment_types" do
    it "normalizes markdown attachments to md" do
      model = Fabricate.build(:llm_model)
      model.allowed_attachment_types = %w[pdf markdown md htm text]

      expect(model.allowed_attachment_types).to eq(%w[pdf md html txt])
    end
  end
end

# frozen_string_literal: true

RSpec.describe DiscourseAi::Configuration::LlmDependencyValidator do
  subject(:validator) { described_class.new(name: :ai_helper_enabled) }

  before { enable_current_plugin }

  it "allows turning a feature off without a default LLM" do
    SiteSetting.ai_default_llm_model = ""

    expect(validator.valid_value?("f")).to eq(true)
  end

  # parity: plugin-ai.needs-setup.default-llm
  it "refuses to turn a feature on until a default LLM is set" do
    SiteSetting.ai_default_llm_model = ""

    expect(validator.valid_value?("t")).to eq(false)
    expect(validator.error_message).to eq(
      I18n.t("discourse_ai.llm.configuration.set_llm_first", setting: :ai_default_llm_model),
    )
  end

  it "allows turning a feature on once a default LLM is set" do
    assign_fake_provider_to(:ai_default_llm_model)

    expect(validator.valid_value?("t")).to eq(true)
  end
end

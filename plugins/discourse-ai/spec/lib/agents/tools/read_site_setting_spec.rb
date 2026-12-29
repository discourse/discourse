# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Tools::ReadSiteSetting do
  fab!(:llm_model)

  fab!(:bot_user, :admin)
  let(:llm) { DiscourseAi::Completions::Llm.proxy(llm_model) }

  include_context "with AI bot enabled"

  fab!(:admin)

  def tool(setting_name, context: private_conversation_context(admin))
    described_class.new(
      { setting_name: setting_name },
      bot_user: bot_user,
      llm: llm,
      context: context,
    )
  end

  it "returns the current value for an administrator" do
    SiteSetting.min_post_length = 42

    expect(tool("min_post_length").invoke).to eq(
      setting_name: "min_post_length",
      value: 42,
      url: "#{Discourse.base_url}/admin/site_settings/category/all_results?filter=min_post_length",
    )
  end

  it "returns an error when the acting user is not an administrator" do
    context = private_conversation_context(Fabricate(:user))

    result = tool("min_post_length", context: context).invoke

    expect(result[:status]).to eq("error")
    expect(result[:error]).to include("not allowed")
  end

  it "returns an error for an unknown setting" do
    result = tool("definitely_not_a_setting").invoke

    expect(result[:status]).to eq("error")
    expect(result[:error]).to include("definitely_not_a_setting")
  end

  it "does not return hidden or secret setting values" do
    hidden_setting = SiteSetting.hidden_settings.first
    secret_setting = SiteSetting.secret_settings.first

    expect(tool(hidden_setting).invoke[:status]).to eq("error")
    expect(tool(secret_setting).invoke[:status]).to eq("error")
  end
end

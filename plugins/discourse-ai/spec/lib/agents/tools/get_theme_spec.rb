# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Tools::GetTheme do
  fab!(:user, :admin)
  fab!(:theme)
  fab!(:llm_model)
  fab!(:topic) { Fabricate(:private_message_topic, user:, recipient: Discourse.system_user) }

  it "loads only the requested field metadata page and a lookahead" do
    fields = Fabricate.times(5, :theme_field, theme:)
    context = DiscourseAi::Agents::BotContext.new(topic:, user:, guardian: user.guardian)
    tool =
      described_class.new(
        { theme_id: theme.id, field_offset: 1, field_limit: 1 },
        agent_options: {
          read_private: true,
        },
        bot_user: Discourse.system_user,
        llm: DiscourseAi::Completions::Llm.proxy(llm_model),
        context:,
      )
    field_count = 0
    subscriber = ->(*args) do
      payload = args.last
      field_count += payload[:record_count] if payload[:class_name] == "ThemeField"
    end

    result = nil
    ActiveSupport::Notifications.subscribed(subscriber, "instantiation.active_record") do
      result = tool.invoke
    end

    expect(result.fetch(:theme)).to include(
      next_field_offset: 2,
      fields: [include(name: fields.second.name)],
    )
    expect(result.dig(:theme, :fields).sole).not_to have_key(:value)
    expect(field_count).to be <= 2
  end

  it "returns a metadata page when its aggregate code exceeds the byte budget" do
    fields = Fabricate.times(3, :theme_field, theme:, value: "/* 猫猫猫猫猫猫 */")
    context = DiscourseAi::Agents::BotContext.new(topic:, user:)
    tool =
      described_class.new(
        { theme_id: theme.id, field_limit: 2 },
        agent_options: {
          read_private: true,
          include_theme_code: true,
        },
        bot_user: Discourse.system_user,
        llm: DiscourseAi::Completions::Llm.proxy(llm_model),
        context:,
      )

    stub_const(described_class, :MAX_CODE_PAGE_BYTES, 32) do
      result = tool.invoke.fetch(:theme)
      expect(result).to include(code_omitted: true, next_field_offset: 2)
      expect(result[:fields].pluck(:name)).to eq(fields.first(2).map(&:name))
      expect(result[:fields]).to all(exclude(:value))

      tool.parameters = { theme_id: theme.id, field_limit: 1 }
      expect(tool.invoke.dig(:theme, :fields).sole).to include(value: fields.first.value)
    end
  end
end

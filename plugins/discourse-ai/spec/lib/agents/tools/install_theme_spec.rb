# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Tools::InstallTheme do
  fab!(:admin)
  fab!(:theme)
  fab!(:private_topic) do
    Fabricate(:private_message_topic, user: admin, recipient: Discourse.system_user)
  end

  it "keeps archive bytes in private storage and checks their digest before import" do
    bytes = File.binread(Rails.root.join("spec/fixtures/themes/discourse-test-theme.zip"))
    context = DiscourseAi::Agents::BotContext.new(user: admin, topic: private_topic)
    parameters = {
      archive_data: Base64.strict_encode64(bytes),
      filename: "theme.zip",
      confirm_external_code: true,
    }
    tool = described_class.new(parameters, bot_user: Discourse.system_user, llm: nil, context:)

    expect(tool.validation_error).to be_nil
    approved = tool.parameters_for_approval
    public_parameters = AiToolAction.public_parameters(approved)
    expect(public_parameters).to include(
      archive_sha256: Digest::SHA256.hexdigest(bytes),
      archive_files: include("about.json"),
    )
    expect(public_parameters.keys).not_to include(:archive_data, :approval_archive_data)
    expect(tool.parameters_for_history).to eq(public_parameters)

    context.reviewable_id = 1
    context.feature_context = { approval_approver_id: admin.id }
    changed = approved.merge(approval_archive_data: Base64.strict_encode64("changed bytes"))
    RemoteTheme.expects(:update_zipped_theme).never
    replay = described_class.new(changed, bot_user: Discourse.system_user, llm: nil, context:)
    expect(replay.invoke).to include(
      error: I18n.t("discourse_ai.reviewables.ai_tool_action.archive_changed"),
    )
  end

  it "reports skipped components without revealing their URLs or import errors" do
    theme.skipped_child_components = [
      { url: "https://example.com/component?token=fixture-token", error: "fixture-token" },
    ]
    RemoteTheme.stubs(:import_theme).returns(theme)
    context = DiscourseAi::Agents::BotContext.new(user: admin, topic: private_topic)
    tool =
      described_class.new(
        {
          remote_url: "https://example.com/theme.git",
          confirm_external_code: true,
          confirm_run_migrations: true,
        },
        bot_user: Discourse.system_user,
        llm: nil,
        context:,
      )

    expect(tool.validation_error).to be_nil
    expect(tool.parameters_for_approval).to include(
      repository_approval:
        include(tool.parameters.fetch(:remote_url), "default branch", "migrations"),
    )
    approved = tool.parameters_for_approval
    context.reviewable_id = 1
    context.feature_context = { approval_approver_id: admin.id }
    expect(tool.invoke).to include(
      error:
        I18n.t("discourse_ai.reviewables.ai_tool_action.mutable_repository_reapproval_required"),
    )
    tool.parameters = approved
    expect(tool.invoke).to match(theme: a_hash_including(id: theme.id), skipped_component_count: 1)
  end

  it "rejects HTTP repositories before requesting approval" do
    tool =
      described_class.new(
        {
          remote_url: "http://example.com/theme.git",
          confirm_external_code: true,
          confirm_run_migrations: true,
        },
        bot_user: Discourse.system_user,
        llm: nil,
        context: DiscourseAi::Agents::BotContext.new(user: admin, topic: private_topic),
      )

    expect(tool.validation_error).to include(
      error: I18n.t("discourse_ai.ai_bot.site_administration.invalid_arguments"),
    )
  end
end

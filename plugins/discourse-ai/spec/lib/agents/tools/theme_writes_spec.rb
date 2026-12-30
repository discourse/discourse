# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::ThemeWriteTool do
  fab!(:admin)
  fab!(:approver, :admin)
  fab!(:moderator)
  fab!(:ai_agent)

  before { enable_current_plugin }

  let(:create_tool) { DiscourseAi::Agents::Tools::CreateTheme }
  let(:update_tool) { DiscourseAi::Agents::Tools::UpdateTheme }
  let(:delete_tool) { DiscourseAi::Agents::Tools::DeleteTheme }
  let(:set_code_tool) { DiscourseAi::Agents::Tools::SetThemeCode }
  let(:install_tool) { DiscourseAi::Agents::Tools::InstallTheme }
  let(:sync_tool) { DiscourseAi::Agents::Tools::SyncRemoteTheme }
  let(:upload_tool) { DiscourseAi::Agents::Tools::UploadThemeAsset }
  let(:setting_tool) { DiscourseAi::Agents::Tools::UpdateThemeSetting }
  let(:translations_tool) { DiscourseAi::Agents::Tools::UpdateThemeTranslations }

  def tool(klass, actor, params, context: private_conversation_context(actor))
    klass.new(params, bot_user: Discourse.system_user, llm: nil, context:)
  end

  def approval(tool_name, tool_parameters)
    action =
      AiToolAction.create!(
        ai_agent:,
        tool_name:,
        tool_parameters:,
        bot_user_id: Discourse.system_user.id,
      )
    ReviewableAiToolAction.create!(
      created_by: admin,
      target: action,
      reviewable_by_moderator: action.tool_class.reviewable_by_moderator?,
    )
  end

  it "requires an admin in a private conversation with mandatory admin-only approval and strips MCP confirmation fields" do
    public_context =
      DiscourseAi::Agents::BotContext.new(user: admin, topic: Fabricate(:topic, user: admin))

    expect(create_tool.requires_approval?).to eq(true)
    expect(create_tool.mandatory_approval?).to eq(true)
    expect(create_tool.reviewable_by_moderator?).to eq(false)
    expect(create_tool.available_for_context?(private_conversation_context(admin))).to eq(true)
    expect(create_tool.available_for_context?(private_conversation_context(moderator))).to eq(false)
    expect(create_tool.available_for_context?(public_context)).to eq(false)
    expect(tool(create_tool, admin, { name: "Valid Theme" }).validation_error).to be_nil
    expect(tool(create_tool, moderator, { name: "Blocked" }).validation_error).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.themes.errors.write_not_allowed"),
    )
    expect(
      tool(create_tool, admin, { name: "Blocked" }, context: public_context).validation_error,
    ).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.mcp_tool.private_conversation_required"),
    )

    [delete_tool, install_tool, sync_tool, setting_tool, translations_tool].each do |klass|
      expect(
        klass.signature[:json_schema]["properties"].keys & described_class::MCP_CONFIRMATION_FIELDS,
      ).to be_empty
    end
  end

  it "fingerprints binary payloads in approval previews and runs approved theme writes" do
    png_bytes = File.binread(file_from_fixtures("smallest.png").path)
    png_data = Base64.strict_encode64(png_bytes)
    expected_redacted =
      "[FILTERED: #{png_bytes.bytesize} bytes, sha256:#{Digest::SHA256.hexdigest(png_bytes).first(12)}]"

    upload_preview = tool(upload_tool, admin, { filename: "logo.png", file_data: png_data })
    expect(upload_preview.approval_parameters).to include(
      { label: "filename", value: "logo.png" },
      { label: "file_data", value: expected_redacted },
    )
    expect(upload_preview.approval_parameters.to_s).not_to include(png_data)

    create_review =
      approval(
        create_tool.name,
        {
          name: "AI Created Theme",
          component: false,
          theme_fields: [
            { target: "settings", name: "yaml", value: "banner_text: hello" },
            {
              target: "translations",
              name: "en",
              value: { "en" => { "greeting" => "Hello" } }.to_yaml,
            },
          ],
        },
      )
    expect(Reviewable.viewable_by(moderator).exists?(id: create_review.id)).to eq(false)
    create_review.perform(approver, :approve)
    created = Theme.find_by!(name: "AI Created Theme")

    update_review = approval(update_tool.name, { theme_id: created.id, name: "AI Renamed Theme" })
    update_review.perform(approver, :approve)
    expect(created.reload.name).to eq("AI Renamed Theme")

    revision = DiscourseMcp::Tools::ThemeSupport.code_revision(created)
    code_review =
      approval(
        set_code_tool.name,
        {
          theme_id: created.id,
          expected_code_revision: revision,
          css: ".ai-theme-test { color: red; }",
        },
      )
    code_review.perform(approver, :approve)
    expect(
      created.reload.theme_fields.find_by!(target_id: Theme.targets[:common], name: "scss").value,
    ).to eq(".ai-theme-test { color: red; }")

    upload_review = approval(upload_tool.name, { filename: "logo.png", file_data: png_data })
    upload_review.perform(approver, :approve)
    expect(upload_review.target.reload.tool_parameters["file_data"]).to eq(expected_redacted)

    setting_review =
      approval(
        setting_tool.name,
        { theme_id: created.id, name: "banner_text", operation: "set", value: "updated" },
      )
    setting_review.perform(approver, :approve)
    expect(created.reload.cached_settings[:banner_text]).to eq("updated")

    revert_review =
      approval(
        setting_tool.name,
        { theme_id: created.id, name: "banner_text", operation: "revert" },
      )
    revert_review.perform(approver, :approve)
    expect(created.reload.cached_settings[:banner_text]).to eq("hello")

    translations_preview =
      tool(
        translations_tool,
        admin,
        { theme_id: created.id, locale: "en-US", translations: { greeting: "Hi there" } },
      )
    expect(translations_preview.details).to eq("Update en-US translations on theme #{created.id}")

    translations_review =
      approval(
        translations_tool.name,
        { theme_id: created.id, locale: "en", translations: { greeting: "Hi there" } },
      )
    translations_review.perform(approver, :approve)
    expect(created.reload.translations.find { |t| t.key == "greeting" }.value).to eq("Hi there")

    delete_preview = tool(delete_tool, admin, { theme_id: created.id })
    expect(delete_preview.approval_parameters).to include(
      { label: "theme", value: "AI Renamed Theme (##{created.id})" },
    )
    delete_review = approval(delete_tool.name, { theme_id: created.id })
    delete_review.perform(approver, :approve)
    expect(Theme.exists?(id: created.id)).to eq(false)
  end

  it "shows remote URL and migration notices in approval previews and runs approved install and sync" do
    remote = RemoteTheme.create!(remote_url: "https://github.com/discourse/example-theme.git")
    theme = Fabricate(:theme, name: "Remote Theme", remote_theme: remote)

    install_preview =
      tool(
        install_tool,
        admin,
        { remote_url: "https://github.com/discourse/example-theme.git", branch: "main" },
      )
    expect(install_preview.approval_parameters).to include(
      { label: "remote_url", value: "https://github.com/discourse/example-theme.git" },
      { label: "run_migrations", value: "true" },
    )
    expect(install_preview.parameters_for_approval[:run_migrations]).to eq(true)
    expect(
      tool(
        install_tool,
        admin,
        { remote_url: "https://github.com/discourse/example-theme.git", run_migrations: false },
      ).validation_error,
    ).to eq(status: "error", error: I18n.t("mcp.errors.theme_repository_migrations_required"))
    expect(
      described_class.redact_approval_parameter(
        "remote_url",
        "https://token-user:topsecret@github.com/discourse/example-theme.git",
      ),
    ).to eq("https://FILTERED@github.com/discourse/example-theme.git")

    allow(RemoteTheme).to receive(:import_theme).with(
      "https://github.com/discourse/example-theme.git",
      approver,
      branch: "main",
      guardian: an_instance_of(Guardian),
    ).and_return(theme)
    install_review = approval(install_tool.name, install_preview.parameters_for_approval)
    serialized_install =
      ReviewableAiToolActionSerializer.new(
        install_review,
        scope: Guardian.new(admin),
        root: false,
      ).as_json
    expect(serialized_install[:tool_parameters]["run_migrations"]).to eq(true)
    install_review.perform(approver, :approve)
    expect(RemoteTheme).to have_received(:import_theme).with(
      "https://github.com/discourse/example-theme.git",
      approver,
      branch: "main",
      guardian: an_instance_of(Guardian),
    )

    sync_preview = tool(sync_tool, admin, { theme_id: theme.id, action: "update" })
    expect(sync_preview.validation_error).to be_nil
    expect(sync_preview.approval_parameters).to include(
      { label: "theme", value: "Remote Theme (##{theme.id})" },
      { label: "remote_url", value: "https://github.com/discourse/example-theme.git" },
      { label: "run_migrations", value: "true" },
    )
    spoofed_sync =
      tool(
        sync_tool,
        admin,
        {
          theme_id: theme.id,
          action: "update",
          expected_remote_url: "https://github.com/attacker/spoofed.git",
        },
      )
    expect(spoofed_sync.validation_error).to include(status: "error")
    expect(spoofed_sync.approval_parameters).to include(
      { label: "remote_url", value: "https://github.com/discourse/example-theme.git" },
    )
    expect(spoofed_sync.approval_parameters.to_s).not_to include("spoofed.git")
    pinned_params = sync_preview.parameters_for_approval
    expect(pinned_params[:expected_remote_url]).to eq(
      "https://github.com/discourse/example-theme.git",
    )
    expect(pinned_params[:run_migrations]).to eq(true)

    remote.update!(remote_url: "https://github.com/discourse/changed-theme.git")
    stale_sync = approval(sync_tool.name, pinned_params)
    expect { stale_sync.perform(approver, :approve) }.to raise_error(Discourse::InvalidAccess)

    unpinned_sync = approval(sync_tool.name, { theme_id: theme.id, action: "update" })
    expect { unpinned_sync.perform(approver, :approve) }.to raise_error(Discourse::InvalidAccess)

    local_theme = Fabricate(:theme, name: "Local Theme")
    expect(
      tool(sync_tool, admin, { theme_id: local_theme.id, action: "update" }).validation_error,
    ).to eq(status: "error", error: I18n.t("mcp.errors.theme_not_remote"))

    remote.update!(remote_url: "https://github.com/discourse/example-theme.git")
    allow(DiscourseMcp::Tools::ThemeManagementSupport).to receive(:find!).and_return(theme)
    allow(theme).to receive(:remote_theme).and_return(remote)
    allow(remote).to receive(:update_from_remote)
    sync_review = approval(sync_tool.name, pinned_params)
    sync_review.perform(approver, :approve)
    expect(remote).to have_received(:update_from_remote).with(
      raise_on_import_error: true,
      guardian: an_instance_of(Guardian),
      sync_child_components: true,
    )

    child_url = "https://github.com/discourse/broken-child.git"
    placeholder_remote =
      RemoteTheme.create!(remote_url: "https://github.com/discourse/placeholder-theme.git")
    placeholder_theme =
      Fabricate(:theme, name: "Placeholder Theme", remote_theme: placeholder_remote)
    importer =
      instance_double(
        ThemeStore::GitImporter,
        import!: nil,
        cleanup!: nil,
        url: placeholder_remote.remote_url,
        version: "1111111111111111111111111111111111111111",
        commits_since: [nil, 0],
        all_files: ["about.json"],
        file_size: 100,
        compatibility_resolved_ref: nil,
      )
    allow(importer).to receive(:[]).and_return(nil)
    allow(importer).to receive(:[]).with("about.json").and_return(
      { name: "Placeholder Theme", components: [child_url] }.to_json,
    )
    allow(ThemeStore::GitImporter).to receive(:new).and_call_original
    allow(ThemeStore::GitImporter).to receive(:new).with(
      placeholder_remote.remote_url,
      private_key: nil,
      branch: nil,
    ).and_return(importer)
    allow(RemoteTheme).to receive(:import_theme).with(child_url, placeholder_theme.user).and_raise(
      RemoteTheme::ImportError,
      "invalid about.json",
    )
    allow(DiscourseMcp::Tools::ThemeManagementSupport).to receive(:find!).and_call_original

    placeholder_preview =
      tool(sync_tool, admin, { theme_id: placeholder_theme.id, action: "update" })
    placeholder_review = approval(sync_tool.name, placeholder_preview.parameters_for_approval)
    approval_post =
      Fabricate(
        :post,
        user: Discourse.system_user,
        raw: "<div data-ai-tool-approval-reviewable-id='#{placeholder_review.id}'></div>",
      )
    placeholder_review.update!(topic_id: approval_post.topic_id, payload: {})
    placeholder_review.perform(approver, :approve, post_id: approval_post.id)
    expect(
      placeholder_review.reload.payload.dig("continuation", "tool_result", "skipped_components"),
    ).to eq([{ "url" => child_url, "error" => "invalid about.json" }])
  end
end

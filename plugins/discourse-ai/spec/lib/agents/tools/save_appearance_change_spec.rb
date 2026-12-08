# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Tools::SaveAppearanceChange do
  fab!(:admin)
  fab!(:other_admin, :admin)
  fab!(:moderator)
  fab!(:ai_agent)

  let(:palettes) { ColorSchemes::Action::BuildFromBrand.call(brand: "e8590c") }
  let(:kind) { "palettes" }
  let(:draft_attributes) do
    {
      kind:,
      theme_id: (Theme.foundation_theme.id if kind == "palettes"),
      name: "Acme",
      light_colors: palettes.light,
      dark_colors: palettes.dark,
      site_settings: {
        "heading_font" => "lora",
      },
    }.compact
  end
  let(:token) do
    DiscourseAi::Agents::AppearanceAuthoring::Draft.sign(draft_attributes, user: admin)
  end
  let(:context) { DiscourseAi::Agents::BotContext.new(user: admin, messages: []) }
  let(:tool) do
    described_class.new({ draft_token: token }, bot_user: Discourse.system_user, llm: nil, context:)
  end

  before do
    enable_current_plugin
    Theme.foundation_theme.set_default!
  end

  def build_reviewable(draft_token: token, requester_id: admin.id)
    action =
      AiToolAction.create!(
        tool_name: described_class.name,
        tool_parameters: {
          draft_token:,
          requester_id:,
        },
        ai_agent:,
        bot_user_id: Discourse.system_user.id,
      )
    item =
      ReviewableAiToolAction.needs_review!(
        target: action,
        created_by: Discourse.system_user,
        reviewable_by_moderator: true,
      )
    item.add_score(
      Discourse.system_user,
      ReviewableScore.types[:needs_approval],
      force_review: true,
    )
    item
  end

  def approve_as(approver, reviewable)
    context.user = approver
    context.reviewable_id = reviewable.id
    tool.invoke
  end

  it "needs approval and shows the colors and fonts it would save, without the draft token" do
    expect(described_class.mandatory_approval?).to eq(true)
    expect(tool.approval_title).to eq("Save palettes: Acme")
    expect(tool.approval_changes).to include(
      a_hash_including(
        label: "Links and buttons",
        after: "##{palettes.light["tertiary"]}",
        after_color: palettes.light["tertiary"],
      ),
      { label: "Heading font", before: "Inter", after: "Lora" },
    )
    expect(tool.approval_parameters).to be_empty
    expect([tool.approval_title, tool.approval_details, tool.details].join).not_to include(token)
  end

  it "compares new palettes with their own theme's, even after another theme became the default" do
    theme_colors = ->(theme) do
      DiscourseAi::Agents::AppearanceAuthoring.theme_palettes(theme)[:light]["tertiary"]
    end
    Theme.horizon_theme.set_default!

    expect(theme_colors.(Theme.horizon_theme)).not_to eq(theme_colors.(Theme.foundation_theme))
    expect(tool.approval_changes).to include(
      a_hash_including(
        label: "Links and buttons",
        before: "##{theme_colors.(Theme.foundation_theme)}",
      ),
    )
  end

  it "ties the approval to the administrator who asked for the draft" do
    expect(tool.validation_error).to be_nil
    expect(tool.parameters[:requester_id]).to eq(admin.id)
  end

  it "saves the palettes without changing the site once approved, and links to a preview" do
    reviewable = build_reviewable
    result = nil

    expect { result = approve_as(other_admin, reviewable) }.to change { AppearanceChange.count }.by(
      1,
    ).and not_change { Theme.foundation_theme.reload.color_scheme_id }

    appearance_change = AppearanceChange.last
    expect(appearance_change).to have_attributes(
      kind: "palettes",
      name: "Acme",
      theme: Theme.foundation_theme,
      user: admin,
      site_settings: {
        "heading_font" => "lora",
      },
    )
    expect(appearance_change.light_color_scheme.resolved_colors).to include(
      "tertiary" => palettes.light["tertiary"],
    )
    expect(result).to match(
      status: "success",
      appearance_change_id: appearance_change.id,
      name: "Acme",
      preview_url: a_string_starting_with("#{Discourse.base_url}/?"),
      message: I18n.t("discourse_ai.appearance_authoring.saved"),
    )
    expect(Rack::Utils.parse_query(URI(result[:preview_url]).query)).to eq(
      "preview_theme_id" => Theme.foundation_theme.id.to_s,
      "preview_color_scheme_id" => appearance_change.light_color_scheme_id.to_s,
      "preview_dark_color_scheme_id" => appearance_change.dark_color_scheme_id.to_s,
      "preview_heading_font" => "lora",
    )
  end

  it "saves once the review item is approved" do
    reviewable = build_reviewable

    expect { reviewable.perform(other_admin, :approve) }.to change { AppearanceChange.count }.by(1)
    # the requester's, so they can keep adjusting it
    expect(AppearanceChange.last.user).to eq(admin)
  end

  context "with a new theme" do
    let(:kind) { "theme" }

    it "saves the theme without making it the default" do
      result = nil

      expect { result = approve_as(other_admin, build_reviewable) }.to change { Theme.count }.by(1)

      theme = AppearanceChange.last.theme
      expect(theme).to have_attributes(name: "Acme", default?: false, user_selectable: false)
      expect(Rack::Utils.parse_query(URI(result[:preview_url]).query)).to eq(
        "preview_theme_id" => theme.id.to_s,
        "preview_color_scheme_id" => theme.color_scheme_id.to_s,
        "preview_dark_color_scheme_id" => theme.dark_color_scheme_id.to_s,
        "preview_heading_font" => "lora",
      )
    end
  end

  context "with a new theme with styles" do
    let(:kind) { "theme" }
    let(:styles) do
      {
        "variables" => {
          "--d-border-radius" => "12px",
        },
        "rules" => [
          {
            "area" => "topic_list_item",
            "state" => "hover",
            "declarations" => {
              "box-shadow" => "0 2px 8px rgba(var(--primary-rgb), 0.08)",
            },
          },
        ],
      }
    end
    let(:draft_attributes) do
      {
        kind:,
        name: "Acme",
        light_colors: palettes.light,
        dark_colors: palettes.dark,
        site_settings: {
        },
        styles:,
      }
    end

    it "shows the styles on the approval card" do
      labels = tool.approval_changes.map { |row| row[:label] }

      expect(labels).to include("--d-border-radius", "Topic list rows (hover) box-shadow")
    end

    it "saves the theme with the CSS written from the styles" do
      approve_as(other_admin, build_reviewable)

      appearance_change = AppearanceChange.last
      expect(appearance_change.styles).to eq(styles)
      expect(appearance_change.theme.theme_fields.sole.value).to eq(appearance_change.css)
      expect(appearance_change.css).to include("--d-border-radius: 12px;")
    end

    it "saves a new version of a theme the assistant made as a draft" do
      live =
        AppearanceChange::DraftTheme.call(
          params: {
            name: "Acme",
            light_colors: palettes.light,
            dark_colors: palettes.dark,
            styles:,
          },
          guardian: admin.guardian,
        )[
          :appearance_change
        ]
      draft_attributes[:replaces_theme_id] = live.theme_id

      approve_as(other_admin, build_reviewable)

      appearance_change = AppearanceChange.last
      expect(appearance_change.replaces_theme).to eq(live.theme)
      expect(appearance_change.theme.name).to eq("Acme (draft)")
    end

    it "shows what a new version changes from the one it replaces" do
      live =
        AppearanceChange::DraftTheme.call(
          params: {
            name: "Acme",
            light_colors: palettes.light,
            dark_colors: palettes.dark,
            styles:,
          },
          guardian: admin.guardian,
        )[
          :appearance_change
        ]
      draft_attributes[:replaces_theme_id] = live.theme_id
      draft_attributes[:styles] = { "variables" => { "--d-border-radius" => "16px" } }

      expect(tool.approval_changes).to include(
        a_hash_including(label: "--d-border-radius", before: "12px", after: "16px"),
        a_hash_including(
          label: "Topic list rows (hover) box-shadow",
          before: "0 2px 8px rgba(var(--primary-rgb), 0.08)",
        ),
      )
    end

    it "saves a new version that removes every style" do
      live =
        AppearanceChange::DraftTheme.call(
          params: {
            name: "Acme",
            light_colors: palettes.light,
            dark_colors: palettes.dark,
            styles:,
          },
          guardian: admin.guardian,
        )[
          :appearance_change
        ]
      draft_attributes[:replaces_theme_id] = live.theme_id
      draft_attributes[:styles] = {}

      expect(tool.approval_changes.map { |row| row[:label] }).to include("--d-border-radius")
      approve_as(other_admin, build_reviewable)

      appearance_change = AppearanceChange.last
      expect(appearance_change.replaces_theme).to eq(live.theme)
      expect(appearance_change.css).to eq("")
      expect(appearance_change.theme.theme_fields).to be_empty
    end

    context "when it revises the administrator's earlier preview" do
      let!(:earlier) do
        AppearanceChange::DraftTheme.call(
          params: {
            name: "Acme",
            light_colors: palettes.light,
            dark_colors: palettes.dark,
            styles:,
          },
          guardian: admin.guardian,
        )[
          :appearance_change
        ]
      end

      before { draft_attributes[:revises_change_id] = earlier.id }

      it "says so on the approval card" do
        expect(tool.approval_changes).to include(
          {
            label: "Earlier preview",
            before: "Acme",
            after: I18n.t("discourse_ai.ai_bot.chat_tool_approval.earlier_preview_removed"),
          },
        )
        expect(tool.approval_details).to include(
          I18n.t(
            "discourse_ai.ai_bot.chat_tool_approval.save_appearance_replaces_draft",
            name: "Acme",
          ),
        )
      end

      it "keeps the saved change the requester's when another administrator approves it" do
        approve_as(other_admin, build_reviewable)

        expect(AppearanceChange.last.user).to eq(admin)
      end

      it "keeps the earlier preview once someone edits its palettes by hand" do
        reviewable = build_reviewable
        expect(tool.approval_changes.map { it[:label] }).to include("Earlier preview")
        freeze_time 1.minute.from_now
        earlier.light_color_scheme.update!(name: "Hand edited")

        result = approve_as(other_admin, reviewable)

        expect(result).not_to have_key(:replaced_draft)
        expect(AppearanceChange.where(id: earlier.id)).to exist
      end

      it "removes the earlier preview's theme and palettes once the new one is saved" do
        palette_ids = earlier.palettes.map(&:id)

        result = approve_as(other_admin, build_reviewable)

        expect(result).to include(status: "success", replaced_draft: "Acme")
        expect(AppearanceChange.where(id: earlier.id)).to be_empty
        expect(Theme.where(id: earlier.theme_id)).to be_empty
        expect(ColorScheme.where(id: palette_ids)).to be_empty
        expect(AppearanceChange.last.theme).to have_attributes(name: "Acme", default?: false)
      end

      it "keeps the earlier one once it has gone live" do
        AppearanceChange::Activate.call(
          params: {
            appearance_change_id: earlier.id,
          },
          guardian: admin.guardian,
        )

        result = approve_as(other_admin, build_reviewable)

        expect(result).to include(status: "success")
        expect(result).not_to have_key(:replaced_draft)
        expect(Theme.where(id: earlier.theme_id)).to be_present
      end

      it "keeps the earlier one when someone edited it by hand" do
        earlier.theme.set_field(target: :common, name: :scss, value: "body { color: red; }")
        earlier.theme.save!

        approve_as(other_admin, build_reviewable)

        expect(AppearanceChange.where(id: earlier.id)).to be_present
        expect(Theme.where(id: earlier.theme_id)).to be_present
      end

      it "keeps another administrator's preview" do
        earlier.update!(user: other_admin)

        expect(tool.approval_details).not_to include(
          I18n.t(
            "discourse_ai.ai_bot.chat_tool_approval.save_appearance_replaces_draft",
            name: "Acme",
          ),
        )
        approve_as(other_admin, build_reviewable)

        expect(AppearanceChange.where(id: earlier.id)).to be_present
      end

      it "keeps the earlier one while approval to make it live is waiting" do
        action =
          AiToolAction.create!(
            tool_name: DiscourseAi::Agents::Tools::ActivateAppearanceChange.name,
            tool_parameters: {
              appearance_change_id: earlier.id,
            },
            ai_agent:,
            bot_user_id: Discourse.system_user.id,
          )
        ReviewableAiToolAction.needs_review!(target: action, created_by: Discourse.system_user)

        result = approve_as(other_admin, build_reviewable)

        expect(result).to include(status: "success")
        expect(AppearanceChange.where(id: earlier.id)).to be_present
      end
    end

    it "doesn't save styles a plugin keeps off" do
      plugin = Plugin::Instance.new
      modifier =
        proc do |decision, request|
          decision.deny!("No styles here.") if request.feature == :style_authoring
          decision
        end
      plugin.register_modifier(:admin_assistant_feature_access, &modifier)

      expect { approve_as(other_admin, build_reviewable) }.not_to change { Theme.count }
    ensure
      DiscoursePluginRegistry.unregister_modifier(
        plugin,
        :admin_assistant_feature_access,
        &modifier
      )
    end
  end

  context "with palettes the site already has" do
    let(:horizon) { Theme.horizon_theme }
    let(:clover) { ColorScheme.find_by(theme: horizon, name: "Clover") }
    let(:clover_dark) { ColorScheme.find_by(theme: horizon, name: "Clover Dark") }
    let(:draft_attributes) do
      {
        kind: "existing_palettes",
        theme_id: horizon.id,
        name: "Clover",
        light_palette_id: clover.id,
        dark_palette_id: clover_dark.id,
        light_colors: clover.resolved_colors,
        dark_colors: clover_dark.resolved_colors,
        site_settings: {
        },
      }
    end

    before { SystemThemesManager.sync_theme!("horizon") }

    it "saves the choice without creating palettes once approved" do
      expect(tool.approval_title).to eq("Use palettes: Clover")

      result = nil
      expect { result = approve_as(other_admin, build_reviewable) }.not_to change {
        ColorScheme.count
      }
      expect(result).to include(status: "success", name: "Clover")
      expect(AppearanceChange.find(result[:appearance_change_id])).to have_attributes(
        kind: "existing_palettes",
        theme: horizon,
        light_color_scheme: clover,
        dark_color_scheme: clover_dark,
      )
    end
  end

  it "doesn't save new palettes once they're no longer allowed" do
    reviewable = build_reviewable
    plugin = Plugin::Instance.new
    modifier =
      proc do |decision, request|
        if request.feature == :palette_authoring
          decision.deny!("New palettes aren't available here.")
        end
        decision
      end
    plugin.register_modifier(:admin_assistant_feature_access, &modifier)

    expect(approve_as(other_admin, reviewable)).to eq(
      status: "error",
      error: "New palettes aren't available here.",
    )
    expect(AppearanceChange.count).to eq(0)
  ensure
    DiscoursePluginRegistry.unregister_modifier(plugin, :admin_assistant_feature_access, &modifier)
  end

  it "doesn't save anything without approval" do
    expect(tool.invoke).to eq(
      status: "error",
      error: I18n.t("discourse_ai.appearance_authoring.approval_required"),
    )
    expect(AppearanceChange.count).to eq(0)
  end

  it "saves a draft only once" do
    approve_as(other_admin, build_reviewable)

    expect(approve_as(other_admin, build_reviewable)).to eq(
      status: "error",
      error: I18n.t("discourse_ai.appearance_authoring.draft_used"),
    )
    expect(AppearanceChange.count).to eq(1)
  end

  it "rejects drafts it can't trust" do
    forged =
      described_class.new(
        { draft_token: "appearance_draft_#{SecureRandom.hex(16)}" },
        bot_user: Discourse.system_user,
        llm: nil,
        context:,
      )
    expect(forged.validation_error[:error]).to eq(
      I18n.t("discourse_ai.appearance_authoring.invalid_draft"),
    )

    context.user = other_admin
    expect(tool.validation_error[:error]).to eq(
      I18n.t("discourse_ai.appearance_authoring.not_allowed"),
    )

    expect(approve_as(other_admin, build_reviewable(requester_id: other_admin.id))).to eq(
      status: "error",
      error: I18n.t("discourse_ai.appearance_authoring.approval_required"),
    )
    expect(AppearanceChange.count).to eq(0)
  end

  it "only lets administrators approve it" do
    expect(approve_as(moderator, build_reviewable)[:error]).to eq(
      I18n.t("discourse_ai.appearance_authoring.not_allowed"),
    )
    expect(AppearanceChange.count).to eq(0)
  end
end

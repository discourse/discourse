# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Tools::ConnectAiApp do
  fab!(:admin)
  fab!(:moderator)

  # A private message between the admin and the assistant, or a public topic.
  def bot_context(user, private_message: true)
    topic =
      if private_message
        Fabricate(:private_message_topic, user:, recipient: Discourse.system_user)
      else
        Fabricate(:topic, user:)
      end
    DiscourseAi::Agents::BotContext.new(user:, topic:, messages: [])
  end

  let(:context) { bot_context(admin) }

  before do
    enable_current_plugin
    SiteSetting.mcp_server_enabled = true
    McpPrimitive.create!(kind: "tool", identifier: "discourse_category_list", enabled: true)
  end

  def invoke(**parameters)
    described_class.new(parameters, bot_user: Discourse.system_user, llm: nil, context:).invoke
  end

  def connect_app(
    user,
    name: "Claude",
    signed_in: true,
    scopes: [DiscourseMcp::Scopes::CONTENT_READ, DiscourseMcp::Scopes::SITE_SETTINGS_READ]
  )
    client =
      McpOauthClient.create!(
        client_id: "#{name.parameterize}-client",
        name:,
        registration_type: "pre_registered",
        trust_state: "approved",
        redirect_uris: ["http://127.0.0.1/callback"],
      )
    authorization =
      McpOauthAuthorization.create!(
        user:,
        client:,
        resource: DiscourseMcp.resource_url,
        consented_at: Time.zone.now,
        status: "active",
      )
    scopes.each { authorization.scope_records.create!(name: it) }
    if signed_in
      McpOauthAccessToken.create!(
        authorization:,
        client:,
        user:,
        token_hash: SecureRandom.hex,
        resource: DiscourseMcp.resource_url,
        scopes:,
        grant_version: authorization.grant_version,
        expires_at: 1.hour.from_now,
      )
    end
    authorization
  end

  it "lists the apps it has steps for until the admin picks one" do
    result = invoke

    expect(result).to include(status: "ready", mcp_url: "#{Discourse.base_url}/mcp")
    expect(result[:apps]).to include("Claude (web or desktop)", "ChatGPT", "Cursor")
    expect(result).not_to have_key(:app_steps)
  end

  it "gives the chosen app's steps with the site's name and URL" do
    SiteSetting.title = "Acme Forum"

    result = invoke(app: "chatgpt")

    expect(result).not_to have_key(:apps)
    expect(result[:app_steps]).to include("Acme Forum", "#{Discourse.base_url}/mcp")
  end

  it "says the server is off without turning it on" do
    SiteSetting.mcp_server_enabled = false

    result = invoke

    expect(result).to include(status: "needs_setup", server_off: true)
    expect(result).not_to have_key(:setup_blocker)
    expect(SiteSetting.mcp_server_enabled).to eq(false)
  end

  it "reports a globally disabled server instead of offering to turn it on" do
    SiteSetting.mcp_server_enabled = false
    SiteSetting.stubs(:shadowed_settings).returns(Set[:mcp_server_enabled])

    result = invoke

    expect(result).to include(
      status: "blocked",
      setup_blocker: I18n.t("discourse_ai.mcp_app_setup.server_locked"),
    )
    expect(result).not_to have_key(:server_off)
  end

  it "lists only the admin's own connected apps" do
    connect_app(admin, name: "Claude")
    connect_app(Fabricate(:admin), name: "Other app")

    expect(invoke[:connections]).to contain_exactly(include(app: "Claude", needs_approval: false))
  end

  it "cuts long app names short, since apps choose their own" do
    connect_app(admin, name: "A" * 200)

    expect(invoke[:connections].first[:app].length).to eq(
      DiscourseAi::Agents::McpAppSetup::MAX_APP_NAME_LENGTH,
    )
  end

  it "points a site owner who's still setting up at the setup guide" do
    SiteSetting.enable_site_owner_onboarding = true
    McpPrimitive.create!(
      kind: "tool",
      identifier: DiscourseMcp::Server::SETUP_GUIDE_TOOL,
      enabled: true,
    )
    AdminOnboarding.stubs(:shown_to?).with(admin).returns(true)
    connect_app(admin)

    expect(invoke[:connections].sole[:starter_message]).to eq(
      I18n.t(
        "discourse_ai.mcp_app_setup.starter_messages.site_setup",
        site_url: Discourse.base_url,
      ),
    )
  end

  it "gives other admins a general first message" do
    AdminOnboarding.stubs(:shown_to?).with(admin).returns(false)
    connect_app(admin)

    expect(invoke[:connections].sole[:starter_message]).to eq(
      I18n.t("discourse_ai.mcp_app_setup.starter_messages.general", site_url: Discourse.base_url),
    )
  end

  it "is only for administrators" do
    context.user = moderator

    expect(invoke).to eq(status: "error", error: I18n.t("discourse_ai.mcp_app_setup.not_allowed"))
    expect(described_class.available_for_context?(context)).to eq(false)
  end

  it "respects a site that turns it off" do
    denial = ->(decision, request) do
      if request.feature == DiscourseAi::Agents::McpAppSetup::FEATURE
        decision.deny!("Not here")
      else
        decision
      end
    end
    plugin = Plugin::Instance.new
    DiscoursePluginRegistry.register_modifier(plugin, :admin_assistant_feature_access, &denial)

    expect(described_class.available_for_context?(context)).to eq(false)
    expect(invoke).to eq(status: "error", error: "Not here")
  ensure
    DiscoursePluginRegistry.unregister_modifier(plugin, :admin_assistant_feature_access, &denial)
  end

  it "isn't offered where anyone other than the admin could read the reply" do
    connect_app(admin)
    public_context = bot_context(admin, private_message: false)

    expect(described_class.available_for_context?(public_context)).to eq(false)
    expect(
      described_class.new(
        {},
        bot_user: Discourse.system_user,
        llm: nil,
        context: public_context,
      ).invoke,
    ).to eq(status: "error", error: I18n.t("discourse_ai.mcp_app_setup.private_only"))
  end

  it "is offered in the admin's direct message with the assistant in chat" do
    channel = Fabricate(:direct_message_channel, users: [admin, Discourse.system_user])
    chat_context = DiscourseAi::Agents::BotContext.new(user: admin, channel_id: channel.id)

    expect(described_class.available_for_context?(chat_context)).to eq(true)
  end

  it "holds the first message back while the admin's app needs approving again" do
    connect_app(admin).update!(status: "consent_required")

    result = invoke

    expect(result[:connections]).to contain_exactly(a_hash_including(needs_approval: true))
    expect(result[:connections].pluck(:starter_message).compact).to be_empty
  end

  it "holds the first message back until the server is on" do
    connect_app(admin)
    SiteSetting.mcp_server_enabled = false

    result = invoke

    expect(result).to include(status: "needs_setup", server_off: true)
    expect(result[:connections].pluck(:starter_message).compact).to be_empty
  end

  it "says when apps can't use any of the site's tools yet" do
    connect_app(admin)
    McpPrimitive.update_all(enabled: false)

    result = invoke

    expect(result).to include(status: "needs_setup", no_tools: true)
    expect(result[:connections].pluck(:starter_message).compact).to be_empty
  end

  it "holds the first message back while the server won't accept the app" do
    connect_app(admin).client.update!(trust_state: "blocked")

    result = invoke

    expect(result[:connections]).to contain_exactly(a_hash_including(status: "client_blocked"))
    expect(result[:connections].sole).not_to have_key(:can_call_tools)
    expect(result[:connections].pluck(:starter_message).compact).to be_empty
  end

  it "says apps have nothing to call when only resources are turned on" do
    McpPrimitive.update_all(enabled: false)
    McpPrimitive.create!(kind: "resource", identifier: "discourse_site", enabled: true)

    expect(invoke).to include(status: "needs_setup", no_tools: true)
  end

  it "holds the first message back when the app never finished signing in" do
    connect_app(admin, signed_in: false)

    result = invoke

    expect(result[:connections]).to contain_exactly(
      a_hash_including(status: "active", has_credentials: false),
    )
    expect(result[:connections].pluck(:starter_message).compact).to be_empty
  end

  it "says when administrators' access doesn't cover any tool that's on" do
    McpGroupScope.create!(
      group_id: Group::AUTO_GROUPS[:admins],
      scope: DiscourseMcp::Scopes::THEMES_READ,
    )

    result = invoke

    expect(result).to include(status: "needs_setup", no_tools: false, no_tool_access: true)
    expect(result[:manage][:access_rules]).to eq("#{Discourse.base_url}/admin/config/mcp/access")
  end

  it "gives a site owner the general first message when their app can't call the setup guide" do
    McpPrimitive.create!(
      kind: "tool",
      identifier: DiscourseMcp::Server::SETUP_GUIDE_TOOL,
      enabled: true,
    )
    AdminOnboarding.stubs(:shown_to?).with(admin).returns(true)
    connect_app(admin, scopes: [DiscourseMcp::Scopes::CONTENT_READ])

    result = invoke

    expect(result[:connections]).to contain_exactly(
      a_hash_including(can_call_tools: true, can_call_setup_guide: false),
    )
    expect(result[:connections].sole[:starter_message]).to eq(
      I18n.t("discourse_ai.mcp_app_setup.starter_messages.general", site_url: Discourse.base_url),
    )
  end

  it "holds the first message back when the app wasn't granted access to any tool that's on" do
    connect_app(admin, scopes: [DiscourseMcp::Scopes::THEMES_READ])

    result = invoke

    expect(result[:connections]).to contain_exactly(
      a_hash_including(status: "active", has_credentials: true, can_call_tools: false),
    )
    expect(result[:connections].pluck(:starter_message).compact).to be_empty
  end

  it "goes by the scopes on the app's tokens, which a refresh can narrow" do
    authorization = connect_app(admin)
    McpOauthAccessToken.where(authorization:).update_all(
      scopes: [DiscourseMcp::Scopes::THEMES_READ],
    )

    result = invoke

    expect(result[:connections]).to contain_exactly(a_hash_including(can_call_tools: false))
    expect(result[:connections].pluck(:starter_message).compact).to be_empty
  end

  it "counts an app whose refreshed token still works after access it no longer uses was removed" do
    authorization =
      connect_app(
        admin,
        scopes: [DiscourseMcp::Scopes::CONTENT_READ, DiscourseMcp::Scopes::THEMES_READ],
      )
    McpOauthAccessToken.where(authorization:).update_all(
      scopes: [DiscourseMcp::Scopes::CONTENT_READ],
    )
    McpGroupScope.create!(
      group_id: Group::AUTO_GROUPS[:admins],
      scope: DiscourseMcp::Scopes::CONTENT_READ,
    )

    result = invoke

    expect(result[:connections]).to contain_exactly(
      a_hash_including(status: "active", can_call_tools: true),
    )
    expect(result[:connections].sole[:starter_message]).to be_present
  end

  it "only gives a first message for the app that can be used, not one connected earlier" do
    connect_app(admin, name: "Claude")
    connect_app(admin, name: "Cursor", signed_in: false)

    connections = invoke[:connections].index_by { it[:app] }

    expect(connections["Claude"][:starter_message]).to be_present
    expect(connections["Cursor"]).not_to have_key(:starter_message)
  end

  it "links to the preferences page that lists the admin's connected apps" do
    expect(invoke[:manage][:your_connected_apps]).to eq(
      "#{Discourse.base_url}/u/#{admin.encoded_username}/preferences/security",
    )
  end

  it "doesn't save access rules for administrators while checking what apps could use" do
    McpGroupScope.where(group_id: Group::AUTO_GROUPS[:admins]).delete_all

    expect { invoke }.not_to change { McpGroupScope.count }
  end

  it "doesn't look at tools when a global setting keeps the server off" do
    SiteSetting.mcp_server_enabled = false
    SiteSetting.stubs(:shadowed_settings).returns(Set[:mcp_server_enabled])
    DiscourseAi::Agents::McpAppSetup.expects(:exposed_tools).never

    expect(invoke).not_to include(:no_tools, :no_tool_access)
  end

  it "only says an app needs approving again when the server would ask for it" do
    connect_app(admin)
    McpPrimitive.create!(
      kind: "tool",
      identifier: "discourse_get_theme",
      enabled: true,
      consent_required_at: 1.minute.from_now,
    )

    expect(invoke[:connections].sole).to include(status: "active", needs_approval: false)
  end

  it "doesn't judge an app's tool access until the site offers apps tools it can use" do
    connect_app(admin)
    McpPrimitive.update_all(enabled: false)

    expect(invoke[:connections].sole).not_to have_key(:can_call_tools)

    McpPrimitive.update_all(enabled: true)
    McpGroupScope.where(group_id: Group::AUTO_GROUPS[:admins]).delete_all
    McpGroupScope.create!(
      group_id: Group::AUTO_GROUPS[:admins],
      scope: DiscourseMcp::Scopes::THEMES_READ,
    )

    result = invoke

    expect(result).to include(no_tool_access: true)
    expect(result[:connections].sole).not_to have_key(:can_call_tools)
  end

  it "counts an app whose access token expired while its refresh token still works" do
    authorization = connect_app(admin)
    McpOauthAccessToken.where(authorization:).update_all(expires_at: 1.minute.ago)
    McpOauthRefreshToken.create!(
      authorization:,
      token_hash: SecureRandom.hex,
      family_id: SecureRandom.hex,
      scopes: authorization.scopes,
      grant_version: authorization.grant_version,
      expires_at: 1.day.from_now,
    )

    expect(invoke[:connections].sole).to include(
      status: "active",
      has_credentials: true,
      can_call_tools: true,
    )
  end

  it "counts an app when any one of its live tokens can call a tool" do
    authorization = connect_app(admin)
    McpOauthAccessToken.create!(
      authorization:,
      client: authorization.client,
      user: admin,
      token_hash: SecureRandom.hex,
      resource: DiscourseMcp.resource_url,
      scopes: [DiscourseMcp::INITIAL_SCOPE],
      grant_version: authorization.grant_version,
      expires_at: 1.hour.from_now,
    )

    connection = invoke[:connections].sole

    expect(connection).to include(status: "active", can_call_tools: true)
    expect(connection[:starter_message]).to be_present
  end
end

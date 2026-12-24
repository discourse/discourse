# frozen_string_literal: true

RSpec.describe "AI conversations homepage" do
  fab!(:current_user, :user)
  fab!(:regular_topic, :topic)

  before { enable_current_plugin }

  fab!(:bot_allowed_group, :group)
  fab!(:llm_model)
  fab!(:conversation_agent) do
    Fabricate(
      :ai_agent,
      allowed_group_ids: [bot_allowed_group.id],
      allow_personal_messages: true,
      default_llm: llm_model,
    ).tap(&:ensure_user!)
  end

  before do
    toggle_enabled_bots(bots: [llm_model])
    SiteSetting.ai_bot_enabled = true
    SiteSetting.ai_bot_allowed_groups = bot_allowed_group.id.to_s
    SiteSetting.top_menu = "latest|new|top|categories"
    SiteSetting.default_homepage = "ai-conversations"
    SiteSetting.has_login_hint = false
  end

  it "renders conversations as the homepage for people who can use the bot" do
    bot_allowed_group.add(current_user)
    sign_in(current_user)

    get "/"

    expect(response.status).to eq(200)
    expect(response.body).to include(
      '<meta name="discourse_current_homepage" content="ai-conversations">',
    )
  end

  it "renders the top menu homepage for people outside the bot's allowed groups" do
    sign_in(current_user)

    get "/"

    expect(response.status).to eq(200)
    expect(response.body).to include('<meta name="discourse_current_homepage" content="latest">')
  end

  it "renders the conversations preview for anonymous visitors when they're allowed a preview" do
    SiteSetting.ai_bot_allowed_groups =
      "#{bot_allowed_group.id}|#{Group::AUTO_GROUPS[:anonymous_users]}"

    get "/"

    expect(response.status).to eq(200)
    expect(response.body).to include(
      '<meta name="discourse_current_homepage" content="ai-conversations">',
    )
  end

  it "renders the top menu homepage for anonymous visitors without a preview" do
    get "/"

    expect(response.status).to eq(200)
    expect(response.body).to include('<meta name="discourse_current_homepage" content="latest">')
  end

  it "renders the topic list for crawlers even when anonymous visitors get a preview" do
    SiteSetting.ai_bot_allowed_groups =
      "#{bot_allowed_group.id}|#{Group::AUTO_GROUPS[:anonymous_users]}"

    get "/", headers: { "HTTP_USER_AGENT" => "Googlebot" }

    expect(response.status).to eq(200)
    expect(response.body).to include(regular_topic.title)
  end
end

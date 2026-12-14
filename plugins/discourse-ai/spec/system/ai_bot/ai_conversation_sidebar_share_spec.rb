# frozen_string_literal: true

RSpec.describe "AI Bot conversation sidebar share" do
  fab!(:admin) { Fabricate(:admin, username: "ai_sharer") }
  fab!(:gpt_4) { Fabricate(:llm_model, name: "gpt-4") }
  fab!(:agent) do
    Fabricate(:ai_agent, name: "Sidebar Agent", default_llm: gpt_4).tap(&:ensure_user!)
  end
  let(:bot_user) { agent.user }

  let(:pm) do
    Fabricate(
      :private_message_topic,
      title: "Shareable AI conversation",
      user: admin,
      last_posted_at: 1.minute.ago,
      topic_allowed_users: [
        Fabricate.build(:topic_allowed_user, user: admin),
        Fabricate.build(:topic_allowed_user, user: bot_user),
      ],
    )
  end

  let(:ai_pm_homepage) { PageObjects::Components::AiPmHomepage.new }

  before do
    enable_current_plugin
    SiteSetting.ai_bot_enabled = true
    SiteSetting.ai_bot_public_sharing_allowed_groups = "1" # admins
    SiteSetting.navigation_menu = "sidebar"
    toggle_enabled_bots(bots: [gpt_4])
    Group.refresh_automatic_groups!

    pm.custom_fields[DiscourseAi::AiBot::TOPIC_AI_BOT_PM_FIELD] = "t"
    pm.custom_fields[DiscourseAi::AiBot::TOPIC_AI_AGENT_ID_FIELD] = agent.id
    pm.custom_fields[DiscourseAi::AiBot::TOPIC_AI_LLM_MODEL_ID_FIELD] = gpt_4.id
    pm.save_custom_fields
    Fabricate(:post, topic: pm, user: admin, raw: "How do I do stuff?")
    Fabricate(:post, topic: pm, user: bot_user, raw: "Here is how you do stuff")

    sign_in(admin)
  end

  it "returns focus on Escape and dismisses the menu when the conversation is clicked" do
    page.visit(Topic.relative_url(pm.id, pm.slug))
    link = ai_pm_homepage.conversation_link(pm).find(".sidebar-section-link")
    label = link.find(".sidebar-section-link-content-text")
    label.right_click
    expect(ai_pm_homepage).to have_share_conversation_menu_item

    page.send_keys(:escape)
    expect(link).to match_css(":focus")

    label.right_click
    expect(ai_pm_homepage).to have_share_conversation_menu_item
    label.click
    expect(page).to have_no_css(".fk-d-menu[data-identifier='ai-conversation-menu']")
  end

  it "opens Share from the conversation menu in the narrow desktop hamburger" do
    page.current_window.resize_to(700, 800)
    page.visit(Topic.relative_url(pm.id, pm.slug))
    find(".btn-sidebar-toggle").click
    ai_pm_homepage.conversation_link(pm).find(".sidebar-section-link").right_click

    expect(ai_pm_homepage).to have_share_conversation_menu_item
    expect(ai_pm_homepage).to have_star_conversation_menu_item
    ai_pm_homepage.click_conversation_share_menu_item
    expect(page).to have_css(".ai-share-full-topic-modal")
  end
end

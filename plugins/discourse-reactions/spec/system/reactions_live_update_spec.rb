# frozen_string_literal: true

describe "Reactions | Live updates" do
  fab!(:viewer, :user)
  fab!(:reactor, :user)
  fab!(:topic)
  fab!(:op) { Fabricate(:post, topic:) }
  fab!(:post) { Fabricate(:post, topic:) }

  let(:post_fetches) { [] }

  before do
    SiteSetting.discourse_reactions_enabled = true
    SiteSetting.discourse_reactions_enabled_reactions = "laughing|hugs"
    sign_in(viewer)
  end

  around do |example|
    subscriber =
      ActiveSupport::Notifications.subscribe("process_action.action_controller") do |event|
        payload = event.payload
        if payload[:controller] == "PostsController" && payload[:action] == "show"
          post_fetches << payload[:params]["id"]
        end
      end
    example.run
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber)
  end

  def react(user, reaction)
    DiscourseReactions::PostReaction::Toggle.call(
      params: {
        post_id: post.id,
        reaction:,
      },
      guardian: user.guardian,
    )
  end

  def reaction_selector(reaction)
    "article[data-post-id='#{post.id}'] #discourse-reactions-list-emoji-#{post.id}-#{reaction}"
  end

  def expect_live_reaction_without_fetch
    expect(page).to have_css("article[data-post-id='#{post.id}']")
    expect(page).to have_no_css(reaction_selector("laughing"))
    react(reactor, "laughing")
    expect(page).to have_css(reaction_selector("laughing"))
    expect(post_fetches).to be_empty
  end

  it "shows another user's reaction without fetching the post" do
    visit post.url
    expect_live_reaction_without_fetch
  end

  context "with the nested view" do
    before do
      SiteSetting.nested_replies_enabled = true
      Fabricate(:nested_topic, topic:)
    end

    it "shows another user's reaction without fetching the post" do
      PageObjects::Pages::NestedView.new.visit_nested(topic)
      expect_live_reaction_without_fetch
    end
  end

  context "when the viewer ignores a user" do
    fab!(:ignored_user, :user)

    before do
      Fabricate(:ignored_user, user: viewer, ignored_user: ignored_user)
      react(ignored_user, "hugs")
    end

    it "fetches the post so the ignored user's reactions stay hidden" do
      visit post.url
      expect(page).to have_css("article[data-post-id='#{post.id}']")
      expect(page).to have_no_css(reaction_selector("hugs"))

      react(reactor, "laughing")

      expect(page).to have_css(reaction_selector("laughing"))
      expect(page).to have_no_css(reaction_selector("hugs"))
      expect(post_fetches).to eq([post.id.to_s])
    end
  end
end

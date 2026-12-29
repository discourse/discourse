# frozen_string_literal: true

describe "Reactions | Post reactions" do
  fab!(:current_user, :user)
  fab!(:topic)
  fab!(:post_1) { Fabricate(:post, topic:) }
  fab!(:post_2) { Fabricate(:post, topic:) }

  let(:reactions_button) do
    PageObjects::Components::PostReactionsButton.new("#post_#{post_2.post_number}")
  end
  let(:reactions_list) do
    PageObjects::Components::PostReactionsList.new("#post_#{post_2.post_number}")
  end
  let(:popup) { PageObjects::Components::PostReactionsPopup.new }

  before do
    SiteSetting.discourse_reactions_enabled = true
    sign_in(current_user)
  end

  it "shows a reaction after the undo window when like_count is 0 and blocks reacting on archived topics" do
    reaction = Fabricate(:reaction, post: post_2)
    Fabricate(:reaction_user, reaction:, user: current_user, post: post_2)
    Fabricate(
      :post_action,
      user: current_user,
      post: post_2,
      post_action_type_id: PostActionType.types[:like],
      created_at: 1.day.ago,
    )
    SiteSetting.post_undo_action_window_mins = 10
    post_2.update_column(:like_count, 0)

    visit post_2.url
    expect(reactions_list).to have_reaction(reaction.reaction_value)

    archived_topic = Fabricate(:topic, archived: true)
    Fabricate(:post, topic: archived_topic)
    unliked_post = Fabricate(:post, topic: archived_topic)

    visit unliked_post.url

    selector = "#post_#{unliked_post.post_number}"

    expect(page).to have_no_css("#{selector} .discourse-reactions-actions.can-toggle-reaction")

    find("#{selector} .discourse-reactions-reaction-button").click

    expect(page).to have_no_css(".dialog-body")
    expect(
      DiscourseReactions::ReactionUser.where(user: current_user, post: unliked_post).count,
    ).to eq(0)
  end

  it "supports default reactions, deny lists, enabled emoji filtering, allow_any_emoji, and URL-reserved popups" do
    other_user = Fabricate(:user)
    post_3 = Fabricate(:post, topic:)
    post_3_button = PageObjects::Components::PostReactionsButton.new("#post_#{post_3.post_number}")
    post_3_list = PageObjects::Components::PostReactionsList.new("#post_#{post_3.post_number}")

    DiscourseReactions::ReactionManager.new(
      reaction_value: "+1",
      user: other_user,
      post: post_3,
    ).toggle!

    visit post_2.url

    expect(post_3_list).to have_reaction("+1")
    post_3_list.click_reaction("+1")
    expect(popup).to be_open
    expect(popup).to have_user(other_user.username)

    reactions_button.hover_like_button(post_2.id)
    expect(reactions_button).to have_expanded_reactions_picker(post_2.id)
    reactions_button.pick_reaction("laughing")
    expect(reactions_list).to have_reaction("laughing")

    SiteSetting.emoji_deny_list = "middle_finger"
    visit post_3.url
    post_3_button.hover_like_button(post_3.id)
    expect(post_3_button).to have_expanded_reactions_picker(post_3.id)
    expect(post_3_button).to have_no_emoji("middle_finger")

    SiteSetting.discourse_reactions_allow_any_emoji = true
    visit post_3.url
    post_3_button.hover_like_button(post_3.id)
    expect(post_3_button).to have_expanded_reactions_picker(post_3.id)
    post_3_button.open_emoji_picker
    post_3_button.filter_emoji_picker("middle_finger")
    expect(post_3_button).to have_no_emoji_picker_emoji("middle_finger")

    visit post_3.url
    post_3_button.hover_like_button(post_3.id)
    expect(post_3_button).to have_expanded_reactions_picker(post_3.id)
    post_3_button.pick_any_reaction("yawning_face")
    expect(post_3_list).to have_reaction("yawning_face")

    SiteSetting.discourse_reactions_allow_any_emoji = false
    SiteSetting.discourse_reactions_enabled_reactions = "clap|hugs"
    visit post_3.url
    post_3_button.hover_like_button(post_3.id)
    expect(post_3_button).to have_expanded_reactions_picker(post_3.id)
    expect(post_3_button).to have_no_emoji("open_mouth")
    expect(post_3_button).to have_emoji("clap")
    expect(post_3_button).to have_emoji("hugs")
  end

  context "when emojis are disabled" do
    fab!(:other_user, :user)
    fab!(:laughing) { Fabricate(:reaction, post: post_2, reaction_value: "laughing") }

    before do
      SiteSetting.enable_emoji = false
      Fabricate(:reaction_user, reaction: laughing, user: other_user, post: post_2)
    end

    it "degrades reactions to likes" do
      visit post_2.url
      expect(reactions_list).to have_reaction_icon("heart", "d-liked")
      expect(reactions_list).to have_no_reaction("laughing")

      reactions_button.hover_like_button(post_2.id)
      expect(reactions_button).to have_no_expanded_reactions_picker(post_2.id)

      reactions_button.click_like_button(post_2.id)
      page.refresh
      expect(reactions_list).to have_reaction_icon("heart", "d-liked")

      reactions_list.click_counter
      expect(popup).to have_no_filters
      expect(popup).to have_user_reaction_icon(current_user, "d-liked")
      expect(popup).to have_user_reaction_icon(other_user, "d-liked")
    end
  end
end

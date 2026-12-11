# frozen_string_literal: true

describe "PM user removal" do
  fab!(:current_user, :admin)
  fab!(:other_user, :user)

  let(:topic_page) { PageObjects::Pages::Topic.new }
  let(:dialog) { PageObjects::Components::Dialog.new }

  before { sign_in(current_user) }

  it "removes a user from the PM list" do
    pm =
      create_post(
        user: current_user,
        target_usernames: [other_user.username],
        archetype: Archetype.private_message,
      ).topic

    topic_page.visit_topic(pm)

    find(".user[data-id='#{other_user.id}'] .remove-invited").click

    expect(dialog).to have_content(
      I18n.t("js.private_message_info.remove_direct_invitation", name: other_user.username),
    )
    expect(pm.allowed_users).to include(other_user)
    dialog.click_yes

    expect(page).to have_selector(
      ".small-action-contents",
      text: "Removed the direct invitation for @#{other_user.username} just now",
    )
  end

  it "redirects a regular recipient to their inbox when removing their invitation" do
    recipient = Fabricate(:user)
    sign_in(recipient)
    pm =
      create_post(
        user: current_user,
        target_usernames: [recipient.username],
        archetype: Archetype.private_message,
      ).topic
    topic_page.visit_topic(pm)
    find(".user[data-id='#{recipient.id}'] .remove-invited").click
    dialog.click_yes

    expect(page).to have_current_path("/u/#{recipient.username}/messages")
    expect(pm.allowed_users.reload).not_to include(recipient)
  end

  it "keeps an admin on the PM after removing their direct invitation" do
    pm =
      create_post(
        user: current_user,
        target_usernames: [other_user.username],
        archetype: Archetype.private_message,
      ).topic
    topic_page.visit_topic(pm)
    find(".user[data-id='#{current_user.id}'] .remove-invited").click
    dialog.click_yes

    expect(page).to have_no_selector(".user[data-id='#{current_user.id}']")
    expect(page).to have_current_path(%r{/t/[^/]+/#{pm.id}(?:/\d+)?})
    expect(pm.allowed_users.reload).not_to include(current_user)
    expect(current_user.guardian.can_see?(pm)).to eq(true)
  end

  it "removes a group from the PM list" do
    group =
      Fabricate(:group, messageable_level: Group::ALIAS_LEVELS[:everyone]).tap do |g|
        g.add(other_user)
      end

    pm =
      create_post(
        user: current_user,
        target_group_names: [group.name],
        archetype: Archetype.private_message,
      ).topic

    topic_page.visit_topic(pm)

    find(".group[data-id='#{group.id}'] .remove-invited").click

    expect(page).to have_selector(".small-action-contents", text: "Removed @#{group.name} just now")
  end
end

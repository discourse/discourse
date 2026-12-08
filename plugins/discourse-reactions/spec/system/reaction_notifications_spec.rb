# frozen_string_literal: true

describe "Reactions | Notifications" do
  fab!(:current_user, :user)
  fab!(:acting_user_1) { Fabricate(:user, name: "Bruce Wayne I") }
  fab!(:acting_user_2) { Fabricate(:user, name: "Bruce Wayne II") }

  fab!(:one_reaction_notification) do
    Fabricate(:one_reaction_notification, user: current_user, acting_user: acting_user_1)
  end

  fab!(:two_reactions_notification) do
    Fabricate(
      :multiple_reactions_notification,
      user: current_user,
      count: 2,
      acting_user: acting_user_1,
      acting_user_2: acting_user_2,
    )
  end

  fab!(:three_reactions_notification) do
    Fabricate(
      :multiple_reactions_notification,
      user: current_user,
      count: 3,
      acting_user: acting_user_1,
      acting_user_2: acting_user_2,
    )
  end

  let(:user_menu) { PageObjects::Components::UserMenu.new }

  before do
    SiteSetting.discourse_reactions_enabled = true
    sign_in(current_user)
  end

  it "renders reactions notifications correctly in the user menu" do
    visit("/")

    user_menu.open

    expected_labels = [
      I18n.t(
        "js.notifications.reaction_multiple_users",
        username: acting_user_2.username,
        count: 2,
      ),
      I18n.t(
        "js.notifications.reaction_2_users",
        username: acting_user_2.username,
        username2: acting_user_1.username,
      ),
      acting_user_1.username,
    ]

    # The menu can replace its rows when the notifications refresh. Check count and order
    # together by reading the current labels in a single DOM snapshot.
    actual_labels = []
    labels_match =
      have_css("#quick-access-all-notifications") do |panel|
        actual_labels = panel.evaluate_script(<<~JS)
          Array.from(this.querySelectorAll(".notification.reaction .item-label"))
            .filter(label => label.checkVisibility({ opacityProperty: true, visibilityProperty: true }))
            .map(label => label.innerText.trim())
        JS
        actual_labels == expected_labels
      end

    failure_message = -> do
      "Expected ordered reaction labels #{expected_labels.inspect}, got #{actual_labels.inspect}"
    end
    expect(page).to labels_match, failure_message
  end

  context "when prioritize full names in ux site setting is on" do
    fab!(:acting_user_3) { Fabricate(:user, username: "missingno", name: nil) }
    fab!(:null_name_notification) do
      Fabricate(
        :multiple_reactions_notification,
        user: current_user,
        count: 2,
        acting_user: acting_user_3,
        acting_user_2: acting_user_2,
      )
    end

    before { SiteSetting.prioritize_full_name_in_ux = true }

    it "shows full names for reactions and falls back to username when a name is missing" do
      visit("/")
      user_menu.open

      reaction = "#quick-access-all-notifications .notification.reaction"

      expect(page).to have_css(
        "#{reaction}:nth-child(2 of .notification.reaction) .item-label",
        exact_text:
          I18n.t(
            "js.notifications.reaction_multiple_users",
            username: acting_user_2.name,
            count: 2,
          ),
      )

      third_label = "#{reaction}:nth-child(3 of .notification.reaction) .item-label"
      expect(page).to have_css(
        third_label,
        exact_text:
          I18n.t(
            "js.notifications.reaction_2_users",
            username: acting_user_2.name,
            username2: acting_user_1.name,
          ),
      )

      expect(page).to have_css(third_label, text: acting_user_1.name)

      expect(page).to have_css(
        "#{reaction}:nth-child(1 of .notification.reaction) .item-label",
        exact_text:
          I18n.t(
            "js.notifications.reaction_2_users",
            username: acting_user_2.name,
            username2: acting_user_3.username,
          ),
      )
    end
  end
end

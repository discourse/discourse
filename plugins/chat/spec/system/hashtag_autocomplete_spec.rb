# frozen_string_literal: true

describe "Using #hashtag autocompletion to search for and lookup channels" do
  fab!(:user)
  fab!(:channel1) { Fabricate(:chat_channel, name: "Music Lounge", slug: "music") }
  fab!(:channel2) { Fabricate(:chat_channel, name: "Random", slug: "random") }
  fab!(:category) { Fabricate(:category, name: "Raspberry", slug: "raspberry-beret") }
  fab!(:tag) { Fabricate(:tag, name: "razed") }
  fab!(:topic)
  fab!(:post) { Fabricate(:post, topic: topic) }
  fab!(:message1) { Fabricate(:chat_message, chat_channel: channel1) }

  let(:chat_page) { PageObjects::Pages::Chat.new }
  let(:chat_channel_page) { PageObjects::Pages::ChatChannel.new }
  let(:topic_page) { PageObjects::Pages::Topic.new }

  before do
    chat_system_bootstrap(user, [channel1, channel2])
    sign_in(user)
  end

  it "resolves a rich chat hashtag in channel order after a topic autocomplete search" do
    SiteSetting.enable_composer_picker_and_rich_chat = true
    category.update!(slug: channel2.slug)
    user.user_option.update!(composition_mode: UserOption.composition_mode_types[:markdown])
    topic_page.visit_topic_and_open_composer(topic)
    post_input = find("#reply-control textarea.d-editor-input")
    post_input.send_keys("Topic ##{channel2.slug}")
    expect(page).to have_css(".hashtag-autocomplete__link", text: category.name)
    post_input.send_keys(:escape)

    chat_page.prefers_drawer
    chat_page.open_from_header
    PageObjects::Pages::ChatDrawer.new.open_channel(channel1)
    chat_channel_page.composer.toggle_editor
    PageObjects::CDP.new.copy_paste(
      "##{channel2.slug} ",
      css_selector: ".chat-composer__input.ProseMirror",
    )
    expect(page).to have_css(".chat-composer__input .hashtag-cooked", text: channel2.name)
    find(".chat-composer .-send").click
    expect(page).to have_css(
      ".chat-message-text a.hashtag-cooked[data-type=channel]",
      text: channel2.name,
    )
  end

  it "prioritises channels in chat autocomplete and renders saved channel, category, and tag hashtags" do
    chat_page.visit_channel(channel1)
    chat_channel_page.composer.send_keys("this is #ra")
    expect(page).to have_css(
      ".hashtag-autocomplete .hashtag-autocomplete__option .hashtag-autocomplete__link",
      count: 3,
    )
    hashtag_results = page.all(".hashtag-autocomplete__link", count: 3)
    expect(hashtag_results.map(&:text).map { |r| r.gsub("\n", " ") }).to eq(
      ["Random", "Raspberry", "razed (x0)"],
    )

    chat_channel_page.fill_composer("")
    chat_channel_page.type_in_composer(
      "this is #random and this is #raspberry-beret and this is #razed which is cool",
    )
    chat_channel_page.click_send_message

    try_until_success do
      message =
        Chat::Message.find_by(
          user: user,
          message: "this is #random and this is #raspberry-beret and this is #razed which is cool",
        )

      expect(message).not_to eq(nil)
      expect(chat_channel_page.messages).to have_message(id: message.id)
    end

    expect(page).to have_css(".hashtag-cooked[aria-label]", count: 3)

    cooked_hashtags = page.all(".hashtag-cooked", count: 3)

    expect(cooked_hashtags[0]["outerHTML"]).to have_tag(
      "a",
      with: {
        class: "hashtag-cooked",
        href: channel2.relative_url,
        "data-type": "channel",
        "data-slug": "random",
        "data-id": channel2.id,
        "aria-label": "Random",
      },
    ) do
      with_tag(
        "svg",
        with: {
          class:
            "fa d-icon d-icon-comment svg-icon hashtag-color--channel-#{channel2.id} svg-string",
        },
      ) { with_tag("use", with: { href: "#comment" }) }
    end

    expect(cooked_hashtags[1]["outerHTML"]).to have_tag(
      "a",
      with: {
        class: "hashtag-cooked",
        href: category.url,
        "data-type": "category",
        "data-slug": "raspberry-beret",
        "data-id": category.id,
        "aria-label": "Raspberry",
      },
    ) do
      with_tag(
        "span",
        with: {
          class: "hashtag-category-square hashtag-color--category-#{category.id}",
        },
      )
    end

    expect(cooked_hashtags[2]["outerHTML"]).to have_tag(
      "a",
      with: {
        class: "hashtag-cooked",
        href: tag.url,
        "data-type": "tag",
        "data-slug": "razed",
        "data-id": tag.id,
        "aria-label": "razed",
      },
    ) do
      with_tag(
        "svg",
        with: {
          class: "fa d-icon d-icon-tag svg-icon hashtag-color--tag-#{tag.id} svg-string",
        },
      ) { with_tag("use", with: { href: "#tag" }) }
    end
  end

  context "when a user cannot access the category for a cooked channel hashtag" do
    fab!(:admin)
    fab!(:manager_group) { Fabricate(:group, name: "Managers") }
    fab!(:private_category) do
      Fabricate(:private_category, name: "Management", slug: "management", group: manager_group)
    end
    fab!(:admin_group_user) { Fabricate(:group_user, user: admin, group: manager_group) }
    fab!(:management_channel) do
      Fabricate(:chat_channel, chatable: private_category, slug: "management")
    end
    fab!(:post_with_private_category) do
      raw = "this is a secret #management::channel channel"
      Fabricate(
        :post,
        topic: topic,
        raw: raw,
        cooked: PrettyText.cook(raw, user_id: admin.id),
        user: admin,
      )
    end
    fab!(:message_with_private_channel) do
      message = "this is a secret #management channel"
      Fabricate(
        :chat_message,
        chat_channel: channel1,
        user: admin,
        message: message,
        cooked: Chat::Message.cook(message, user_id: admin.id),
      )
    end

    before { management_channel.add(admin) }

    it "shows a default color and css class for the channel icon in a post" do
      topic_page.visit_topic(topic, post_number: post_with_private_category.post_number)
      expect(page).to have_css(".hashtag-cooked")
      css_class = ".hashtag-color--channel--#{management_channel.id}"
      expect(find("#hashtag-css-generator", visible: false).text(:all)).not_to include(css_class)
    end

    it "shows a default color and css class for the channel icon in a channel" do
      chat_page.visit_channel(channel1)
      expect(page).to have_css(".hashtag-cooked")
      css_class = ".hashtag-color--channel-#{management_channel.id}"
      expect(find("#hashtag-css-generator", visible: false).text(:all)).not_to include(css_class)
    end
  end

  describe "using channel hashtags in the topic composer" do
    it "deprioritises channels in topic autocomplete and shows the selected channel in preview" do
      topic_page.visit_topic_and_open_composer(topic)
      expect(topic_page).to have_expanded_composer
      topic_page.type_in_composer("something #ra")
      expect(page).to have_css(
        ".hashtag-autocomplete .hashtag-autocomplete__option .hashtag-autocomplete__link",
        count: 3,
      )
      hashtag_results = page.all(".hashtag-autocomplete__link", count: 3)
      expect(hashtag_results.map(&:text).map { |r| r.gsub("\n", " ") }).to eq(
        ["Raspberry", "razed (x0)", "Random"],
      )

      topic_page.type_in_composer("ndo")
      expect(page).to have_css(
        ".hashtag-autocomplete .hashtag-autocomplete__option .hashtag-autocomplete__link",
        count: 1,
      )
      find(".d-icon-comment.hashtag-color--channel-#{channel2.id}").find(:xpath, "..").click
      expect(topic_page.composer.preview).to have_css(
        ".hashtag-cooked .d-icon-comment.hashtag-color--channel-#{channel2.id}",
      )
    end

    it "renders the selected channel hashtag correctly in the topic rich composer" do
      topic_page.visit_topic_and_open_composer(topic)
      expect(topic_page).to have_expanded_composer
      topic_page.composer.toggle_rich_editor
      topic_page.type_in_composer("something #rando")
      expect(page).to have_css(
        ".hashtag-autocomplete .hashtag-autocomplete__option .hashtag-autocomplete__link",
        count: 1,
      )
      find(".d-icon-comment.hashtag-color--channel-#{channel2.id}").find(:xpath, "..").click
      expect(topic_page.composer.rich_editor).to have_css(
        ".hashtag-cooked .d-icon-comment.hashtag-color--channel-#{channel2.id}",
      )
      expect(topic_page.composer.rich_editor).to have_css(
        ".hashtag-cooked svg use[href=\"#comment\"]",
      )
    end

    it "cooks the post with the channel hashtag on submit" do
      SiteSetting.chat_allowed_groups =
        "#{Group::AUTO_GROUPS[:anonymous_users]}|#{Group::AUTO_GROUPS[:everyone]}"
      topic_page.visit_topic_and_open_composer(topic)
      expect(topic_page).to have_expanded_composer
      topic_page.type_in_composer("something #random is what i am typing")
      topic_page.send_reply

      expect(topic_page).to have_post_number(2)
      topic_page.within_post(2) do
        expect(page).to have_css(
          ".hashtag-cooked .d-icon-comment.hashtag-color--channel-#{channel2.id}",
        )
      end
    end
  end
end

# frozen_string_literal: true

RSpec.describe "AI Bot docked composer" do
  let(:topic_page) { PageObjects::Pages::Topic.new }

  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }

  fab!(:claude_2) do
    Fabricate(
      :llm_model,
      provider: "anthropic",
      url: "https://api.anthropic.com/v1/messages",
      name: "claude-2",
      display_name: "Claude 2",
    )
  end

  fab!(:general_agent) do
    AiAgent
      .find(DiscourseAi::Agents::Agent.system_agents[DiscourseAi::Agents::General])
      .tap do |agent|
        agent.update!(default_llm: claude_2)
        agent.ensure_user!
      end
  end
  fab!(:bot_user) do
    enable_current_plugin
    toggle_enabled_bots(bots: [claude_2])
    SiteSetting.ai_bot_enabled = true
    general_agent.user
  end

  fab!(:pm) do
    Fabricate(
      :private_message_topic,
      title: "A bot conversation",
      user: user,
      last_posted_at: Time.zone.now,
      topic_allowed_users: [
        Fabricate.build(:topic_allowed_user, user: user),
        Fabricate.build(:topic_allowed_user, user: bot_user),
      ],
    )
  end

  fab!(:first_post) { Fabricate(:post, topic: pm, user: user, post_number: 1, raw: "Hello bot") }
  fab!(:regular_topic) { Fabricate(:topic, user: user) }
  fab!(:bot_post) do
    Fabricate(
      :post,
      topic: pm,
      user: bot_user,
      post_number: 2,
      raw: "Hello user. [Read this forum topic](#{regular_topic.relative_url}).",
    )
  end
  fab!(:bot_post_with_new_topic_link) do
    Fabricate(
      :post,
      topic: pm,
      user: bot_user,
      post_number: 3,
      raw: "Need more help? [Click here to ask a question](/new-topic) in the forum.",
    )
  end

  fab!(:regular_post) { Fabricate(:post, topic: regular_topic, user: user, raw: "Regular topic") }

  before do
    enable_current_plugin
    pm.custom_fields[DiscourseAi::AiBot::TOPIC_AI_BOT_PM_FIELD] = "t"
    pm.custom_fields[DiscourseAi::AiBot::TOPIC_AI_AGENT_ID_FIELD] = general_agent.id
    pm.custom_fields[DiscourseAi::AiBot::TOPIC_AI_LLM_MODEL_ID_FIELD] = claude_2.id
    pm.save_custom_fields
    toggle_enabled_bots(bots: [claude_2])
    SiteSetting.navigation_menu = "sidebar"
    SiteSetting.ai_bot_allowed_groups = "#{Group::AUTO_GROUPS[:trust_level_0]}"
    SiteSetting.ai_bot_enable_docked_composer = true
    Jobs.run_immediately!
    sign_in(user)
  end

  it "shows the docked reply controls, lets the user reveal the toolbar, and clears a sent reply" do
    topic_page.visit_topic(pm)

    expect(page).to have_css(".ai-bot-docked-composer")
    expect(page).to have_css(".ai-bot-docked-composer .d-editor-input")
    expect(page).to have_no_css(".ai-bot-docked-composer .agent-llm-selector")
    # The docked composer replaces the topic footer entirely, so it is not
    # rendered (rather than hidden via CSS).
    expect(page).to have_no_css("#topic-footer-buttons")

    expect(page).to have_css(".ai-bot-docked-composer.docked-composer--toolbar-hidden")
    expect(page).to have_no_css(".d-editor-button-bar__wrap", visible: true)

    find(".ai-bot-docked-composer__toolbar-toggle").click

    expect(page).to have_no_css(".ai-bot-docked-composer.docked-composer--toolbar-hidden")

    DiscourseAi::Completions::Llm.with_prepared_responses(["Bot reply to docked message"]) do
      find(".ai-bot-docked-composer .d-editor-input").fill_in(
        with: "Message from the docked composer",
      )
      find(".ai-bot-docked-composer .d-editor-input").send_keys(:enter)

      expect(page).to have_css(".cooked", text: "Message from the docked composer")
      within(".ai-bot-docked-composer") do
        expect(page).to have_field(class: "d-editor-input", with: "")
      end
    end
  end

  shared_examples "a keyboard-anchored draft" do |mode, width, height|
    it "keeps a growing and shrinking #{mode} draft above the mobile keyboard", mobile: true do
      page.current_window.resize_to(width, height)
      user.user_option.update!(composition_mode: UserOption.composition_mode_types[mode])
      topic_page.visit_topic(pm)
      editor = find(".ai-bot-docked-composer")
      input = editor.find(".d-editor-input")
      scroller = mode == :rich ? editor.find(".ProseMirror-container") : input
      input.click

      original_height = page.evaluate_script("window.innerHeight")
      topic_height = editor.evaluate_script("this.parentElement.offsetHeight")

      # Simulate the space taken by the on-screen keyboard in a headless browser.
      page.execute_script(<<~JS)
        // iOS can shrink innerHeight while the fixed containing block keeps its height.
        window.innerHeight = 480;
        Object.defineProperties(visualViewport, {
          height: { configurable: true, value: 400 },
          offsetTop: { configurable: true, value: 20 }
        });
        visualViewport.dispatchEvent(new Event("resize"));
      JS

      try_until_success do
        expect(editor.evaluate_script("getComputedStyle(this).position")).to eq("fixed")
      end
      expect(editor.evaluate_script("this.parentElement.offsetHeight")).to eq(topic_height)
      border = editor.find(".d-editor-textarea-wrapper")
      expect(border.evaluate_script("this.getBoundingClientRect().left")).to be > 0
      expect(border.evaluate_script("this.getBoundingClientRect().right")).to be < width
      short_height = editor.evaluate_script("this.offsetHeight")
      input.set("A")
      expect(editor.evaluate_script("this.offsetHeight")).to eq(short_height)
      input.set(("A line of draft text " * 200).strip)
      try_until_success do
        send_button = editor.find(".docked-composer__submit-btn")
        expect(send_button.evaluate_script("this.getBoundingClientRect().bottom")).to be <= 420
        expect(editor.evaluate_script("this.offsetHeight")).to be > short_height
      end

      editor.find(".ai-bot-docked-composer__toolbar-toggle").click

      try_until_success do
        expect(editor.evaluate_script("this.getBoundingClientRect().top")).to be >= 20
        expect(editor.evaluate_script("this.getBoundingClientRect().bottom")).to be_within(1).of(
          420,
        )
        expect(scroller.evaluate_script("this.scrollHeight > this.clientHeight")).to eq(true)
        send_button = editor.find(".docked-composer__submit-btn")
        expect(send_button.evaluate_script("this.getBoundingClientRect().bottom")).to be <= 420
      end

      editor.find(".ai-bot-docked-composer__toolbar-toggle").click
      input.set("Short draft")
      try_until_success do
        expect(editor.evaluate_script("this.offsetHeight")).to be_within(1).of(short_height)
        expect(editor.evaluate_script("this.getBoundingClientRect().bottom")).to be_within(1).of(
          420,
        )
      end

      page.execute_script(<<~JS, original_height)
        window.innerHeight = arguments[0];
        delete visualViewport.height;
        delete visualViewport.offsetTop;
        visualViewport.dispatchEvent(new Event("resize"));
      JS
      try_until_success do
        expect(editor.evaluate_script("getComputedStyle(this).position")).to eq("sticky")
      end
    end
  end

  include_examples "a keyboard-anchored draft", :markdown, 620, 540
  include_examples "a keyboard-anchored draft", :rich, 390, 844

  it "keeps the editor and Send inside the panned landscape viewport with the keyboard open",
     mobile: true do
    page.current_window.resize_to(852, 393)
    user.user_option.update!(composition_mode: UserOption.composition_mode_types[:markdown])
    topic_page.visit_topic(pm)
    editor = find(".ai-bot-docked-composer")
    editor.find(".ai-bot-docked-composer__toolbar-toggle").click
    input = editor.find("textarea.d-editor-input")
    input.set("A long landscape draft " * 100)

    # Panned and zoomed viewport measured in the installed iPhone PWA with the iOS keyboard open.
    page.execute_script(<<~JS)
      Object.defineProperties(visualViewport, {
        scale: { configurable: true, value: 852 / 741 },
        height: { configurable: true, value: 113 },
        offsetTop: { configurable: true, value: 104 },
        width: { configurable: true, value: 741 },
        offsetLeft: { configurable: true, value: 111 }
      });
      visualViewport.dispatchEvent(new Event("resize"));
    JS
    try_until_success do
      border = editor.find(".d-editor-textarea-wrapper")
      left, right =
        border.evaluate_script(
          "Array.of(this.getBoundingClientRect().left, this.getBoundingClientRect().right)",
        )
      expect(left).to be >= 111
      expect(right).to be <= 852
      expect(left - 111).to be_within(1).of(852 - right)
      expect(editor.evaluate_script("this.getBoundingClientRect().top")).to be >= 104
      send_button = editor.find(".docked-composer__submit-btn")
      expect(send_button.evaluate_script("this.getBoundingClientRect().bottom")).to be <= 217
    end
  end

  it "keeps the pending reply visible at the bottom of the keyboard-open conversation",
     mobile: true do
    Jobs.run_later!
    page.current_window.resize_to(390, 844)
    8.times { |i| Fabricate(:post, topic: pm, user: user, raw: "Conversation message #{i}") }
    topic_page.visit_topic(pm)
    editor = find(".ai-bot-docked-composer")
    editor.find(".ai-bot-docked-composer__toolbar-toggle").click
    editor.find("textarea").fill_in(with: "Waiting for a reply")
    page.execute_script(<<~JS)
      Object.defineProperty(visualViewport, "height", { configurable: true, value: 425 });
      visualViewport.dispatchEvent(new Event("resize"));
    JS
    stream = find(".post-stream.ai-bot-keyboard-scroll__posts")
    editor.find(".docked-composer__submit-btn").click
    expect(stream).to have_css(".ai-bot-reply-placeholder__username", obscured: false)

    page.execute_script(<<~JS)
      delete visualViewport.height;
      visualViewport.dispatchEvent(new Event("resize"));
    JS
    expect(page).to have_no_css(".post-stream .ai-bot-reply-placeholder", visible: :all)
    expect(page).to have_css(".ai-bot-reply-placeholder", visible: :all)

    editor.find("textarea").click
    page.execute_script(<<~JS)
      window.scrollTo(0, document.documentElement.scrollHeight);
      Object.defineProperty(visualViewport, "height", { configurable: true, value: 425 });
      visualViewport.dispatchEvent(new Event("resize"));
    JS
    expect(stream).to have_css(".ai-bot-reply-placeholder__username", obscured: false)
  end

  it "scrolls the formatting toolbar and sends a reply on a narrow screen", mobile: true do
    page.current_window.resize_to(390, 844)
    topic_page.visit_topic(pm)
    editor = find(".ai-bot-docked-composer")
    editor.find(".ai-bot-docked-composer__toolbar-toggle").click
    editor.find("textarea.d-editor-input").fill_in(with: "Reply with the toolbar open")

    editor.find(".d-overflow-controls__btn.--right").click
    editor.find(".d-overflow-controls__btn.--left").click
    expect(editor).to have_no_css(".d-overflow-controls__btn.--left")

    DiscourseAi::Completions::Llm.with_prepared_responses(["Bot reply"]) do
      editor.find(".docked-composer__submit-btn").click
      expect(page).to have_css(".cooked", text: "Reply with the toolbar open")
    end
  end

  it "inserts a newline on mobile and sends the draft with the send button", mobile: true do
    topic_page.visit_topic(pm)
    editor = find(".ai-bot-docked-composer")
    input = editor.find("textarea.d-editor-input")
    input.fill_in(with: "First line")
    input.send_keys(:enter, "Second line")

    expect(input.value).to eq("First line\nSecond line")
    DiscourseAi::Completions::Llm.with_prepared_responses(["Bot reply"]) do
      editor.find(".docked-composer__submit-btn").click
      expect(page).to have_css(".cooked", text: "First line\nSecond line")
    end
  end

  it "honors the modified Enter preference on desktop" do
    user.user_option.update!(send_shortcut: "meta_enter")
    topic_page.visit_topic(pm)
    input = find(".ai-bot-docked-composer textarea.d-editor-input")
    input.fill_in(with: "Desktop reply")
    input.send_keys(:enter)
    expect(input.value).to eq("Desktop reply\n")

    DiscourseAi::Completions::Llm.with_prepared_responses(["Bot reply"]) do
      input.send_keys(%i[control enter])
      expect(page).to have_css(".cooked", text: "Desktop reply")
    end
  end

  it "does not render the docked composer on regular topics" do
    topic_page.visit_topic(regular_topic)

    expect(page).to have_css("#topic-footer-buttons .create")
    expect(page).to have_no_css(".ai-bot-docked-composer")
  end

  it "cleans up when navigating from a bot PM to a regular topic" do
    topic_page.visit_topic(pm)
    expect(page).to have_css(".ai-bot-docked-composer")
    expect(page).to have_css("body.has-ai-bot-docked-composer")

    find("#post_2 .cooked").click_link("Read this forum topic")

    expect(topic_page).to have_topic_title(regular_topic.title)
    expect(page).to have_css("#topic-footer-buttons .create")
    expect(page).to have_no_css(".ai-bot-docked-composer")
    expect(page).to have_no_css("body.has-ai-bot-docked-composer")
  end

  it "edits a post through the docked composer" do
    topic_page.visit_topic(pm)

    find("#post_1 button.edit").click

    expect(page).to have_css(".ai-bot-docked-composer__editing")
    expect(page).to have_no_css("#reply-control.composer-action-edit")
    expect(find(".ai-bot-docked-composer .d-editor-input").value).to eq("Hello bot")

    find(".ai-bot-docked-composer .d-editor-input").fill_in(with: "Edited bot message")
    find(".ai-bot-docked-composer .docked-composer__submit-btn").click

    expect(page).to have_no_css(".ai-bot-docked-composer__editing")
    expect(page).to have_css("#post_1", text: "Edited bot message")
  end

  it "falls back to the standard composer when the docked composer is disabled" do
    SiteSetting.ai_bot_enable_docked_composer = false
    topic_page.visit_topic(pm)

    expect(page).to have_css("#topic-footer-buttons .create")
    expect(page).to have_no_css(".ai-bot-docked-composer")
  end

  it "navigates away to the homepage and opens the new-topic composer when a /new-topic link is clicked" do
    topic_page.visit_topic(pm)
    expect(page).to have_css(".ai-bot-docked-composer")

    find(
      "article[data-post-id='#{bot_post_with_new_topic_link.id}'] .cooked a[href='/new-topic']",
    ).click

    expect(page).to have_current_path("/latest", ignore_query: true)
    expect(page).to have_no_css("body.has-ai-bot-docked-composer")

    composer = PageObjects::Components::Composer.new
    expect(composer).to be_opened
  end
end

# frozen_string_literal: true

describe "Composer redesign" do
  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:category)
  fab!(:topic) { Fabricate(:topic, category: category) }
  fab!(:first_post) { Fabricate(:post, topic: topic) }

  let(:composer) { PageObjects::Components::Composer.new }
  let(:topic_page) { PageObjects::Pages::Topic.new }

  before { sign_in(user) }

  context "when enable_composer_redesign is enabled" do
    before { SiteSetting.enable_composer_redesign = true }

    shared_examples "editing a landscape draft" do |mode|
      it "lets the user scroll back and edit a landscape #{mode} draft above the keyboard",
         mobile: true do
        resize_window(width: 844, height: 390) do
          visit("/new-topic")
          expect(composer).to be_opened

          draft = (1..14).map { |number| "Draft line #{number}" }.join("\n")
          composer.fill_content(draft)
          composer.toggle_rich_editor if mode == :rich
          composer.composer_input.send_keys(%i[control end])

          # The iPhone keyboard shrinks the visual viewport while the layout viewport stays put.
          page.execute_script(<<~JS)
            Object.defineProperty(window.visualViewport, "height", { configurable: true, value: 165 });
            window.visualViewport.dispatchEvent(new Event("resize"));
          JS

          try_until_success { expect(composer.height).to eq(165) }
          input = composer.composer_input
          try_until_success do
            bounds = input.native.bounding_box
            expect(bounds["y"]).to be >= 0
            expect(bounds["y"] + bounds["height"]).to be <= 165
          end
          expect(input.evaluate_script("this.scrollTop")).to be_positive

          try_until_success do
            composer.swipe_down
            expect(input.evaluate_script("this.scrollTop")).to eq(0)
          end
          expect(input).to match_css(":focus")
          input.click(x: 24, y: 18)
          input.send_keys(:home, "Reviewed ")

          composer.fill_title("Reviewed landscape draft")
          composer.submit
          expect(topic_page).to have_post_content(post_number: 1, content: "Reviewed Draft line 1")
          expect(topic_page).to have_post_content(post_number: 1, content: "Draft line 14")
        end
      end
    end

    include_examples "editing a landscape draft", :markdown
    include_examples "editing a landscape draft", :rich

    it "lets the user scroll to the title in landscape and swipe to dismiss again in portrait",
       mobile: true do
      resize_window(width: 320, height: 568) do
        visit("/new-topic")
        composer.fill_content("A short draft")

        resize_window(width: 568, height: 120) do
          try_until_success do
            expect(composer.height).to eq(120)
            expect(composer).to be_title_obscured
          end
          try_until_success do
            composer.swipe_down
            expect(composer).not_to be_title_obscured
          end
          expect(composer.composer_input).to match_css(":focus")
        end

        try_until_success do
          composer.swipe_down
          expect(composer.composer_input).not_to match_css(":focus")
        end
      end
    end

    it "lets the user create a topic with the redesigned composer" do
      visit("/new-topic")

      expect(composer).to be_opened
      expect(composer).to have_footer_toolbar
      expect(composer).to have_title_below_category_row

      composer.fill_title("Topic from the redesigned composer")
      composer.fill_content("The content of the topic")
      composer.submit

      expect(topic_page).to have_topic_title("Topic from the redesigned composer")
      expect(topic_page).to have_post_content(post_number: 1, content: "The content of the topic")
    end

    it "lets the user reply to a topic with the redesigned composer" do
      topic_page.visit_topic(topic)
      topic_page.click_reply_button

      expect(composer).to be_opened
      expect(composer).to have_footer_toolbar

      composer.fill_content("A reply from the redesigned composer")
      composer.submit

      expect(topic_page).to have_post_content(
        post_number: 2,
        content: "A reply from the redesigned composer",
      )
    end

    it "shows the recipient selector in the top row when the user composes a personal message" do
      visit("/new-message")

      expect(composer).to be_opened
      expect(composer).to have_pm_recipients_in_category_row
      expect(composer).to have_title_below_category_row
    end

    it "shows the toolbar even if the user hid it in the legacy composer", mobile: true do
      visit("/")
      page.execute_script("window.localStorage.setItem('discourse_toolbar-enabled', 'false');")

      visit("/new-topic")

      expect(composer).to be_opened
      expect(composer).to have_footer_toolbar
    end

    it "keeps the toolbar laid out as the composer narrows past the footer breakpoint" do
      visit("/new-topic")

      expect(composer).to be_opened

      [560, 610, 625, 638, 655, 700].each do |width|
        resize_window(width: width, height: 900) do
          expect(composer).to have_uncollapsed_footer_toolbar, "toolbar collapsed at #{width}px"
        end
      end
    end
  end

  context "when enable_composer_redesign is disabled" do
    before { SiteSetting.enable_composer_redesign = false }

    it "shows the user the legacy composer layout" do
      visit("/new-topic")

      expect(composer).to be_opened
      expect(composer).to have_inline_toolbar
      expect(composer).to have_no_footer_toolbar
      expect(composer).to have_title_in_category_row
    end

    it "lets the user hide and show the toolbar on mobile", mobile: true do
      SiteSetting.tagging_enabled = true
      SiteSetting.pm_tags_allowed_for_groups = Group::AUTO_GROUPS[:trust_level_0]

      resize_window(width: 375) do
        visit("/new-message")

        expect(composer).to be_opened
        expect(composer).to have_stacked_message_tag_picker
        expect(composer).to have_visible_toolbar

        composer.toggle_toolbar
        expect(composer).to have_no_visible_toolbar

        composer.toggle_toolbar
        expect(composer).to have_visible_toolbar
      end
    end
  end
end

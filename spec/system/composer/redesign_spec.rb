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

    def resize_visual_viewport(height:, scale: 1, offset_top: 0)
      page.execute_script(<<~JS, height, scale, offset_top)
        const viewport = window.visualViewport;
        Object.defineProperties(viewport, {
          height: { configurable: true, value: arguments[0] },
          scale: { configurable: true, value: arguments[1] },
          offsetTop: { configurable: true, value: arguments[2] }
        });
        viewport.dispatchEvent(new Event("resize"));
      JS
    end

    def set_phone_viewport(cdp, width:, screen_height:, height: screen_height)
      landscape = width > screen_height
      cdp.send_message(
        "Emulation.setDeviceMetricsOverride",
        params: {
          mobile: true,
          deviceScaleFactor: 3,
          width:,
          height:,
          screenWidth: width,
          screenHeight: screen_height,
          screenOrientation: {
            type: landscape ? "landscapePrimary" : "portraitPrimary",
            angle: landscape ? 90 : 0,
          },
        },
      )
    end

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
          resize_visual_viewport(height: 165)

          expect(composer).to have_settled_height(165)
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

    it "follows the visible viewport when the ChromeOS keyboard pans a landscape draft",
       mobile: true do
      resize_window(width: 844, height: 390) do
        page.driver.with_browser_page do |browser|
          cdp = browser.context.new_cdp_session(browser)
          cdp.send_message(
            "Network.setUserAgentOverride",
            params: {
              userAgent:
                "Mozilla/5.0 (X11; CrOS x86_64 16093.0.0) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/132.0.0.0 Safari/537.36",
            },
          )
          visit("/new-topic")
          composer.fill_content("A landscape draft")
          resize_visual_viewport(height: 165, offset_top: 120)
          expect(composer).to have_settled_height(165, at_y: 120)

          page.execute_script(<<~JS)
            Object.defineProperty(visualViewport, "offsetTop", { configurable: true, value: 40 });
            visualViewport.dispatchEvent(new Event("scroll"));
          JS
          expect(composer).to have_settled_height(165, at_y: 40)
          try_until_success do
            composer.swipe_down
            expect(composer).not_to be_title_obscured
          end

          resize_visual_viewport(height: 82.5, scale: 2, offset_top: 90)
          expect(composer).to have_settled_height(165, at_y: 40)

          resize_visual_viewport(height: 390)
          expect(composer).to have_settled_height(390, at_y: 0)
        ensure
          cdp&.detach
        end
      end
    end

    it "fits the keyboard at normal scale and preserves the composer height during pinch zoom",
       mobile: true do
      resize_window(width: 568, height: 320) do
        category_page = PageObjects::Pages::Category.new
        category_page.visit(category)
        resize_visual_viewport(height: 160, scale: 2)
        category_page.new_topic_button.click
        expect(composer).to have_settled_height(320)

        composer.fill_content("A landscape draft")
        resize_visual_viewport(height: 120)
        expect(composer).to have_settled_height(120)

        resize_visual_viewport(height: 60, scale: 2)
        expect(composer).to have_settled_height(120)
      end
    end

    it "scrolls to the title in landscape and keeps swipe-to-dismiss in portrait with the keyboard open",
       mobile: true do
      page.driver.with_browser_page do |browser|
        cdp = browser.context.new_cdp_session(browser)
        set_phone_viewport(cdp, width: 320, screen_height: 568)
        visit("/new-topic")
        composer.fill_content("A short draft")

        set_phone_viewport(cdp, width: 320, screen_height: 568, height: 280)
        expect(composer).to have_settled_height(280)
        composer.swipe_down
        expect(composer.composer_input).not_to match_css(":focus")
        composer.focus

        set_phone_viewport(cdp, width: 568, screen_height: 320, height: 120)
        expect(composer).to have_settled_height(120)
        try_until_success { expect(composer).to be_title_obscured }
        try_until_success do
          composer.swipe_down
          expect(composer).not_to be_title_obscured
        end
        expect(composer.composer_input).to match_css(":focus")

        set_phone_viewport(cdp, width: 320, screen_height: 568, height: 280)
        expect(composer).to have_settled_height(280)
        composer.swipe_down
        expect(composer.composer_input).not_to match_css(":focus")
      ensure
        cdp&.send_message("Emulation.clearDeviceMetricsOverride")
        cdp&.detach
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

    it "gives the form template composer field the same width as the other fields" do
      SiteSetting.enable_form_templates = true
      form_template = Fabricate(:form_template, template: <<~YAML)
        - type: input
          id: summary
          attributes:
            label: "Summary"
        - type: composer
          id: description
          attributes:
            label: "Description"
      YAML
      category.update!(form_template_ids: [form_template.id])

      visit("/new-topic?category_id=#{category.id}")

      expect(composer).to have_composer_preview
      expect(composer).to have_full_width_form_template_editor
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

# frozen_string_literal: true

describe "Embed mode" do
  fab!(:topic)
  fab!(:post) { Fabricate(:post, topic: topic) }

  let(:topic_page) { PageObjects::Pages::Topic.new }

  before { SiteSetting.embed_full_app = true }

  it "shows topic content, navigation, and the first-reply prompt with the default badge in embed mode" do
    visit("/t/#{topic.slug}/#{topic.id}?embed_mode=true")

    expect(page).to have_css("body.embed-mode")
    expect(page).to have_css("#topic-title .fancy-title", text: topic.title, visible: :all)
    expect(page).to have_css("#post_1")
    expect(page).to have_css(".topic-navigation")
    expect(page).to have_css(".embed-topic-footer__first-reply")
    expect(page).to have_css(".embed-topic-footer__first-reply .btn-primary")
    expect(page).to have_css(".embed-topic-footer .powered-by-discourse")
  end

  it "shows the regular topic page without the embed mode parameter" do
    visit("/t/#{topic.slug}/#{topic.id}")

    expect(page).to have_no_css("body.embed-mode")
    expect(page).to have_no_css(".embed-topic-footer")
  end

  it "hides suggested topics in embed mode" do
    Fabricate(:post) # create another topic for suggestions
    visit("/t/#{topic.slug}/#{topic.id}?embed_mode=true")

    expect(page).to have_css("body.embed-mode")
    expect(page).to have_no_css(".suggested-topics")
  end

  it "does not show powered by discourse badge when setting is disabled" do
    SiteSetting.enable_powered_by_discourse = false
    visit("/t/#{topic.slug}/#{topic.id}?embed_mode=true")

    expect(page).to have_css(".embed-topic-footer__first-reply")
    expect(page).to have_no_css(".embed-topic-footer .powered-by-discourse")
  end

  context "when logged in" do
    fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }

    before { sign_in(user) }

    context "with a topic that has no replies" do
      fab!(:no_reply_topic, :topic)
      fab!(:no_reply_post) { Fabricate(:post, topic: no_reply_topic) }

      it "shows the docked composer without the standard composer or floating timeline button" do
        visit("/t/#{no_reply_topic.slug}/#{no_reply_topic.id}?embed_mode=true")

        expect(topic_page).to have_docked_composer
        expect(topic_page).to have_no_floating_timeline_button
        expect(page).to have_no_css("#reply-control.open")
      end

      it "does not show the docked composer outside embed mode" do
        visit("/t/#{no_reply_topic.slug}/#{no_reply_topic.id}")

        expect(topic_page).to have_no_docked_composer
      end
    end

    context "with a topic that has replies" do
      fab!(:reply) { Fabricate(:post, topic: topic) }

      it "shows the default badge and focuses the docked composer on Reply instead of showing the first-reply prompt" do
        visit("/t/#{topic.slug}/#{topic.id}?embed_mode=true")

        expect(topic_page).to have_docked_composer
        expect(page).to have_css(".embed-topic-footer .powered-by-discourse")
        expect(page).to have_no_css(".embed-topic-footer__first-reply")

        topic_page.click_embed_reply_button
        expect(page).to have_css(".embed-mode-composer .d-editor-input:focus")
      end

      it "submits a reply through the docked composer" do
        user.user_option.update!(composition_mode: UserOption.composition_mode_types[:markdown])
        visit("/t/#{topic.slug}/#{topic.id}?embed_mode=true")

        expect(topic_page).to have_docked_composer

        find(".embed-mode-composer .d-editor-input").fill_in(with: "Hello from the docked composer")
        find(".embed-mode-composer .docked-composer__submit-btn").click

        expect(page).to have_css(".topic-post", text: "Hello from the docked composer")
      end

      it "edits a post through the docked composer" do
        own_post = Fabricate(:post, topic: topic, user: user, raw: "Original content")
        visit("/t/#{topic.slug}/#{topic.id}?embed_mode=true")

        find("#post_#{own_post.post_number} button.edit").click

        expect(page).to have_css(".embed-mode-composer__editing")
        expect(page).to have_no_css("#reply-control.composer-action-edit")

        find(".embed-mode-composer .d-editor-input").fill_in(with: "Edited content")
        find(".embed-mode-composer .docked-composer__submit-btn").click

        expect(page).to have_no_css(".embed-mode-composer__editing")
        expect(page).to have_css("#post_#{own_post.post_number}", text: "Edited content")
      end

      context "with many replies" do
        fab!(:more_replies) { Fabricate.times(15, :post, topic: topic) }

        it "shows progress and opens the timeline from the floating controls" do
          visit("/t/#{topic.slug}/#{topic.id}?embed_mode=true")
          expect(topic_page).to have_post_number(2)

          expect(topic_page).to have_floating_timeline_button
          expect(topic_page).to have_no_floating_reply_button
          expect(page).to have_css("#topic-progress-wrapper", visible: :visible)
          expect(page).to have_css(".topic-navigation.with-topic-progress", visible: :visible)

          topic_page.click_floating_timeline_button
          expect(page).to have_css(".timeline-fullscreen.show")
        end
      end
    end
  end

  context "when not logged in" do
    fab!(:no_reply_topic, :topic)
    fab!(:no_reply_post) { Fabricate(:post, topic: no_reply_topic) }

    it "shows a login prompt instead of a docked composer" do
      visit("/t/#{no_reply_topic.slug}/#{no_reply_topic.id}?embed_mode=true")

      expect(page).to have_button(I18n.t("js.topic.login_reply"))
      expect(topic_page).to have_no_docked_composer
    end
  end
end

# frozen_string_literal: true

describe "Composer peek" do
  fab!(:theme) { upload_theme(set_theme_as_default: false) }
  fab!(:current_user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:topic, :topic_with_op)

  let(:topic_page) { PageObjects::Pages::Topic.new }
  let(:composer) { PageObjects::Components::Composer.new }

  before do
    theme.set_default!
    sign_in(current_user)
  end

  it "hides toggle on small windows, hides preview when toggled, and persists preference across reload" do
    topic_page.visit_topic(topic)
    topic_page.click_footer_reply
    expect(composer).to be_opened
    expect(composer).to have_composer_preview

    resize_window(width: 600) { expect(page).to have_no_css(".peek-mode-toggle") }

    resize_window(width: 1380) do
      find(".peek-mode-toggle").click
      expect(page).to have_css("body.peek-mode-active")
      expect(composer).to have_no_composer_preview

      topic_page.visit_topic(topic)
      topic_page.click_footer_reply
      expect(composer).to be_opened
      expect(page).to have_css("body.peek-mode-active")

      find(".peek-mode-toggle").click
      expect(page).to have_no_css("body.peek-mode-active")
    end
  end
end

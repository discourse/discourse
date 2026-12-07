# frozen_string_literal: true

describe "Reviewables" do
  fab!(:current_user, :admin)
  fab!(:channel_1, :chat_channel)
  fab!(:message_1) { Fabricate(:chat_message, chat_channel: channel_1) }

  before do
    chat_system_bootstrap(current_user)
    channel_1.add(current_user)
    sign_in(current_user)

    Chat::ReviewQueue.new.flag_message(
      message_1,
      current_user.guardian,
      ReviewableScore.types[:spam],
    )
  end

  context "when visiting reviews for messages " do
    it "lists the correct message" do
      # Wait for the review content, not for fonts and other assets to finish loading.
      page.driver.with_playwright_page do |browser_page|
        url = URI.join(browser_page.url, "/review?type=Chat%3A%3AReviewableMessage").to_s
        browser_page.goto(url, waitUntil: "commit")
      end

      expect(page).to have_css(".review-item__post-content", text: message_1.message)
    end
  end

  context "when the message is hard deleted" do
    before { message_1.destroy! }

    it "renders the deleted item with an option to ignore the flag" do
      visit("/review?type=Chat%3A%3AReviewableMessage")

      expect(page).to have_selector(".review-item__post-content")
      expect(page).to have_text(I18n.t("chat.reviewables.actions.ignore.title"))
    end
  end
end

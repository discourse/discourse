# frozen_string_literal: true

describe "Users directory" do
  fab!(:user)

  let(:column_headers) do
    %w[
      username
      likes_received
      likes_given
      topic_count_long
      post_count_long
      topics_entered_long
      posts_read_long
      days_visited_long
    ].map { |key| I18n.t("js.directory.#{key}") }
  end

  describe "shows a table of users" do
    it "renders successfully for a logged-in user" do
      DirectoryItem.refresh!
      sign_in(user)

      visit("/u")

      expect(page).to have_css(".users-directory")
      expect(page).not_to have_css(".spinner")
      header_texts =
        page
          .all(".directory-table__column-header .header-contents")
          .map { |element| element.text.strip }

      expect(header_texts).to eq(column_headers)
    end

    it "renders successfully for an anonymous user" do
      DirectoryItem.refresh!
      visit("/u")

      expect(page).to have_css(".users-directory")
      expect(page).not_to have_css(".spinner")
      header_texts =
        page
          .all(".directory-table__column-header .header-contents")
          .map { |element| element.text.strip }

      expect(header_texts).to eq(column_headers)
    end
  end
end

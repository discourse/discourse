# frozen_string_literal: true

RSpec.describe "Sidebar New Topic Button" do
  with_select_controls(false)

  fab!(:theme) { upload_theme(set_theme_as_default: false) }
  fab!(:group)
  fab!(:user) { Fabricate(:user, trust_level: 3, groups: [group]) }
  fab!(:category)
  fab!(:private_category) do
    c = Fabricate(:category_with_definition)
    c.set_permissions(group => :readonly)
    c.save
    c
  end

  before { theme.set_default! }

  context "for signed in users" do
    before { sign_in(user) }

    it "renders the new topic button, handles categories and drafts, and opens composer with tag pre-filled" do
      tag = Fabricate(:tag)
      Fabricate(:topic, tags: [tag])

      visit("/latest")
      expect(page).to have_css(".sidebar-new-topic-button__wrapper")
      expect(page).to have_css(".sidebar-new-topic-button:not(.disabled)")

      visit("/c/#{private_category.slug}/#{private_category.id}")
      expect(page).to have_no_css(".sidebar-new-topic-button[disabled]")

      visit("/c/#{category.slug}/#{category.id}")
      expect(page).to have_no_css(".sidebar-new-topic-button[disabled]")

      visit("/")
      find(".sidebar-new-topic-button").click
      expect(page).to have_css("#reply-title")

      visit("/tag/#{tag.slug}/#{tag.id}")
      find(".sidebar-new-topic-button").click
      expect(page).to have_css("#reply-title")

      tag_chooser = PageObjects::Components::SelectKit.new(".mini-tag-chooser")
      expect(tag_chooser).to have_selected_name(tag.name)

      Draft.create!(user: user, draft_key: "topic_1", data: {})
      visit("/")
      expect(page).to have_css(".sidebar-new-topic-button__wrapper .topic-drafts-menu-trigger")
    end
  end

  context "when another panel has taken over the sidebar" do
    fab!(:admin)

    before { sign_in(admin) }

    it "hides the button in the admin sidebar and brings it back on the way out" do
      visit("/admin")
      expect(page).to have_no_css(".sidebar-new-topic-button__wrapper")

      visit("/latest")
      expect(page).to have_css(".sidebar-new-topic-button__wrapper")
    end
  end

  context "for anon" do
    it "does not render the sidebar button for anons" do
      visit("/latest")
      expect(page).not_to have_css(".sidebar-new-topic-button__wrapper")
      expect(page).not_to have_css(".sidebar-new-topic-button:not(.disabled)")
    end
  end
end

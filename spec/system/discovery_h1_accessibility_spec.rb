# frozen_string_literal: true

describe "Discovery heading accessibility" do
  let(:discovery) { PageObjects::Pages::Discovery.new }

  fab!(:category) { Fabricate(:category, name: "General") }
  fab!(:tag) { Fabricate(:tag, name: "help") }

  fab!(:topic_in_category) { Fabricate(:topic, category: category) }
  fab!(:topic_with_tag) { Fabricate(:topic, tags: [tag]) }
  fab!(:topic_in_category_tagged) { Fabricate(:topic, category: category, tags: [tag]) }

  it "shows correct heading for category view" do
    visit "/c/#{category.slug}/#{category.id}"
    expect(page).to have_selector(
      "h1",
      text: I18n.t("js.discovery.headings.category.latest", category: category.name),
    )
  end

  it "shows correct heading for tagged view" do
    visit "/tags/#{tag.name}"
    expect(page).to have_selector(
      "h1",
      text: I18n.t("js.discovery.headings.single_tag.latest", tag: tag.name),
    )
  end

  it "shows correct heading for category + tag view" do
    visit "/tags/c/#{category.slug}/#{category.id}/#{tag.name}"
    expect(page).to have_selector(
      "h1",
      text:
        I18n.t("js.discovery.headings.category_tag.latest", category: category.name, tag: tag.name),
    )
  end

  it "shows correct heading for no tags view" do
    visit "/tag/none"
    expect(page).to have_selector("h1", text: I18n.t("js.discovery.headings.no_tags.all.latest"))
  end

  it "shows default heading for latest topics" do
    visit "/latest"
    expect(page).to have_selector("h1", text: I18n.t("js.discovery.headings.all.latest"))
  end

  it "shows heading for all categories view" do
    visit "/categories"
    expect(page).to have_selector("h1", text: I18n.t("js.discovery.headings.categories"))
  end

  it "shows heading for bookmarked topics" do
    sign_in(Fabricate(:user))

    visit "/bookmarks"
    expect(page).to have_selector("h1", text: I18n.t("js.discovery.headings.all.bookmarks"))
  end

  it "shows heading for posted topics" do
    sign_in(Fabricate(:user))

    visit "/posted"
    expect(page).to have_selector("h1", text: I18n.t("js.discovery.headings.all.posted"))
  end
end

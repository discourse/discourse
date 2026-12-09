# frozen_string_literal: true

describe "Filtering topics" do
  fab!(:user)
  let(:topic_list) { PageObjects::Components::TopicList.new }
  let(:topic_query_filter) { PageObjects::Components::TopicQueryFilter.new }
  let(:sidebar) { PageObjects::Components::NavigationMenu::Sidebar.new }

  it "updates the input field when the query string is changed" do
    sidebar_section = Fabricate(:sidebar_section, user: user)

    Fabricate(
      :sidebar_section_link,
      sidebar_section: sidebar_section,
      linkable: Fabricate(:sidebar_url, name: "filter tags", value: "/filter?q=tag%3Atag1"),
    )

    Fabricate(
      :sidebar_section_link,
      sidebar_section: sidebar_section,
      linkable:
        Fabricate(:sidebar_url, name: "filter categories", value: "/filter?q=category%3Acategory1"),
    )

    sign_in(user)

    visit("/latest")

    sidebar.click_section_link("filter tags")

    expect(topic_query_filter).to have_input_text("tag:tag1")

    sidebar.click_section_link("filter categories")

    expect(topic_query_filter).to have_input_text("category:category1")
  end

  describe "when filtering by status" do
    fab!(:topic) do
      topic = Fabricate(:topic, bumped_at: 1.day.ago)
      Fabricate(:post, topic: topic)
      topic
    end
    fab!(:closed_topic) do
      topic = Fabricate(:topic, closed: true)
      Fabricate(:post, topic: topic)
      topic
    end

    it "displays matching topics for a status query-string filter" do
      SiteSetting.enable_topic_filter_builder = true
      sign_in(user)

      visit("/filter")

      expect(topic_list).to have_topic(topic)
      expect(topic_list).to have_topic(closed_topic)

      topic_list.visit_topic(closed_topic)
      expect(page).to have_current_path(closed_topic.url)

      send_keys("gj")

      expect(page).to have_current_path(topic.url)

      visit("/filter")
      topic_query_filter.switch_to_text
      topic_query_filter.fill_in("status:open")

      expect(topic_list).to have_topic(topic)
      expect(topic_list).to have_no_topic(closed_topic)

      topic_query_filter.fill_in("status:closed", submit: false)
      topic_query_filter.switch_to_builder

      expect(topic_list).to have_no_topic(topic)
      expect(topic_list).to have_topic(closed_topic)
      expect(page).to have_current_path("/filter?q=status%3Aclosed")
      expect(topic_query_filter).to have_token("status", text: "closed")

      topic_query_filter.remove_token("status")

      expect(topic_list).to have_topic(topic)
      expect(topic_list).to have_topic(closed_topic)
      expect(page).to have_current_path("/filter")
    end
  end

  it "combines categories in one chip and returns topics from either category" do
    SiteSetting.enable_topic_filter_builder = true
    SiteSetting.slug_generation_method = "encoded"
    bugs = Fabricate(:category, name: "Bugs")
    parent = Fabricate(:category, name: "日本語")
    ideas = Fabricate(:category, name: "Feature Requests", parent_category: parent)
    bug = Fabricate(:topic, category: bugs)
    idea = Fabricate(:topic, category: ideas)
    other = Fabricate(:topic)

    sign_in(user)
    visit("/filter")
    topic_query_filter.add_filter("category", bugs.name)
    topic_query_filter.add_filter("category", ideas.name)

    query = "category:bugs,日本語:feature-requests"
    expect(topic_query_filter).to have_query(query)
    expect(topic_list).to have_topic(bug)
    expect(topic_list).to have_topic(idea)
    expect(topic_list).to have_no_topic(other)
    topic_query_filter.switch_to_text
    expect(topic_query_filter).to have_input_text(query)
  end

  describe "when filtering by tags" do
    fab!(:tag) { Fabricate(:tag, name: "tag1") }
    fab!(:tag2) { Fabricate(:tag, name: "tag2") }
    fab!(:topic_with_tag) { Fabricate(:topic, tags: [tag]) }
    fab!(:topic_with_tag2) { Fabricate(:topic, tags: [tag2]) }
    fab!(:topic_with_tag_and_tag2) { Fabricate(:topic, tags: [tag, tag2]) }

    it "lets guests select the untagged filter" do
      SiteSetting.enable_topic_filter_builder = true
      untagged = Fabricate(:topic)
      visit("/filter")

      topic_query_filter.choose_filter("in:untagged")

      expect(topic_query_filter).to have_query("in:untagged")
      expect(topic_list).to have_topic(untagged)
      expect(topic_list).to have_no_topic(topic_with_tag)
    end

    it "combines tags and switches between matching all and any" do
      SiteSetting.enable_topic_filter_builder = true
      sign_in(user)
      visit("/filter")

      topic_query_filter.add_filter("tag", tag.name)
      topic_query_filter.add_filter("tag", tag2.name)

      expect(topic_query_filter).to have_query("tag:#{tag.name}+#{tag2.name}")
      expect(topic_list).to have_topic(topic_with_tag_and_tag2)
      expect(topic_list).to have_no_topic(topic_with_tag)
      expect(topic_list).to have_no_topic(topic_with_tag2)

      topic_query_filter.edit_filter("tag", "#{tag.name}, #{tag2.name}")

      expect(topic_query_filter).to have_query("tag:#{tag.name},#{tag2.name}")
      expect(topic_list).to have_topics(count: 3)
    end

    it "excludes tagged topics from the filter button" do
      SiteSetting.enable_topic_filter_builder = true
      sign_in(user)
      visit("/filter")

      topic_query_filter.add_filter("tag", tag2.name, exclude: true)

      expect(topic_query_filter).to have_query("-tag:#{tag2.name}")
      expect(topic_list).to have_topic(topic_with_tag)
      expect(topic_list).to have_no_topic(topic_with_tag2)
      expect(topic_list).to have_no_topic(topic_with_tag_and_tag2)
    end

    it "displays matching topics for a tag query-string filter" do
      sign_in(user)

      visit("/filter")

      expect(topic_list).to have_topics(count: 3)
      expect(topic_list).to have_topic(topic_with_tag)
      expect(topic_list).to have_topic(topic_with_tag2)
      expect(topic_list).to have_topic(topic_with_tag_and_tag2)

      topic_query_filter.fill_in("tag:tag1")

      expect(topic_list).to have_topics(count: 2)
      expect(topic_list).to have_topic(topic_with_tag)
      expect(topic_list).to have_topic(topic_with_tag_and_tag2)
      expect(topic_list).to have_no_topic(topic_with_tag2)

      topic_query_filter.fill_in("tag:tag1+tag2")

      expect(topic_list).to have_topics(count: 1)
      expect(topic_list).to have_no_topic(topic_with_tag)
      expect(topic_list).to have_no_topic(topic_with_tag2)
      expect(topic_list).to have_topic(topic_with_tag_and_tag2)
    end
  end

  describe "when filtering by tag groups with special characters" do
    fab!(:tag) { Fabricate(:tag, name: "special-tag") }
    fab!(:tag_group) { Fabricate(:tag_group, name: "Cat & Dogs", tag_names: [tag.name]) }
    fab!(:topic_with_tag) { Fabricate(:topic, tags: [tag]) }
    fab!(:topic_without_tag, :topic)

    it "filters by tag group name with spaces using quoted syntax" do
      sign_in(user)
      visit("/filter")

      expect(topic_list).to have_topic(topic_with_tag)
      expect(topic_list).to have_topic(topic_without_tag)

      topic_query_filter.fill_in('tag_group:"Cat & Dogs"')

      expect(topic_list).to have_topic(topic_with_tag)
      expect(topic_list).to have_no_topic(topic_without_tag)
    end
  end

  describe "bulk topic selection" do
    fab!(:user, :moderator)

    it "shows the buttons and checkboxes" do
      topics = Fabricate.times(2, :topic)
      sign_in(user)
      visit("/filter")

      find("button.bulk-select").click
      expect(topic_list).to have_topic_checkbox(topics.first)
      expect(page).to have_no_css("button.bulk-select-topics-dropdown-trigger")

      topic_list.click_topic_checkbox(topics.first)
      expect(page).to have_css("button.bulk-select-topics-dropdown-trigger")
    end

    context "when on mobile", mobile: true do
      it "shows the buttons and checkboxes" do
        topics = Fabricate.times(2, :topic)
        sign_in(user)
        visit("/filter")

        find("button.bulk-select").click
        expect(topic_list).to have_topic_checkbox(topics.first)
        expect(page).to have_no_css("button.bulk-select-topics-dropdown-trigger")

        topic_list.click_topic_checkbox(topics.first)
        expect(page).to have_css("button.bulk-select-topics-dropdown-trigger")
      end
    end
  end
end

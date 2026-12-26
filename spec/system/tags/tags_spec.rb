# frozen_string_literal: true

describe "Tags" do
  with_select_controls(false)

  fab!(:user_tl1) { Fabricate(:user, trust_level: TrustLevel[1]) }
  fab!(:user_tl2) { Fabricate(:user, trust_level: TrustLevel[2]) }

  fab!(:admin)

  fab!(:tag_one) { Fabricate(:tag, name: "tag-one") }
  fab!(:tag_two) { Fabricate(:tag, name: "tag-two") }
  fab!(:tag_three) { Fabricate(:tag, name: "tag-three") }

  fab!(:category)

  before do
    SiteSetting.tagging_enabled = true
    SiteSetting.tag_topic_allowed_groups = Group::AUTO_GROUPS[:trust_level_1]
    SiteSetting.personal_message_enabled_groups = Group::AUTO_GROUPS[:trust_level_1]
    SiteSetting.pm_tags_allowed_for_groups = Group::AUTO_GROUPS[:trust_level_2]
    SiteSetting.create_tag_allowed_groups = Group::AUTO_GROUPS[:trust_level_3]
  end

  describe "topic lists" do
    fab!(:topic_with_one_tag) do
      Fabricate(:topic, tags: [tag_one]).tap { |t| Fabricate(:post, topic: t) }
    end
    fab!(:topic_with_two_tags) do
      Fabricate(:topic, tags: [tag_one, tag_two]).tap { |t| Fabricate(:post, topic: t) }
    end
    fab!(:topic_with_no_tags) { Fabricate(:topic).tap { |t| Fabricate(:post, topic: t) } }
    fab!(:topic_in_category_with_tag) do
      Fabricate(:topic, category: category, tags: [tag_three]).tap do |t|
        Fabricate(:post, topic: t)
      end
    end
    fab!(:pm_with_tag) do
      Fabricate(
        :private_message_topic,
        tags: [tag_one],
        user: admin,
        topic_allowed_users: [
          Fabricate.build(:topic_allowed_user, user: user_tl1),
          Fabricate.build(:topic_allowed_user, user: user_tl2),
        ],
      ).tap { |t| Fabricate(:post, topic: t, user: admin) }
    end

    let(:discovery) { PageObjects::Pages::Discovery.new }
    let(:category_page) { PageObjects::Pages::Category.new }
    let(:tag_page) { PageObjects::Pages::Tag.new }
    let(:topic_list) { PageObjects::Components::TopicList.new }
    let(:user_private_messages_page) { PageObjects::Pages::UserPrivateMessages.new }
    let(:sidebar) { PageObjects::Components::NavigationMenu::Sidebar.new }

    it "uses correct tag slug in URL when selecting a searched tag from tag drop" do
      rare_tag = Fabricate(:tag, name: "rare-tag")
      popular_tag = Fabricate(:tag, name: "popular-tag")
      category_for_tags = Fabricate(:category)

      2.times do
        Fabricate(:topic, category: category_for_tags, tags: [popular_tag]).tap do |t|
          Fabricate(:post, topic: t)
        end
      end
      Fabricate(:topic, category: category_for_tags, tags: [rare_tag]).tap do |t|
        Fabricate(:post, topic: t)
      end
      CategoryTagStat.update_topic_counts

      SiteSetting.max_tags_in_filter_list = 1

      sign_in(user_tl1)
      category_page.visit(category_for_tags)

      discovery.tag_drop.expand
      discovery.tag_drop.search(rare_tag.name)
      discovery.tag_drop.select_row_by_name(rare_tag.name)

      expect(page).to have_current_path(
        "/tags/c/#{category_for_tags.slug}/#{category_for_tags.id}/#{rare_tag.slug}/#{rare_tag.id}",
      )
    end

    it "displays tags on topics in topic lists" do
      sign_in(user_tl1)

      visit "/latest"

      ## Topics with tags

      # /latest
      expect(discovery.topic_list).to have_topic_tag(topic_with_one_tag, "tag-one")
      expect(discovery.topic_list).to have_topic_tags(topic_with_two_tags, tags: [tag_one, tag_two])
      expect(discovery.topic_list).to have_no_topic_tags(topic_with_no_tags)
      expect(discovery.tag_drop).to have_selected_name(I18n.t("js.tagging.selector_tags")) # unselected

      # /latest -> /tag/tag-one/id (by clicking tag on topic)
      discovery.topic_list.click_topic_tag(topic_with_one_tag, "tag-one")
      expect(page).to have_current_path("/tag/#{tag_one.slug}/#{tag_one.id}")
      expect(discovery.topic_list).to have_topic(topic_with_one_tag)

      # /tag/tag-one topic list filters correctly
      expect(discovery.topic_list).to have_topic(topic_with_one_tag)
      expect(discovery.topic_list).to have_topic(topic_with_two_tags)
      expect(discovery.topic_list).to have_no_topic(topic_with_no_tags)
      expect(discovery.topic_list).to have_topic_tag(topic_with_one_tag, "tag-one")

      # -> /tag/tag-one/id to /tag/tag-two/id
      discovery.topic_list.click_topic_tag(topic_with_two_tags, "tag-two")
      expect(page).to have_current_path("/tag/#{tag_two.slug}/#{tag_two.id}")
      expect(discovery.topic_list).to have_topic(topic_with_two_tags)
      expect(discovery.topic_list).to have_no_topic(topic_with_one_tag)

      discovery.tag_drop.select_row_by_value("all-tags")
      expect(page).to have_current_path("/")
      expect(discovery.topic_list).to have_topic(topic_with_no_tags)

      discovery.category_drop.select_row_by_value(category.id)
      expect(page).to have_current_path("/c/#{category.slug}/#{category.id}")
      expect(discovery.category_drop).to have_selected_name(category.name)
      expect(discovery.topic_list).to have_topics(count: 1)
      expect(discovery.topic_list).to have_topic_tag(topic_in_category_with_tag, "tag-three")

      discovery.tag_drop.select_row_by_name("tag-three")
      expect(page).to have_current_path(
        "/tags/c/#{category.slug}/#{category.id}/#{tag_three.slug}/#{tag_three.id}",
      )
      expect(discovery.tag_drop).to have_selected_name("tag-three")
      expect(discovery.topic_list).to have_topic(topic_in_category_with_tag)

      ## PMs with tags

      # topic list has topic with non-visible tags (user not allowed)
      user_private_messages_page.visit(user_tl1)
      expect(topic_list).to have_topic(pm_with_tag)
      expect(topic_list).to have_no_topic_tag(pm_with_tag, "tag-one")

      # topic list has topic with tags
      sign_in(user_tl2)
      user_private_messages_page.visit(user_tl2)
      expect(topic_list).to have_topic(pm_with_tag)
      expect(topic_list).to have_topic_tag(pm_with_tag, "tag-one")

      # user messages navigate to tag page from user messages
      topic_list.click_topic_tag(pm_with_tag, "tag-one")
      expect(page).to have_current_path("/u/#{user_tl2.username}/messages/tags/tag-one")

      ## Sidebar
      expect(sidebar).to have_tag_section_links([tag_one, tag_three, tag_two])
      sidebar.click_section_link(tag_one.name)
      expect(page).to have_current_path("/tag/#{tag_one.slug}/#{tag_one.id}")
      expect(discovery.topic_list).to have_topic(topic_with_one_tag)
    end

    it "highlights the selected tag in the tag-drop dropdown" do
      ditto = Fabricate(:tag, name: "ditto")
      bulbasaur = Fabricate(:tag, name: "bulbasaur")
      sprigatito = Fabricate(:tag, name: "sprigatito")
      tag_category = Fabricate(:category)

      [ditto, bulbasaur, sprigatito].each do |tag|
        Fabricate(:topic, category: tag_category, tags: [tag]).tap do |t|
          Fabricate(:post, topic: t)
        end
      end
      CategoryTagStat.update_topic_counts

      sign_in(user_tl1)

      # visit tag page, tag-drop should highlight the active tag
      tag_page.visit_tag(ditto)
      discovery.tag_drop.expand
      expect(discovery.tag_drop).to have_selected_row_name("ditto")

      # search for the active tag, result should still be highlighted
      discovery.tag_drop.search(ditto.name)
      expect(discovery.tag_drop).to have_selected_row_name("ditto")

      # search for a different tag, no row should be highlighted
      discovery.tag_drop.search(bulbasaur.name)
      expect(discovery.tag_drop).to have_no_selected_row

      # select a different tag, navigate, verify new selection
      discovery.tag_drop.select_row_by_name("bulbasaur")
      expect(page).to have_current_path("/tag/#{bulbasaur.slug}/#{bulbasaur.id}")

      discovery.tag_drop.expand
      expect(discovery.tag_drop).to have_selected_row_name("bulbasaur")

      # "remove filter" navigates back with no selected tag
      discovery.tag_drop.select_row_by_value("all-tags")
      expect(page).to have_current_path("/")

      discovery.tag_drop.expand
      expect(discovery.tag_drop).to have_no_selected_row

      # "no tags" filter shows untagged topics
      discovery.tag_drop.select_row_by_value("no-tags")
      expect(page).to have_current_path("/tag/none")

      discovery.tag_drop.expand
      expect(discovery.tag_drop).to have_no_selected_row
    end

    it "filters to untagged topics when selecting 'no tags' from tag drop" do
      sign_in(user_tl1)
      visit "/latest"

      discovery.tag_drop.expand
      discovery.tag_drop.select_row_by_value("no-tags")

      expect(page).to have_current_path("/tag/none")
      expect(discovery.topic_list).to have_topic(topic_with_no_tags)
      expect(discovery.topic_list).to have_no_topic(topic_with_one_tag)
      expect(discovery.topic_list).to have_no_topic(topic_with_two_tags)
    end
  end

  context "with the new select controls" do
    with_select_controls(true)

    let(:discovery) { PageObjects::Pages::Discovery.new }
    let(:category_page) { PageObjects::Pages::Category.new }
    let(:tag_page) { PageObjects::Pages::Tag.new }

    describe "topic lists" do
      fab!(:topic_with_one_tag) do
        Fabricate(:topic, tags: [tag_one]).tap { |t| Fabricate(:post, topic: t) }
      end
      fab!(:topic_with_no_tags) { Fabricate(:topic).tap { |t| Fabricate(:post, topic: t) } }

      it "uses the tag slug when picking a searched tag from the new select controls tag drop" do
        rare_tag = Fabricate(:tag, name: "rare-tag")
        popular_tag = Fabricate(:tag, name: "popular-tag")
        category_for_tags = Fabricate(:category)

        2.times do
          Fabricate(:topic, category: category_for_tags, tags: [popular_tag]).tap do |t|
            Fabricate(:post, topic: t)
          end
        end
        Fabricate(:topic, category: category_for_tags, tags: [rare_tag]).tap do |t|
          Fabricate(:post, topic: t)
        end
        CategoryTagStat.update_topic_counts

        SiteSetting.max_tags_in_filter_list = 1

        sign_in(user_tl1)
        category_page.visit(category_for_tags)

        discovery.tag_drop.search(rare_tag.name)
        discovery.tag_drop.select_by_name(rare_tag.name)

        expect(page).to have_current_path(
          "/tags/c/#{category_for_tags.slug}/#{category_for_tags.id}/#{rare_tag.slug}/#{rare_tag.id}",
        )
      end

      it "filters untagged topics with the new select controls tag drop" do
        sign_in(user_tl1)

        visit "/latest"
        expect(discovery.topic_list).to have_topic(topic_with_one_tag)
        expect(discovery.tag_drop).to have_value("")

        discovery.tag_drop.select("no-tags")
        expect(page).to have_current_path("/tag/none")
        expect(discovery.topic_list).to have_topic(topic_with_no_tags)
        expect(discovery.topic_list).to have_no_topic(topic_with_one_tag)
      end

      it "highlights the selected tag in the new select controls tag drop" do
        ditto = Fabricate(:tag, name: "ditto")
        bulbasaur = Fabricate(:tag, name: "bulbasaur")
        sprigatito = Fabricate(:tag, name: "sprigatito")
        tag_category = Fabricate(:category)

        [ditto, bulbasaur, sprigatito].each do |tag|
          Fabricate(:topic, category: tag_category, tags: [tag]).tap do |t|
            Fabricate(:post, topic: t)
          end
        end
        CategoryTagStat.update_topic_counts

        sign_in(user_tl1)

        tag_page.visit_tag(ditto)
        discovery.tag_drop.open
        expect(discovery.tag_drop).to have_selected_option_name("ditto")

        discovery.tag_drop.search(ditto.name)
        expect(discovery.tag_drop).to have_selected_option_name("ditto")

        discovery.tag_drop.search(bulbasaur.name)
        expect(discovery.tag_drop).to have_option_name("bulbasaur")
        expect(discovery.tag_drop).to have_no_selected_option

        discovery.tag_drop.select_by_name("bulbasaur")
        expect(page).to have_current_path("/tag/#{bulbasaur.slug}/#{bulbasaur.id}")
        discovery.tag_drop.open
        expect(discovery.tag_drop).to have_selected_option_name("bulbasaur")

        discovery.tag_drop.select("all-tags")
        expect(page).to have_current_path("/")
        discovery.tag_drop.open
        expect(discovery.tag_drop).to have_option("no-tags")
        expect(discovery.tag_drop).to have_no_selected_option
        discovery.tag_drop.close

        discovery.tag_drop.select("no-tags")
        expect(page).to have_current_path("/tag/none")
        discovery.tag_drop.open
        expect(discovery.tag_drop).to have_option("all-tags")
        expect(discovery.tag_drop).to have_selected_option_name("No tags")
      end
    end
  end

  describe "tag names with periods" do
    let(:discovery) { PageObjects::Pages::Discovery.new }
    let(:topic_page) { PageObjects::Pages::Topic.new }

    fab!(:node_tag) { Fabricate(:tag, name: "node.js") }
    fab!(:node_topic) do
      Fabricate(:topic, title: "Tagged with node.js example", tags: [node_tag]).tap do |t|
        Fabricate(:post, topic: t)
      end
    end

    before { SearchIndexer.enable }
    after { SearchIndexer.disable }

    it "renders the period verbatim through list, topic, tag page, and search" do
      SearchIndexer.update_tags_index(node_tag.id, node_tag.name)

      sign_in(user_tl1)

      visit "/latest"
      expect(discovery.topic_list).to have_topic_tag(node_topic, "node.js")

      discovery.topic_list.click_topic_title(node_topic)
      expect(topic_page).to have_topic_title("Tagged with node.js example")
      expect(topic_page.topic_tags).to include("node.js")

      find(".title-wrapper .discourse-tag", text: "node.js").click

      expect(page).to have_current_path("/tag/#{node_tag.slug}/#{node_tag.id}")
      expect(discovery.topic_list).to have_topic(node_topic)

      visit "/search?q=node&search_type=categories_tags"

      expect(page).to have_selector(
        ".fps-tag-item a[href=\"/tag/#{node_tag.slug}/#{node_tag.id}\"]",
        text: "node.js",
      )

      find(".fps-tag-item a", text: "node.js").click

      expect(page).to have_current_path("/tag/#{node_tag.slug}/#{node_tag.id}")
    end
  end
end

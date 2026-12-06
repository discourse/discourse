# frozen_string_literal: true

describe "Tags" do
  with_select_controls(false)

  fab!(:user_tl1) { Fabricate(:user, trust_level: TrustLevel[1]) }
  fab!(:user_tl2) { Fabricate(:user, trust_level: TrustLevel[2]) }
  fab!(:user_tl3) { Fabricate(:user, trust_level: TrustLevel[3]) }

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

  describe "create/edit topics and PMs with tags" do
    let(:topic_page) { PageObjects::Pages::Topic.new }
    let(:composer) { PageObjects::Components::Composer.new }
    let(:mini_tag_chooser) { PageObjects::Components::SelectKit.new(".mini-tag-chooser") }

    it "creates and edits topic / PM tags" do
      sign_in(user_tl1)

      ## Topic ----

      # topic - creation with two tags
      visit "/new-topic"
      expect(composer).to be_opened

      composer.fill_title("Topic with tags test")
      composer.fill_content("This is a test topic with tags")

      mini_tag_chooser.expand
      mini_tag_chooser.search("tag-one")
      mini_tag_chooser.select_row_by_name("tag-one")
      mini_tag_chooser.search("tag-two")
      mini_tag_chooser.select_row_by_name("tag-two")
      mini_tag_chooser.collapse

      composer.submit

      # topic - tags shown in topic view
      expect(topic_page).to have_topic_title("Topic with tags test")
      expect(topic_page.topic_tags).to include("tag-one", "tag-two")

      # topic - add one and remove one tag
      topic_page.click_topic_edit_title
      expect(topic_page).to have_topic_title_editor

      mini_tag_chooser.expand
      mini_tag_chooser.unselect_by_name("tag-two")
      mini_tag_chooser.select_row_by_name("tag-three")
      topic_page.click_topic_title_submit_edit

      expect(topic_page.topic_tags).to include("tag-one", "tag-three")
      expect(topic_page.topic_tags).not_to include("tag-two")

      # topic - tag creation fails for TL1 user
      topic_page.click_topic_edit_title
      expect(topic_page).to have_topic_title_editor

      mini_tag_chooser.expand
      mini_tag_chooser.search("tag-four")
      expect(mini_tag_chooser).to have_no_option_name("tag-four")
      mini_tag_chooser.collapse_with_escape

      # topic - tag creation for TL3 user
      topic_url = page.current_url
      sign_in(user_tl3)
      visit(topic_url)

      topic_page.click_topic_edit_title
      expect(topic_page).to have_topic_title_editor

      mini_tag_chooser.expand
      mini_tag_chooser.search("tag-four")
      mini_tag_chooser.select_row_by_name("tag-four")
      mini_tag_chooser.collapse_with_escape

      topic_page.click_topic_title_submit_edit

      expect(topic_page.topic_tags).to include("tag-four")

      ## PM ----

      # PM - creation with tags fails for TL1 user
      sign_in(user_tl1)

      visit "/new-message"
      expect(composer).to be_opened
      expect(mini_tag_chooser).to be_hidden

      # PM - creation with tags for TL2 user
      sign_in(user_tl2)

      visit "/new-message"
      expect(composer).to be_opened

      composer.fill_title("PM with tags test")
      composer.fill_content("This is a test PM with tags")
      composer.select_pm_user(user_tl1.username)
      composer.select_pm_user(user_tl3.username)
      mini_tag_chooser.expand
      mini_tag_chooser.search("tag-one")
      mini_tag_chooser.select_row_by_name("tag-one")
      mini_tag_chooser.search("tag-two")
      mini_tag_chooser.select_row_by_name("tag-two")
      mini_tag_chooser.collapse_with_escape

      composer.submit

      # PM - tags shown in topic_view
      expect(page).to have_css("#topic-title")
      expect(topic_page.topic_tags).to include("tag-one", "tag-two")

      # PM - remove one and add one tag
      topic_page.click_topic_edit_title
      expect(topic_page).to have_topic_title_editor

      mini_tag_chooser.expand
      mini_tag_chooser.unselect_by_name("tag-two")
      mini_tag_chooser.select_row_by_name("tag-three")
      mini_tag_chooser.collapse_with_escape

      topic_page.click_topic_title_submit_edit

      # PM - tag updated in topic view
      expect(topic_page.topic_tags).to include("tag-one", "tag-three")
      expect(topic_page.topic_tags).not_to include("tag-two")
    end

    it "saves draft correctly when editing topic with tags" do
      topic = Fabricate(:topic, user: admin, tags: [tag_one, tag_two])
      Fabricate(:post, topic: topic, user: admin)

      sign_in(admin)
      visit topic.url

      find("#post_1 .post-controls .edit").click
      expect(composer).to be_opened

      # wait for composer to load topic data including tags
      # this ensures originalTags is set from topic.tags
      expect(page).to have_css(".mini-tag-chooser", text: "tag-one")

      page.execute_script("globalThis.__discourseSystemTestFastDraftAutosave = true")
      composer.fill_content("Updated content for draft test")

      draft = nil
      try_until_success(reason: "saving a draft") do
        draft = Draft.find_by(user: admin)
        expect(draft).to be_present
      end

      # check that original_tags is in the draft data as tag objects
      draft_data = JSON.parse(draft.data)
      original_tag_ids = draft_data["original_tags"].map { |t| t["id"] }
      expect(original_tag_ids).to contain_exactly(tag_one.id, tag_two.id)
    end

    it "shows child tags when parent tag is selected in topic title editor and composer" do
      parent_tag = Fabricate(:tag, name: "cap")
      child_tag_approved = Fabricate(:tag, name: "cap-approved")
      child_tag_closed = Fabricate(:tag, name: "cap-closed")
      child_tag_open = Fabricate(:tag, name: "cap-open")

      tag_group =
        Fabricate(
          :tag_group,
          name: "Corrective Action Plans",
          parent_tag: parent_tag,
          one_per_topic: true,
          tags: [child_tag_approved, child_tag_closed, child_tag_open],
        )

      topic = Fabricate(:topic, user: admin, tags: [parent_tag])
      Fabricate(:post, topic: topic, user: admin)

      sign_in(admin)
      visit topic.url

      topic_page.click_topic_edit_title
      expect(topic_page).to have_topic_title_editor

      mini_tag_chooser.expand
      mini_tag_chooser.search("cap-")

      expect(mini_tag_chooser).to have_option_name("cap-approved")
      expect(mini_tag_chooser).to have_option_name("cap-closed")
      expect(mini_tag_chooser).to have_option_name("cap-open")

      mini_tag_chooser.collapse_with_escape
      topic_page.click_topic_title_cancel_edit

      find("#post_1 .post-controls .edit").click
      expect(composer).to be_opened

      expect(page).to have_css(".mini-tag-chooser", text: "cap")

      composer_tag_chooser =
        PageObjects::Components::SelectKit.new(".composer-fields .mini-tag-chooser")
      composer_tag_chooser.expand
      composer_tag_chooser.search("cap-")

      expect(composer_tag_chooser).to have_option_name("cap-approved")
      expect(composer_tag_chooser).to have_option_name("cap-closed")
      expect(composer_tag_chooser).to have_option_name("cap-open")
    end
  end

  context "with the new select controls" do
    with_select_controls(true)

    let(:discovery) { PageObjects::Pages::Discovery.new }
    let(:category_page) { PageObjects::Pages::Category.new }
    let(:tag_page) { PageObjects::Pages::Tag.new }
    let(:topic_page) { PageObjects::Pages::Topic.new }
    let(:composer) { PageObjects::Components::Composer.new }
    let(:composer_tag_chooser) do
      PageObjects::Components::UiKit::DSelect.at(".tags-input .mini-tag-chooser")
    end
    let(:title_tag_chooser) do
      PageObjects::Components::UiKit::DSelect.at(".edit-tags__wrapper .mini-tag-chooser")
    end

    describe "topic lists" do
      fab!(:topic_with_one_tag) do
        Fabricate(:topic, tags: [tag_one]).tap { |t| Fabricate(:post, topic: t) }
      end
      fab!(:topic_with_no_tags) { Fabricate(:topic).tap { |t| Fabricate(:post, topic: t) } }
      fab!(:topic_in_category_with_tag) do
        Fabricate(:topic, category: category, tags: [tag_three]).tap do |t|
          Fabricate(:post, topic: t)
        end
      end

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
        discovery.tag_drop.select_name(rare_tag.name)

        expect(page).to have_current_path(
          "/tags/c/#{category_for_tags.slug}/#{category_for_tags.id}/#{rare_tag.slug}/#{rare_tag.id}",
        )
      end

      it "filters a category topic list with the new select controls tag drop" do
        sign_in(user_tl1)

        visit "/latest"
        expect(discovery.topic_list).to have_topic(topic_with_one_tag)
        expect(discovery.tag_drop).to have_selected_value("")

        category_page.visit(category)
        expect(discovery.topic_list).to have_topic_tag(topic_in_category_with_tag, "tag-three")

        discovery.tag_drop.select_name("tag-three")

        expect(page).to have_current_path(
          "/tags/c/#{category.slug}/#{category.id}/#{tag_three.slug}/#{tag_three.id}",
        )
        expect(discovery.tag_drop).to have_selected_name("tag-three")
        expect(discovery.topic_list).to have_topic(topic_in_category_with_tag)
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
        expect(discovery.tag_drop).to have_selected_option_name("ditto")

        discovery.tag_drop.search(ditto.name)
        expect(discovery.tag_drop).to have_selected_option_name("ditto")

        discovery.tag_drop.search(bulbasaur.name)
        expect(discovery.tag_drop).to have_option_name("bulbasaur")
        expect(discovery.tag_drop).to have_no_selected_option

        discovery.tag_drop.select_name("bulbasaur")
        expect(page).to have_current_path("/tag/#{bulbasaur.slug}/#{bulbasaur.id}")
        expect(discovery.tag_drop).to have_selected_option_name("bulbasaur")

        discovery.tag_drop.select_value("all-tags")
        expect(page).to have_current_path("/")
        expect(discovery.tag_drop).to have_option_value("no-tags")
        expect(discovery.tag_drop).to have_no_selected_option
        discovery.tag_drop.close

        discovery.tag_drop.select_value("no-tags")
        expect(page).to have_current_path("/tag/none")
        expect(discovery.tag_drop).to have_option_value("all-tags")
        expect(discovery.tag_drop).to have_selected_option_name("No tags")
      end

      it "filters to untagged topics with the new select controls no-tags shortcut" do
        sign_in(user_tl1)
        visit "/latest"

        discovery.tag_drop.select_value("no-tags")

        expect(page).to have_current_path("/tag/none")
        expect(discovery.topic_list).to have_topic(topic_with_no_tags)
        expect(discovery.topic_list).to have_no_topic(topic_with_one_tag)
      end
    end

    describe "create/edit topics and PMs with tags" do
      def pick_tags(chooser, *names)
        chooser.open
        names.each do |name|
          chooser.search(name)
          chooser.select_name(name)
        end
        chooser.close
      end

      it "creates and edits topic tags with the new select controls" do
        sign_in(user_tl1)

        visit "/new-topic"
        expect(composer).to be_opened

        composer.fill_title("Topic with tags test")
        composer.fill_content("This is a test topic with tags")
        pick_tags(composer_tag_chooser, "tag-one", "tag-two")

        composer.submit

        expect(topic_page).to have_topic_title("Topic with tags test")
        expect(topic_page.topic_tags).to include("tag-one", "tag-two")

        topic_page.click_topic_edit_title
        expect(topic_page).to have_topic_title_editor

        title_tag_chooser.remove_name("tag-two")
        pick_tags(title_tag_chooser, "tag-three")
        topic_page.click_topic_title_submit_edit

        expect(topic_page).to have_no_topic_title_editor
        expect(topic_page.topic_tags).to include("tag-one", "tag-three")
        expect(topic_page.topic_tags).not_to include("tag-two")

        # TL1 users can't create tags
        topic_page.click_topic_edit_title
        expect(topic_page).to have_topic_title_editor

        title_tag_chooser.open
        title_tag_chooser.search("tag-four")
        expect(title_tag_chooser).to have_no_option_value("tag-name:tag-four")
        expect(title_tag_chooser).to have_no_option_name("tag-four")
        title_tag_chooser.close

        topic_url = page.current_url
        sign_in(user_tl3)
        visit(topic_url)

        topic_page.click_topic_edit_title
        expect(topic_page).to have_topic_title_editor

        title_tag_chooser.open
        title_tag_chooser.search("tag-four")
        title_tag_chooser.select_value("tag-name:tag-four")
        title_tag_chooser.close

        topic_page.click_topic_title_submit_edit

        expect(topic_page).to have_no_topic_title_editor
        expect(topic_page.topic_tags).to include("tag-four")
        expect(Tag.exists?(name: "tag-four")).to eq(true)
      end

      it "creates and edits PM tags with the new select controls" do
        sign_in(user_tl1)

        visit "/new-message"
        expect(composer).to be_opened
        expect(page).to have_no_css(".tags-input .mini-tag-chooser")

        sign_in(user_tl2)

        visit "/new-message"
        expect(composer).to be_opened

        composer.fill_title("PM with tags test")
        composer.fill_content("This is a test PM with tags")
        composer.select_pm_user(user_tl1.username)
        composer.select_pm_user(user_tl3.username)
        pick_tags(composer_tag_chooser, "tag-one", "tag-two")

        composer.submit

        expect(page).to have_css("#topic-title")
        expect(topic_page.topic_tags).to include("tag-one", "tag-two")

        topic_page.click_topic_edit_title
        expect(topic_page).to have_topic_title_editor

        title_tag_chooser.remove_name("tag-two")
        pick_tags(title_tag_chooser, "tag-three")

        topic_page.click_topic_title_submit_edit

        expect(topic_page).to have_no_topic_title_editor
        expect(topic_page.topic_tags).to include("tag-one", "tag-three")
        expect(topic_page.topic_tags).not_to include("tag-two")
      end

      it "saves the original tags in a draft with the new select controls" do
        topic = Fabricate(:topic, user: admin, tags: [tag_one, tag_two])
        Fabricate(:post, topic: topic, user: admin)

        sign_in(admin)
        visit topic.url

        find("#post_1 .post-controls .edit").click
        expect(composer).to be_opened

        expect(page).to have_css(".tags-input .mini-tag-chooser .d-select__chip", text: "tag-one")

        composer.fill_content("Updated content for draft test")

        draft = nil
        try_until_success(reason: "saving a draft") do
          draft = Draft.find_by(user: admin)
          expect(draft).to be_present
        end

        original_tag_ids = JSON.parse(draft.data)["original_tags"].map { |t| t["id"] }
        expect(original_tag_ids).to contain_exactly(tag_one.id, tag_two.id)
      end

      it "offers child tags of a selected parent tag in the new select controls" do
        parent_tag = Fabricate(:tag, name: "cap")
        child_tags = %w[cap-approved cap-closed cap-open].map { |name| Fabricate(:tag, name:) }

        Fabricate(
          :tag_group,
          name: "Corrective Action Plans",
          parent_tag: parent_tag,
          one_per_topic: true,
          tags: child_tags,
        )

        topic = Fabricate(:topic, user: admin, tags: [parent_tag])
        Fabricate(:post, topic: topic, user: admin)

        sign_in(admin)
        visit topic.url

        topic_page.click_topic_edit_title
        expect(topic_page).to have_topic_title_editor

        title_tag_chooser.open
        title_tag_chooser.search("cap-")

        expect(title_tag_chooser).to have_option_name("cap-approved")
        expect(title_tag_chooser).to have_option_name("cap-closed")
        expect(title_tag_chooser).to have_option_name("cap-open")

        title_tag_chooser.close
        topic_page.click_topic_title_cancel_edit

        find("#post_1 .post-controls .edit").click
        expect(composer).to be_opened

        expect(page).to have_css(".tags-input .mini-tag-chooser .d-select__chip", text: "cap")

        composer_tag_chooser.open
        composer_tag_chooser.search("cap-")

        expect(composer_tag_chooser).to have_option_name("cap-approved")
        expect(composer_tag_chooser).to have_option_name("cap-closed")
        expect(composer_tag_chooser).to have_option_name("cap-open")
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

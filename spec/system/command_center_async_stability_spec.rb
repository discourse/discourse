# frozen_string_literal: true

describe "Command Center async stability" do
  fab!(:admin)
  fab!(:user)
  fab!(:elena) { Fabricate(:user, username: "elena", name: "Elena Rossi") }
  fab!(:helena) { Fabricate(:user, username: "helena", name: "Helena Park") }
  fab!(:helena_support_category) do
    Fabricate(:category, name: "Helena Support", slug: "helena-support")
  end
  fab!(:helena_guides_category) do
    Fabricate(:category, name: "Helena Guides", slug: "helena-guides")
  end
  fab!(:elena_topic) { Fabricate(:topic, title: "Elena onboarding notes") }
  fab!(:elena_post) do
    Fabricate(:post, topic: elena_topic, raw: "Details for Elena onboarding notes")
  end

  let(:command_center) { PageObjects::Modals::CommandCenter.new }
  let(:cdp) { PageObjects::CDP.new }

  before do
    SiteSetting.enable_command_center = true
    SearchIndexer.enable
    SearchIndexer.index(elena, force: true)
    SearchIndexer.index(helena, force: true)
    SearchIndexer.index(elena_topic, force: true)
  end

  after { SearchIndexer.disable }

  it "keeps fast user results pinned at the top while slower topic search finishes" do
    sign_in(user)
    visit("/latest")

    cdp.with_paused_request(%r{/search/query\?.*term=elena\b}) do |search_request|
      command_center.open_with_shortcut
      expect(command_center).to be_open

      command_center.append_query("elena")
      search_request.wait

      expect(command_center).to have_item("user:elena")
      expect(command_center.item_ids.first).to eq("user:elena")
      user_top_before = command_center.item_top("user:elena")

      search_request.resume

      expect(command_center).to have_item("topic:#{elena_topic.id}")
      expect(command_center.item_top("user:elena")).to eq(user_top_before)
      expect(command_center).to have_selected_item("user:elena")
    end
  end

  it "keeps visible categories in place when the user navigates before user search finishes" do
    sign_in(user)
    visit("/latest")

    cdp.with_pending_requests(%r{/search/query}) do
      cdp.with_paused_request(%r{/u/search/users\?.*term=helena\b}) do |users_request|
        command_center.open_with_shortcut
        expect(command_center).to be_open

        command_center.append_query("helena")
        users_request.wait

        expect(command_center).to have_item("category:#{helena_support_category.id}")
        expect(command_center).to have_item("category:#{helena_guides_category.id}")
        initial_category_ids = command_center.item_ids.select { |id| id.start_with?("category:") }
        first_category_id = initial_category_ids.first
        second_category_id = initial_category_ids.second
        category_top_before = command_center.item_top(first_category_id)

        command_center.press_arrow_down
        expect(command_center).to have_selected_item(second_category_id)

        users_request.resume

        expect(command_center).to have_item("user:helena")
        ordered_groups = command_center.group_keys
        expect(ordered_groups.index("categories")).to be < ordered_groups.index("users")
        expect(command_center.item_top(first_category_id)).to eq(category_top_before)
        expect(command_center).to have_selected_item(second_category_id)
      end
    end
  end

  it "keeps matching user results visible during refinement and serves preloaded admin settings synchronously" do
    sign_in(admin)
    visit("/latest")

    command_center.open_with_shortcut
    expect(command_center).to be_open

    command_center.fill_query("min_topic_title_length")
    expect(command_center).to have_item("admin:setting:min_topic_title_length")

    cdp.with_pending_requests(%r{/admin/search/all\.json|/u/search/users|/search/query}) do
      command_center.replace_query("max_topic_title_length")
      expect(command_center).to have_item("admin:setting:max_topic_title_length")
    end

    command_center.fill_query("ele")
    expect(command_center).to have_item("user:elena")

    cdp.with_paused_request(%r{/u/search/users\?.*term=elen\b}) do |follow_up_request|
      command_center.append_query("n")
      follow_up_request.wait

      expect(command_center).to have_item("user:elena")

      follow_up_request.resume
      expect(command_center).to have_item("user:elena")
    end
  end
end

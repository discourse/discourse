# frozen_string_literal: true

RSpec.describe "DiscourseSolved category settings query counts" do
  fab!(:admin)
  fab!(:user) { Fabricate(:user, trust_level: TrustLevel[2]) }

  before { SiteSetting.solved_enabled = true }

  def setting_queries(queries)
    queries.select { |query| query.include?("discourse_solved_category_settings") }
  end

  def create_support_category(
    name:,
    parent_category: nil,
    empty_box: true,
    shared_issues: true,
    auto_close_hours: 24
  )
    category = Fabricate(:category, name:, parent_category:, skip_category_definition: true)
    DiscourseSolved::CategorySetting.create!(
      category:,
      enable_accepted_answers: true,
      notify_on_staff_accept_solved: true,
      empty_box_on_unsolved: empty_box,
      shared_issues_enabled: shared_issues,
      auto_close_hours:,
    )
    category
  end

  describe "GET /latest.json" do
    it "runs constant queries across 1 vs 5 categories" do
      sign_in(user)
      cat_1 = create_support_category(name: "Latest Support 1")
      topics = Array.new(5) { Fabricate(:topic, category: cat_1) }

      # Warm unrelated caches and lazy fancy_title updates.
      get "/latest.json"
      expect(response.status).to eq(200)

      DiscourseSolved::AcceptedAnswerCache.clear_local_cache!
      queries_one_cat = track_sql_queries { get "/latest.json" }
      expect(response.status).to eq(200)
      expect(
        response.parsed_body.dig("topic_list", "topics").all? { |t| t["can_have_answer"] == true },
      ).to eq(true)

      other_cats =
        (2..5).map { |i| create_support_category(name: "Latest Support #{i}", empty_box: i.odd?) }
      topics[1..].each_with_index { |topic, idx| topic.update!(category: other_cats[idx]) }

      # Warm lazy fancy_title writes triggered by category change before measuring.
      get "/latest.json"

      DiscourseSolved::AcceptedAnswerCache.clear_local_cache!
      queries_five_cats = track_sql_queries { get "/latest.json" }
      expect(response.status).to eq(200)

      expect(queries_five_cats.size).to eq(queries_one_cat.size)
      expect(setting_queries(queries_one_cat).size).to eq(1)
      expect(setting_queries(queries_five_cats).size).to eq(1)

      warm_queries = track_sql_queries { get "/latest.json" }
      expect(setting_queries(warm_queries)).to be_empty
    end
  end

  describe "GET /t/:id.json with suggested topics" do
    it "runs constant queries across 1 vs 5 suggested-topic categories" do
      sign_in(user)
      main_cat = create_support_category(name: "Main Topic Support")
      main_topic = Fabricate(:topic_with_op, category: main_cat)

      suggested_cat_1 = create_support_category(name: "Suggested Support 1")
      suggested_topics =
        Array.new(4) { Fabricate(:topic_with_op, category: suggested_cat_1, user: admin) }

      get "/t/#{main_topic.id}.json"
      expect(response.status).to eq(200)

      DiscourseSolved::AcceptedAnswerCache.clear_local_cache!
      queries_one_cat = track_sql_queries { get "/t/#{main_topic.id}.json" }
      expect(response.status).to eq(200)
      expect(response.parsed_body["suggested_topics"].size).to be >= 4

      other_cats = (2..4).map { |i| create_support_category(name: "Suggested Support #{i}") }
      suggested_topics[1..].each_with_index do |topic, idx|
        topic.update!(category: other_cats[idx])
      end

      get "/t/#{main_topic.id}.json"

      DiscourseSolved::AcceptedAnswerCache.clear_local_cache!
      queries_many_cats = track_sql_queries { get "/t/#{main_topic.id}.json" }
      expect(response.status).to eq(200)
      expect(
        response.parsed_body["suggested_topics"].map { |t| t["category_id"] }.uniq.size,
      ).to be >= 4

      expect(queries_many_cats.size).to eq(queries_one_cat.size)
      expect(setting_queries(queries_one_cat).size).to eq(1)
      expect(setting_queries(queries_many_cats).size).to eq(1)

      warm_queries = track_sql_queries { get "/t/#{main_topic.id}.json" }
      expect(setting_queries(warm_queries)).to be_empty
    end
  end

  describe "GET /categories.json with topics" do
    before { SiteSetting.desktop_category_page_style = "categories_with_featured_topics" }

    it "runs constant cold queries and zero warm setting queries across 1 vs 5 categories" do
      cat_1 = create_support_category(name: "CatList Support 1")
      Fabricate(:topic_with_op, category: cat_1)
      CategoryFeaturedTopic.feature_topics

      get "/categories.json", params: { include_topics: true }
      expect(response.status).to eq(200)

      DiscourseSolved::AcceptedAnswerCache.clear_local_cache!
      queries_one_cat =
        track_sql_queries { get "/categories.json", params: { include_topics: true } }
      expect(response.status).to eq(200)

      (2..5).each do |i|
        cat = create_support_category(name: "CatList Support #{i}")
        Fabricate(:topic_with_op, category: cat)
      end
      CategoryFeaturedTopic.feature_topics

      get "/categories.json", params: { include_topics: true }

      DiscourseSolved::AcceptedAnswerCache.clear_local_cache!
      queries_five_cats =
        track_sql_queries { get "/categories.json", params: { include_topics: true } }
      expect(response.status).to eq(200)

      serialized_categories = response.parsed_body.dig("category_list", "categories")
      support_entries =
        serialized_categories.select { |c| c["name"].start_with?("CatList Support") }
      expect(support_entries.size).to eq(5)
      expect(support_entries.all? { |c| c["enable_accepted_answers"] == true }).to eq(true)
      expect(
        support_entries.all? { |c| c["topics"].all? { |t| t["can_have_answer"] == true } },
      ).to eq(true)

      expect(queries_five_cats.size).to eq(queries_one_cat.size)
      expect(setting_queries(queries_one_cat).size).to eq(1)
      expect(setting_queries(queries_five_cats).size).to eq(1)

      warm_queries = track_sql_queries { get "/categories.json", params: { include_topics: true } }
      expect(setting_queries(warm_queries)).to be_empty
    end
  end

  describe "Site.json_for / GET /site.json" do
    it "runs a single preload query per rebuild across 1 vs 5 categories" do
      create_support_category(name: "Site Support 1")

      Site.clear_cache
      Site.clear_anon_cache!
      Site.json_for(Guardian.new)

      Site.clear_cache
      Site.clear_anon_cache!
      queries_one_cat = track_sql_queries { Site.json_for(Guardian.new) }

      (2..5).each { |i| create_support_category(name: "Site Support #{i}") }

      Site.clear_cache
      Site.clear_anon_cache!
      json_five = nil
      queries_five_cats = track_sql_queries { json_five = Site.json_for(Guardian.new) }

      parsed_categories = JSON.parse(json_five)["categories"]
      site_support = parsed_categories.select { |c| c["name"].start_with?("Site Support") }
      expect(site_support.size).to eq(5)
      expect(site_support.all? { |c| c["enable_accepted_answers"] == true }).to eq(true)

      expect(queries_five_cats.size).to eq(queries_one_cat.size)
      expect(setting_queries(queries_one_cat).size).to eq(1)
      expect(setting_queries(queries_five_cats).size).to eq(1)
    end
  end

  describe "GET /search.json" do
    before { SearchIndexer.enable }
    after { SearchIndexer.disable }

    it "runs constant queries for topic and category search results across 1 vs 5 categories" do
      sign_in(user)
      cat_1 = create_support_category(name: "SearchableSupport 1")
      topics =
        Array.new(5) do |idx|
          topic = Fabricate(:topic, category: cat_1, title: "QuasarWidget topic #{idx}")
          post = Fabricate(:post, topic:, raw: "QuasarWidget troubleshooting details #{idx}")
          SearchIndexer.index(topic, force: true)
          SearchIndexer.index(post, force: true)
          topic
        end
      SearchIndexer.index(cat_1, force: true)

      get "/search.json", params: { q: "QuasarWidget" }
      expect(response.status).to eq(200)

      DiscourseSolved::AcceptedAnswerCache.clear_local_cache!
      topic_queries_one = track_sql_queries { get "/search.json", params: { q: "QuasarWidget" } }

      get "/search/query.json", params: { term: "SearchableSupport", type_filter: "category" }
      expect(response.status).to eq(200)

      DiscourseSolved::AcceptedAnswerCache.clear_local_cache!
      cat_queries_one =
        track_sql_queries do
          get "/search/query.json", params: { term: "SearchableSupport", type_filter: "category" }
        end
      expect(response.parsed_body["categories"].size).to eq(1)

      other_cats =
        (2..5).map do |i|
          cat = create_support_category(name: "SearchableSupport #{i}")
          SearchIndexer.index(cat, force: true)
          cat
        end
      topics[1..].each_with_index do |topic, idx|
        topic.update!(category: other_cats[idx])
        SearchIndexer.index(topic, force: true)
      end

      get "/search.json", params: { q: "QuasarWidget" }

      DiscourseSolved::AcceptedAnswerCache.clear_local_cache!
      topic_queries_five = track_sql_queries { get "/search.json", params: { q: "QuasarWidget" } }
      expect(response.status).to eq(200)
      expect(response.parsed_body["topics"].size).to eq(5)
      expect(response.parsed_body["topics"].all? { |t| t["can_have_answer"] == true }).to eq(true)

      expect(topic_queries_five.size).to eq(topic_queries_one.size)
      expect(setting_queries(topic_queries_five).size).to eq(1)

      DiscourseSolved::AcceptedAnswerCache.clear_local_cache!
      cat_queries_five =
        track_sql_queries do
          get "/search/query.json", params: { term: "SearchableSupport", type_filter: "category" }
        end
      expect(response.status).to eq(200)
      expect(response.parsed_body["categories"].size).to eq(5)
      expect(
        response.parsed_body["categories"].all? { |c| c["enable_accepted_answers"] == true },
      ).to eq(true)
      expect(setting_queries(cat_queries_one).size).to eq(1)
      expect(setting_queries(cat_queries_five).size).to eq(1)

      warm_cat_queries =
        track_sql_queries do
          get "/search/query.json", params: { term: "SearchableSupport", type_filter: "category" }
        end
      expect(setting_queries(warm_cat_queries)).to be_empty
    end
  end

  describe "GET /u/:username/summary.json" do
    it "runs constant category-settings queries across 1 vs 5 categories" do
      sign_in(user)
      cat_1 = create_support_category(name: "Summary Support 1")
      topics = Array.new(5) { Fabricate(:topic_with_op, category: cat_1, user:) }

      get "/u/#{user.username}/summary.json"
      expect(response.status).to eq(200)

      Discourse.cache.clear
      DiscourseSolved::AcceptedAnswerCache.clear_local_cache!
      queries_one_cat = track_sql_queries { get "/u/#{user.username}/summary.json" }
      expect(response.status).to eq(200)

      other_cats = (2..5).map { |i| create_support_category(name: "Summary Support #{i}") }
      topics[1..].each_with_index { |topic, idx| topic.update!(category: other_cats[idx]) }

      Discourse.cache.clear
      get "/u/#{user.username}/summary.json"

      Discourse.cache.clear
      DiscourseSolved::AcceptedAnswerCache.clear_local_cache!
      queries_five_cats = track_sql_queries { get "/u/#{user.username}/summary.json" }
      expect(response.status).to eq(200)
      expect(response.parsed_body["topics"].all? { |t| t["can_have_answer"] == true }).to eq(true)

      expect(queries_five_cats.size).to eq(queries_one_cat.size)
      expect(setting_queries(queries_one_cat).size).to eq(1)
      expect(setting_queries(queries_five_cats).size).to eq(1)

      Discourse.cache.clear
      warm_queries = track_sql_queries { get "/u/#{user.username}/summary.json" }
      expect(setting_queries(warm_queries)).to be_empty
    end
  end

  describe "GET /groups/:name/permissions.json" do
    it "runs zero warm setting queries and constant total queries across 1 vs 5 support categories" do
      sign_in(admin)
      group = Fabricate(:group)
      categories =
        (1..5).map do |i|
          Fabricate(:category, name: "Group Perm Cat #{i}", skip_category_definition: true)
        end
      categories.each do |cat|
        CategoryGroup.create!(
          group:,
          category: cat,
          permission_type: CategoryGroup.permission_types[:full],
        )
      end

      DiscourseSolved::CategorySetting.create!(
        category: categories.first,
        enable_accepted_answers: true,
        notify_on_staff_accept_solved: true,
        empty_box_on_unsolved: true,
        shared_issues_enabled: false,
        auto_close_hours: 48,
      )

      get "/groups/#{group.name}/permissions.json"
      expect(response.status).to eq(200)

      DiscourseSolved::AcceptedAnswerCache.clear_local_cache!
      cold_one_support = track_sql_queries { get "/groups/#{group.name}/permissions.json" }
      expect(response.status).to eq(200)
      warm_one_support = track_sql_queries { get "/groups/#{group.name}/permissions.json" }

      categories[1..].each do |cat|
        DiscourseSolved::CategorySetting.create!(
          category: cat,
          enable_accepted_answers: true,
          notify_on_staff_accept_solved: true,
          empty_box_on_unsolved: true,
          shared_issues_enabled: false,
          auto_close_hours: 48,
        )
      end

      get "/groups/#{group.name}/permissions.json"
      expect(response.status).to eq(200)

      DiscourseSolved::AcceptedAnswerCache.clear_local_cache!
      cold_five_support = track_sql_queries { get "/groups/#{group.name}/permissions.json" }
      expect(response.status).to eq(200)
      warm_five_support = track_sql_queries { get "/groups/#{group.name}/permissions.json" }

      serialized = response.parsed_body.map { |entry| entry["category"] }
      expect(serialized.size).to eq(5)
      expect(serialized.all? { |c| c["enable_accepted_answers"] == true }).to eq(true)
      expect(
        serialized.all? do |c|
          c.dig("category_type_settings", "solved_topics_auto_close_hours") == 48
        end,
      ).to eq(true)

      expect(cold_five_support.size).to eq(cold_one_support.size)
      expect(warm_five_support.size).to eq(warm_one_support.size)
      expect(setting_queries(cold_one_support).size).to eq(1)
      expect(setting_queries(cold_five_support).size).to eq(1)
      expect(setting_queries(warm_one_support)).to be_empty
      expect(setting_queries(warm_five_support)).to be_empty
    end
  end

  describe "GET /categories/find.json with include_permissions on a nested chain" do
    before { SiteSetting.max_category_nesting = 3 }

    it "runs zero warm setting queries and constant total queries across 1 vs all support categories in the chain" do
      sign_in(admin)
      root = Fabricate(:category, name: "Nested Support Root", skip_category_definition: true)
      child =
        Fabricate(
          :category,
          name: "Nested Support Child",
          parent_category: root,
          skip_category_definition: true,
        )
      grandchild =
        Fabricate(
          :category,
          name: "Nested Support Grandchild",
          parent_category: child,
          skip_category_definition: true,
        )
      slug_path_with_id = "#{root.slug}/#{child.slug}/#{grandchild.slug}/#{grandchild.id}"

      DiscourseSolved::CategorySetting.create!(
        category: grandchild,
        enable_accepted_answers: true,
        notify_on_staff_accept_solved: true,
        empty_box_on_unsolved: true,
        shared_issues_enabled: false,
        auto_close_hours: 36,
      )

      get "/categories/find.json", params: { slug_path_with_id:, include_permissions: true }
      expect(response.status).to eq(200)

      DiscourseSolved::AcceptedAnswerCache.clear_local_cache!
      cold_one_support =
        track_sql_queries do
          get "/categories/find.json", params: { slug_path_with_id:, include_permissions: true }
        end
      warm_one_support =
        track_sql_queries do
          get "/categories/find.json", params: { slug_path_with_id:, include_permissions: true }
        end

      [root, child].each do |cat|
        DiscourseSolved::CategorySetting.create!(
          category: cat,
          enable_accepted_answers: true,
          notify_on_staff_accept_solved: true,
          empty_box_on_unsolved: true,
          shared_issues_enabled: false,
          auto_close_hours: 36,
        )
      end

      get "/categories/find.json", params: { slug_path_with_id:, include_permissions: true }
      expect(response.status).to eq(200)

      DiscourseSolved::AcceptedAnswerCache.clear_local_cache!
      cold_all_support =
        track_sql_queries do
          get "/categories/find.json", params: { slug_path_with_id:, include_permissions: true }
        end
      warm_all_support =
        track_sql_queries do
          get "/categories/find.json", params: { slug_path_with_id:, include_permissions: true }
        end

      serialized = response.parsed_body["categories"]
      expect(serialized.size).to eq(3)
      expect(serialized.all? { |c| c["enable_accepted_answers"] == true }).to eq(true)
      expect(
        serialized.all? do |c|
          c.dig("category_type_settings", "solved_topics_auto_close_hours") == 36
        end,
      ).to eq(true)

      expect(cold_all_support.size).to eq(cold_one_support.size)
      expect(warm_all_support.size).to eq(warm_one_support.size)
      expect(setting_queries(cold_one_support).size).to eq(1)
      expect(setting_queries(cold_all_support).size).to eq(1)
      expect(setting_queries(warm_one_support)).to be_empty
      expect(setting_queries(warm_all_support)).to be_empty
    end
  end

  describe "Category show/edit and search endpoints" do
    it "runs zero warm setting queries for show and find_by_slug, and constant queries for search" do
      sign_in(admin)
      cat_1 = create_support_category(name: "Endpoint Support 1")

      get "/c/#{cat_1.id}/show.json"
      expect(response.status).to eq(200)

      show_queries = track_sql_queries { get "/c/#{cat_1.id}/show.json" }
      expect(setting_queries(show_queries)).to be_empty

      edit_queries = track_sql_queries { get "/c/#{cat_1.slug}/find_by_slug.json" }
      expect(response.status).to eq(200)
      expect(setting_queries(edit_queries)).to be_empty

      post "/categories/search.json", params: { term: "Endpoint Support" }
      expect(response.status).to eq(200)

      DiscourseSolved::AcceptedAnswerCache.clear_local_cache!
      search_queries_one =
        track_sql_queries { post "/categories/search.json", params: { term: "Endpoint Support" } }

      (2..5).each { |i| create_support_category(name: "Endpoint Support #{i}") }

      DiscourseSolved::AcceptedAnswerCache.clear_local_cache!
      search_queries_five =
        track_sql_queries { post "/categories/search.json", params: { term: "Endpoint Support" } }
      expect(response.status).to eq(200)
      expect(response.parsed_body["categories"].size).to eq(5)
      expect(
        response.parsed_body["categories"].all? { |c| c["enable_accepted_answers"] == true },
      ).to eq(true)

      expect(search_queries_five.size).to eq(search_queries_one.size)
      expect(setting_queries(search_queries_five).size).to eq(1)

      warm_search_queries =
        track_sql_queries { post "/categories/search.json", params: { term: "Endpoint Support" } }
      expect(setting_queries(warm_search_queries)).to be_empty

      find_ids = Category.where("name LIKE ?", "Endpoint Support%").pluck(:id)
      get "/categories/find.json", params: { ids: [find_ids.first] }
      expect(response.status).to eq(200)

      DiscourseSolved::AcceptedAnswerCache.clear_local_cache!
      find_queries_one =
        track_sql_queries { get "/categories/find.json", params: { ids: [find_ids.first] } }

      DiscourseSolved::AcceptedAnswerCache.clear_local_cache!
      find_queries_five =
        track_sql_queries { get "/categories/find.json", params: { ids: find_ids } }
      expect(response.status).to eq(200)
      expect(response.parsed_body["categories"].size).to eq(5)
      expect(
        response.parsed_body["categories"].all? { |c| c["enable_accepted_answers"] == true },
      ).to eq(true)
      expect(find_queries_five.size).to eq(find_queries_one.size)
      expect(setting_queries(find_queries_five).size).to eq(1)

      warm_find_queries =
        track_sql_queries { get "/categories/find.json", params: { ids: find_ids } }
      expect(setting_queries(warm_find_queries)).to be_empty
    end
  end
end

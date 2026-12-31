# frozen_string_literal: true

RSpec.describe CategoriesController do
  let!(:admin) { Fabricate(:admin) }
  let!(:category) { Fabricate(:category, user: admin) }

  fab!(:user)

  describe "#index" do
    it "web crawler view has correct urls for subfolder install" do
      set_subfolder "/forum"
      get "/categories", headers: { "HTTP_USER_AGENT" => "Googlebot" }
      html = Nokogiri.HTML5(response.body)
      expect(html.css("body.crawler")).to be_present
      expect(html.css("a[href=\"/forum/c/#{category.slug}/#{category.id}\"]")).to be_present
    end

    it "properly preloads topic list" do
      SiteSetting.desktop_category_page_style = "categories_and_latest_topics"
      SiteSetting.categories_topics = 5
      SiteSetting.categories_topics.times { Fabricate(:topic) }
      get "/categories"

      expect(response.body).to have_tag("script#data-preloaded") do |element|
        json = JSON.parse(element.current_scope.text)
        expect(json["topic_list"]).to include(%{"more_topics_url":"/latest"})
      end
    end

    it "charges the search limit only for a category layout that loads a topic list" do
      RateLimiter.enable
      SiteSetting.rate_limit_search_anon_user_per_minute = 1
      SiteSetting.desktop_category_page_style = "categories_only"

      get "/categories", params: { search: "keyword" }
      expect(response).to have_http_status(:ok)

      get "/categories_and_latest.json", params: { search: "keyword" }
      expect(response).to have_http_status(:ok)

      get "/categories_and_latest.json", params: { search: "keyword" }
      expect(response).to have_http_status(:too_many_requests)
    end

    it "does not build a topic list for crawlers" do
      SiteSetting.desktop_category_page_style = "categories_and_latest_topics"
      SiteSetting.categories_topics = 5
      SiteSetting.categories_topics.times { Fabricate(:topic) }

      CategoriesController.any_instance.expects(:fetch_topic_list).never

      get "/categories", headers: { "HTTP_USER_AGENT" => "Googlebot" }

      expect(response.status).to eq(200)
      expect(response.body).to have_tag("body.crawler")
    end

    it "Shows correct title if category list is set for homepage" do
      SiteSetting.top_menu = "categories|latest"
      get "/"

      expect(response.body).to have_tag "title", text: "Discourse"

      SiteSetting.short_site_description = "Official community"
      get "/"

      expect(response.body).to have_tag "title", text: "Discourse - Official community"
    end

    it "redirects /category paths to /c paths" do
      get "/category/uncategorized"
      expect(response).to have_http_status(:found)
      expect(response).to redirect_to("/c/uncategorized")
    end

    it "encodes characters that are invalid in a URL when redirecting /category paths" do
      get "/category/lounge%5B/quote%5D"
      expect(response).to have_http_status(:found)
      expect(response).to redirect_to("/c/lounge%5B/quote%5D")
    end

    it "respects permalinks before redirecting /category paths to /c paths" do
      _perm = Permalink.create!(url: "category/something", category_id: category.id)

      get "/category/something"
      expect(response).to have_http_status(:moved_permanently)
      expect(response).to redirect_to(%r{/c/#{category.slug}})
    end

    it "does not disclose restricted topic titles through legacy category permalinks" do
      group = Fabricate(:group)
      private_category = Fabricate(:private_category, group: group)
      private_topic =
        Fabricate(:topic, category: private_category, title: "Restricted fallback topic title")
      Permalink.create!(url: "category/old-category", topic: private_topic)

      get "/category/old-category"

      expect(response).to have_http_status(:found)
      expect(response).to redirect_to("/c/old-category")
      expect(response.headers["Location"]).not_to include(private_topic.title)
      expect(response.body).not_to include(private_topic.title)
    end

    it "returns the right response for a normal user" do
      sign_in(user)

      get "/categories.json"

      expect(response.status).to eq(200)

      category_list = response.parsed_body["category_list"]

      expect(category_list["categories"].map { |c| c["id"] }).to contain_exactly(
        SiteSetting.get(:uncategorized_category_id),
        category.id,
      )
    end

    it "omits invisible topics with stale featured rows", :aggregate_failures do
      topic = Fabricate(:topic, category: category)
      CategoryFeaturedTopic.create!(category: category, topic: topic)
      topic.update_column(:visible, false)

      get "/categories.json?include_topics=true"

      expect(response).to have_http_status(:ok)
      category_response =
        response.parsed_body["category_list"]["categories"].find do |category_json|
          category_json["id"] == category.id
        end
      expect(category_response).not_to have_key("topics")
    end

    it "does not returns subcategories without permission" do
      subcategory = Fabricate(:category, user: admin, parent_category: category)
      subcategory.set_permissions(admins: :full)
      subcategory.save!

      sign_in(user)

      get "/categories.json?include_subcategories=true"

      expect(response.status).to eq(200)

      category_list = response.parsed_body["category_list"]

      subcategories_for_category = category_list["categories"][1]["subcategory_list"]
      expect(subcategories_for_category).to eq(nil)
    end

    it "excludes private subcategory counts for anonymous users", :aggregate_failures do
      private_subcategory = Fabricate(:category, user: admin, parent_category: category)
      private_subcategory.set_permissions(admins: :full)
      private_subcategory.save!
      Fabricate.times(7, :topic, category: private_subcategory)
      Category.update_stats

      get "/categories.json"

      expect(response).to have_http_status(:ok)

      category_list = response.parsed_body["category_list"]
      category_response =
        category_list["categories"].find { |category_json| category_json["id"] == category.id }

      expect(category_response["subcategory_ids"]).not_to include(private_subcategory.id)
      expect(
        category_response.slice(
          "topics_all_time",
          "topics_year",
          "topics_month",
          "topics_week",
          "topics_day",
        ),
      ).to eq(
        "topics_all_time" => 0,
        "topics_year" => 0,
        "topics_month" => 0,
        "topics_week" => 0,
        "topics_day" => 0,
      )
    end

    it "returns the right subcategory response with permission" do
      subcategory = Fabricate(:category, user: admin, parent_category: category)

      sign_in(user)

      get "/categories.json?include_subcategories=true"

      expect(response.status).to eq(200)

      category_list = response.parsed_body["category_list"]

      subcategories_for_category = category_list["categories"][1]["subcategory_list"]
      expect(subcategories_for_category.count).to eq(1)
      expect(subcategories_for_category.first["parent_category_id"]).to eq(category.id)
      expect(subcategories_for_category.first["id"]).to eq(subcategory.id)
    end

    it "does not return subcategories without query param" do
      Fabricate(:category, user: admin, parent_category: category)

      sign_in(user)

      get "/categories.json"

      expect(response.status).to eq(200)

      category_list = response.parsed_body["category_list"]

      subcategories_for_category = category_list["categories"][1]["subcategory_list"]
      expect(subcategories_for_category).to eq(nil)
    end

    it "includes topics for categories, subcategories and subsubcategories when requested" do
      SiteSetting.max_category_nesting = 3
      subcategory = Fabricate(:category, user: admin, parent_category: category)
      subsubcategory = Fabricate(:category, user: admin, parent_category: subcategory)

      topic1 = Fabricate(:topic, category: category)
      topic2 = Fabricate(:topic, category: subcategory)
      topic3 = Fabricate(:topic, category: subsubcategory)
      CategoryFeaturedTopic.feature_topics

      get "/categories.json?include_subcategories=true&include_topics=true"
      expect(response.status).to eq(200)

      category_list = response.parsed_body["category_list"]

      category_response = category_list["categories"].find { |c| c["id"] == category.id }
      expect(category_response["topics"].map { |c| c["id"] }).to contain_exactly(
        topic1.id,
        topic2.id,
        topic3.id,
      )

      subcategory_response = category_response["subcategory_list"][0]
      expect(subcategory_response["topics"].map { |c| c["id"] }).to contain_exactly(
        topic2.id,
        topic3.id,
      )

      subsubcategory_response = subcategory_response["subcategory_list"][0]
      expect(subsubcategory_response["topics"].map { |c| c["id"] }).to contain_exactly(topic3.id)
    end

    describe "topics filtered by tag for categories when requested" do
      fab!(:tag) { Fabricate(:tag, name: "test-tag") }
      fab!(:tag_2) { Fabricate(:tag, name: "second-test-tag") }
      let(:topics_with_filter_tag) { [] }

      before { SiteSetting.max_category_nesting = 3 }

      it "includes filtered topics for categories" do
        2.times do |i|
          topics_with_filter_tag << Fabricate(:topic, category: category, tags: [tag])
          Fabricate(:topic, category: category, tags: [tag_2])
        end
        CategoryFeaturedTopic.feature_topics

        get "/categories.json?tag=#{tag.name}&include_topics=true"
        expect(response.status).to eq(200)

        category_list = response.parsed_body["category_list"]
        category_response = category_list["categories"].find { |c| c["id"] == category.id }

        expect(category_response["topics"].map { |c| c["id"] }).to contain_exactly(
          *topics_with_filter_tag.map(&:id),
        )
      end

      it "ignores restricted tags in scalar and array tag filters" do
        hidden_tag = Fabricate(:tag, name: "cat-hidden-tag")
        Fabricate(
          :tag_group,
          permissions: {
            "staff" => TagGroupPermission.permission_types[:full],
          },
          tags: [hidden_tag],
        )
        Fabricate(:topic, category: category, tags: [hidden_tag])
        visible_topic = Fabricate(:topic, category: category, tags: [tag, tag_2])
        CategoryFeaturedTopic.feature_topics

        get "/categories.json", params: { tag: hidden_tag.name, include_topics: true }

        expect(response.status).to eq(200)
        topics =
          response
            .parsed_body
            .dig("category_list", "categories")
            .flat_map { |category_data| category_data["topics"] || [] }
        expect(topics).to eq([])

        get "/categories.json",
            params: {
              tag: [hidden_tag.name, tag.name, tag_2.name],
              include_topics: true,
            }

        expect(response.status).to eq(200)
        category_response =
          response
            .parsed_body
            .dig("category_list", "categories")
            .find { |category_data| category_data["id"] == category.id }
        expect(category_response["topics"].map { |topic_data| topic_data["id"] }).to eq(
          [visible_topic.id],
        )
      end

      it "includes filtered topics for subcategories" do
        subcategory = Fabricate(:category, user: admin, parent_category: category)

        2.times do |i|
          topics_with_filter_tag << Fabricate(:topic, category: subcategory, tags: [tag])
          Fabricate(:topic, category: subcategory, tags: [tag_2])
        end
        CategoryFeaturedTopic.feature_topics

        get "/categories.json?tag=#{tag.name}&include_subcategories=true&include_topics=true"
        expect(response.status).to eq(200)

        category_list = response.parsed_body["category_list"]
        category_response = category_list["categories"].find { |c| c["id"] == category.id }
        subcategory_response = category_response["subcategory_list"][0]

        expect(subcategory_response["topics"].map { |c| c["id"] }).to contain_exactly(
          *topics_with_filter_tag.map(&:id),
        )
      end

      it "includes filtered topics for subsubcategories" do
        subcategory = Fabricate(:category, user: admin, parent_category: category)
        subsubcategory = Fabricate(:category, user: admin, parent_category: subcategory)

        2.times do |i|
          topics_with_filter_tag << Fabricate(:topic, category: subsubcategory, tags: [tag])
          Fabricate(:topic, category: subsubcategory, tags: [tag_2])
        end
        CategoryFeaturedTopic.feature_topics

        get "/categories.json?tag=#{tag.name}&include_subcategories=true&include_topics=true"
        expect(response.status).to eq(200)

        category_list = response.parsed_body["category_list"]
        category_response = category_list["categories"].find { |c| c["id"] == category.id }
        subsubcategory_response = category_response["subcategory_list"][0]["subcategory_list"][0]

        expect(subsubcategory_response["topics"].map { |c| c["id"] }).to contain_exactly(
          *topics_with_filter_tag.map(&:id),
        )
      end
    end

    describe "categories and latest topics - ordered by created date" do
      fab!(:category)
      fab!(:topic1) do
        Fabricate(
          :topic,
          category: category,
          created_at: 5.days.ago,
          updated_at: Time.now,
          bumped_at: Time.now,
        )
      end
      fab!(:topic2) do
        Fabricate(:topic, category: category, created_at: 2.days.ago, bumped_at: 2.days.ago)
      end
      fab!(:topic3) do
        Fabricate(:topic, category: category, created_at: 1.day.ago, bumped_at: 1.day.ago)
      end

      context "when order is not set to created date" do
        before { SiteSetting.desktop_category_page_style = "categories_and_latest_topics" }

        it "sorts topics by the default bump date" do
          get "/categories_and_latest.json"
          expect(response.status).to eq(200)
          expect(response.parsed_body["topic_list"]["topics"].map { |t| t["id"] }).to eq(
            [topic1.id, topic3.id, topic2.id],
          )
        end

        it "does not include the sort parameter in more_topics_url" do
          SiteSetting.categories_topics = 5
          Fabricate.times(5, :topic, category:, created_at: 1.day.ago, bumped_at: 1.day.ago)

          get "/categories_and_latest.json"
          expect(response.status).to eq(200)
          expect(response.parsed_body["topic_list"]["more_topics_url"]).to start_with("/latest")
          expect(response.parsed_body["topic_list"]["more_topics_url"]).not_to include("sort")
        end
      end

      context "when order is set to created" do
        before do
          SiteSetting.desktop_category_page_style = "categories_and_latest_topics_created_date"
        end

        it "sorts topics by crated at date" do
          get "/categories_and_latest.json"
          expect(response.status).to eq(200)
          expect(response.parsed_body["topic_list"]["topics"].map { |t| t["id"] }).to eq(
            [topic3.id, topic2.id, topic1.id],
          )
        end

        it "includes the sort parameter in more_topics_url" do
          SiteSetting.categories_topics = 5
          Fabricate.times(5, :topic, category:, created_at: 1.day.ago, bumped_at: 1.day.ago)

          get "/categories_and_latest.json"
          expect(response.status).to eq(200)
          expect(response.parsed_body["topic_list"]["more_topics_url"]).to start_with("/latest")
          expect(response.parsed_body["topic_list"]["more_topics_url"]).to include("sort=created")
        end
      end
    end

    it "includes subcategories and topics by default when view is subcategories_with_featured_topics" do
      SiteSetting.max_category_nesting = 3
      subcategory = Fabricate(:category, user: admin, parent_category: category)

      topic1 = Fabricate(:topic, category: category)
      CategoryFeaturedTopic.feature_topics

      SiteSetting.desktop_category_page_style = "subcategories_with_featured_topics"
      get "/categories.json"
      expect(response.status).to eq(200)

      category_list = response.parsed_body["category_list"]

      category_response = category_list["categories"].find { |c| c["id"] == category.id }
      expect(category_response["topics"].map { |c| c["id"] }).to contain_exactly(topic1.id)

      expect(category_response["subcategory_list"][0]["id"]).to eq(subcategory.id)
    end

    it "doesn't do more queries when more categories exist" do
      SiteSetting.lazy_load_categories_groups = true
      Theme.cache.clear

      Fabricate(:category, parent_category: Fabricate(:category))

      before_queries =
        track_sql_queries do
          get "/categories.json"
          expect(response.status).to eq(200)
        end

      Fabricate(:category, parent_category: Fabricate(:category))

      Theme.cache.clear

      after_queries =
        track_sql_queries do
          get "/categories.json"
          expect(response.status).to eq(200)
        end

      expect(after_queries.size).to eq(before_queries.size)
    end

    it "does not result in N+1 queries problem with multiple topics" do
      category1 = Fabricate(:category)
      category2 = Fabricate(:category)
      upload = Fabricate(:upload)
      Fabricate(:topic, category: category1)
      Fabricate(:topic, category: category1, image_upload: upload)

      CategoryFeaturedTopic.feature_topics
      SiteSetting.desktop_category_page_style = "categories_with_featured_topics"

      get "/categories.json"
      expect(response.status).to eq(200)

      first_request_queries =
        track_sql_queries do
          get "/categories.json"
          expect(response.status).to eq(200)
        end

      category_response =
        response.parsed_body["category_list"]["categories"].find { |c| c["id"] == category1.id }
      expect(category_response["topics"].count).to eq(2)

      Fabricate(:topic, category: category2, image_upload: Fabricate(:upload))
      CategoryFeaturedTopic.feature_topics

      second_request_queries =
        track_sql_queries do
          get "/categories.json"
          expect(response.status).to eq(200)
        end

      category1_response =
        response.parsed_body["category_list"]["categories"].find { |c| c["id"] == category1.id }
      category2_response =
        response.parsed_body["category_list"]["categories"].find { |c| c["id"] == category2.id }
      expect(category1_response["topics"].size).to eq(2)
      expect(category2_response["topics"].size).to eq(1)

      expect(first_request_queries.count).to eq(second_request_queries.count)
    end

    it "does not show uncategorized unless allow_uncategorized_topics" do
      SiteSetting.desktop_category_page_style = "categories_boxes_with_topics"

      uncategorized = Category.find(SiteSetting.uncategorized_category_id)
      Fabricate(:topic, category: uncategorized)
      CategoryFeaturedTopic.feature_topics

      SiteSetting.allow_uncategorized_topics = false

      get "/categories.json"
      expect(
        response.parsed_body["category_list"]["categories"].map { |x| x["id"] },
      ).not_to include(uncategorized.id)
    end

    it "lists the subcategories of a parent that has no subcategory list style" do
      category.update!(subcategory_list_style: nil)
      subcategory = Fabricate(:category, user: admin, parent_category: category)

      get "/categories.json", params: { parent_category_id: category.id }

      expect(response.status).to eq(200)
      expect(response.parsed_body["category_list"]["categories"].map { |c| c["id"] }).to eq(
        [subcategory.id],
      )
    end

    describe "with page" do
      before { sign_in(admin) }

      let!(:category2) { Fabricate(:category, user: admin) }
      let!(:category3) { Fabricate(:category, user: admin) }

      it "paginates results when lazy_load_categories is enabled" do
        SiteSetting.lazy_load_categories_groups = "#{Group::AUTO_GROUPS[:everyone]}"

        stub_const(CategoryList, "CATEGORIES_PER_PAGE", 2) { get "/categories.json?page=1" }
        expect(response.status).to eq(200)
        expect(response.parsed_body["category_list"]["categories"].count).to eq(2)

        stub_const(CategoryList, "CATEGORIES_PER_PAGE", 2) { get "/categories.json?page=2" }
        expect(response.status).to eq(200)
        expect(response.parsed_body["category_list"]["categories"].count).to eq(2)
      end

      it "paginates results when there are many categories" do
        stub_const(CategoryList, "MAX_UNOPTIMIZED_CATEGORIES", 2) do
          stub_const(CategoryList, "CATEGORIES_PER_PAGE", 2) { get "/categories.json?page=1" }
          expect(response.status).to eq(200)
          expect(response.parsed_body["category_list"]["categories"].count).to eq(2)

          stub_const(CategoryList, "CATEGORIES_PER_PAGE", 2) { get "/categories.json?page=2" }
          expect(response.status).to eq(200)
          expect(response.parsed_body["category_list"]["categories"].count).to eq(2)
        end
      end

      it "does not paginate results by default" do
        stub_const(CategoryList, "CATEGORIES_PER_PAGE", 2) { get "/categories.json?page=1" }
        expect(response.status).to eq(200)
        expect(response.parsed_body["category_list"]["categories"].count).to eq(4)

        stub_const(CategoryList, "CATEGORIES_PER_PAGE", 2) { get "/categories.json?page=2" }
        expect(response.status).to eq(200)
        expect(response.parsed_body["category_list"]["categories"].count).to eq(0)
      end

      it "does not error out if page is a nested parameter" do
        get "/categories.json?page[foo]=2"
        expect(response.status).to eq(200)
      end
    end
  end

  describe "extensibility event" do
    before { sign_in(admin) }

    it "triggers the category updated event once" do
      events =
        DiscourseEvent.track_events do
          put "/categories/#{category.id}.json",
              params: {
                name: "hello",
                color: "ff0",
                text_color: "fff",
              }
        end

      category_updated_events = events.select { |event| event[:event_name] == :category_updated }

      expect(category_updated_events.size).to eq(1)
      expect(category_updated_events.pluck(:params).map(&:first)).to all(eq(category))
    end
  end

  describe "#evaluate_permissions" do
    fab!(:permitted_group) { Fabricate(:group, visibility_level: Group.visibility_levels[:owners]) }

    it "requires the user to be logged in" do
      post "/categories/evaluate_permissions.json",
           params: {
             group_ids: [permitted_group.id],
           },
           as: :json

      expect(response.status).to eq(403)
    end

    context "when a moderator evaluates public permissions" do
      fab!(:moderator)

      shared_examples "evaluating moderator access to category grants" do |granular_permissions_enabled:|
        it "retains moderator access when evaluating an everyone grant" do
          SiteSetting.granular_anonymous_and_logged_in_groups_permissions =
            granular_permissions_enabled
          sign_in(moderator)
          category.set_permissions(everyone: :readonly)
          category.save!

          expect(moderator.guardian.can_see_category?(category)).to eq(true)

          post "/categories/evaluate_permissions.json",
               params: {
                 group_ids: [Group::AUTO_GROUPS[:everyone]],
               },
               as: :json

          expect(response.status).to eq(200)
          expect(response.parsed_body).to include(
            "success" => "OK",
            "current_user_will_lose_access" => false,
          )
        end
      end

      context "when granular permissions are disabled" do
        include_examples "evaluating moderator access to category grants",
                         granular_permissions_enabled: false
      end

      context "when granular permissions are enabled" do
        include_examples "evaluating moderator access to category grants",
                         granular_permissions_enabled: true
      end
    end

    context "when logged in" do
      before { sign_in(user) }

      it "reports that the user retains access through a hidden group membership" do
        permitted_group.add(user)

        post "/categories/evaluate_permissions.json",
             params: {
               group_ids: [permitted_group.id],
             },
             as: :json

        expect(response.status).to eq(200)
        expect(response.parsed_body).to include(
          "success" => "OK",
          "current_user_will_lose_access" => false,
        )
      end

      it "warns when the user would lose access" do
        post "/categories/evaluate_permissions.json",
             params: {
               group_ids: [permitted_group.id],
             },
             as: :json

        expect(response.status).to eq(422)
        expect(response.parsed_body).to eq(
          {
            "errors" => [I18n.t("category.errors.self_lockout")],
            "extras" => {
              "current_user_will_lose_access" => true,
            },
          },
        )
      end

      it "rejects non-integer group IDs" do
        post "/categories/evaluate_permissions.json", params: { group_ids: ["invalid"] }, as: :json

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to contain_exactly("Group ids is invalid")
      end
    end
  end

  describe "#create" do
    it "requires the user to be logged in" do
      post "/categories.json"
      expect(response.status).to eq(403)
    end

    describe "logged in" do
      before do
        Jobs.run_immediately!
        sign_in(admin)
      end

      it "raises an exception when they don't have permission to create it" do
        sign_in(Fabricate(:user))
        post "/categories.json", params: { name: "hello", color: "ff0", text_color: "fff" }

        expect(response).to be_forbidden
      end

      it "returns read-only permission to a moderator who creates a read-only category" do
        SiteSetting.moderators_manage_categories = true
        sign_in(Fabricate(:moderator))
        readonly = CategoryGroup.permission_types[:readonly]

        post "/categories.json",
             params: {
               name: "Announcements",
               permissions: {
                 everyone: readonly,
               },
             }

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body.dig("category", "permission")).to eq(readonly)
      end

      it "raises an exception when the name is missing" do
        post "/categories.json", params: { color: "ff0", text_color: "fff" }
        expect(response.status).to eq(400)
      end

      describe "failure" do
        it "returns errors on a duplicate category name" do
          category = Fabricate(:category, user: admin)

          post "/categories.json", params: { name: category.name, color: "ff0", text_color: "fff" }

          expect(response.status).to eq(422)
        end

        it "rejects invalid emoji names" do
          post "/categories.json",
               params: {
                 name: "Emoji Category",
                 color: "ff0",
                 text_color: "fff",
                 style_type: "emoji",
                 emoji: %(<img src=x onerror="alert('xss')">),
               }

          expect(response.status).to eq(422)
          expect(response.parsed_body["errors"]).to include("Emoji is invalid")
          expect(Category.find_by(name: "Emoji Category")).to be_nil
        end

        it "returns errors with invalid group" do
          category = Fabricate(:category, user: admin)
          readonly = CategoryGroup.permission_types[:readonly]

          post "/categories.json",
               params: {
                 name: category.name,
                 color: "ff0",
                 text_color: "fff",
                 permissions: {
                   "invalid_group" => readonly,
                 },
               }

          expect(response.status).to eq(422)
          expect(response.parsed_body["errors"]).to be_present
        end

        it "rejects too long descriptions" do
          limit = CategoriesController::MAX_DESCRIPTION_PARAM_LENGTH
          post "/categories.json",
               params: {
                 name: "Long Description Category",
                 description: "a" * (limit + 1),
               }

          expect(response.status).to eq(422)
          expect(response.parsed_body["errors"].first).to eq(
            I18n.t("category.errors.description_too_long", count: limit),
          )
        end
      end

      describe "success" do
        it "creates the category with group permissions" do
          SiteSetting.enable_category_group_moderation = true

          readonly = CategoryGroup.permission_types[:readonly]
          create_post = CategoryGroup.permission_types[:create_post]
          group = Fabricate(:group)

          post "/categories.json",
               params: {
                 name: "hello",
                 color: "ff0",
                 text_color: "fff",
                 slug: "hello-cat",
                 auto_close_hours: 72,
                 search_priority: Searchable::PRIORITIES[:ignore],
                 moderating_group_ids: [group.id],
                 permissions: {
                   "everyone" => readonly,
                   "staff" => create_post,
                 },
               }

          expect(response.status).to eq(200)
          cat_json = response.parsed_body["category"]
          expect(cat_json).to be_present
          expect(cat_json["moderating_group_ids"]).to eq([group.id])
          expect(cat_json["permission"]).to eq(CategoryGroup.permission_types[:full])
          expect(cat_json["name"]).to eq("hello")
          expect(cat_json["slug"]).to eq("hello-cat")
          expect(cat_json["color"]).to eq("ff0")
          expect(cat_json["auto_close_hours"]).to eq(72)
          expect(cat_json["search_priority"]).to eq(Searchable::PRIORITIES[:ignore])

          category = Category.find(cat_json["id"])
          expect(category.category_groups.map { |g| [g.group_id, g.permission_type] }.sort).to eq(
            [[Group[:everyone].id, readonly], [Group[:staff].id, create_post]],
          )
          expect(UserHistory.count).to eq(3) # 1 + 1 (bootstrap first admin) + 1 (onboarding step)
        end

        it "creates a category with posting review mode" do
          group = Fabricate(:group)

          post "/categories.json",
               params: {
                 name: "Review Category",
                 category_setting_attributes: {
                   topic_posting_review_mode: "everyone_except",
                   reply_posting_review_mode: "everyone",
                 },
                 topic_posting_review_group_ids: [group.id],
               }

          expect(response.status).to eq(200)

          category = Category.find(response.parsed_body["category"]["id"])
          expect(category.category_setting.topic_posting_review_mode).to eq("everyone_except")
          expect(category.topic_posting_review_group_ids).to contain_exactly(group.id)
          expect(category.category_setting.reply_posting_review_mode).to eq("everyone")
        end

        it "creates category with description containing markdown" do
          post "/categories.json",
               params: {
                 name: "Test Category",
                 description: "This is a **test** with [link](https://example.com)",
               }

          expect(response.status).to eq(200)
          cat_json = response.parsed_body["category"]

          category = Category.find(cat_json["id"])
          expect(category.description).to include("<strong>test</strong>")
          expect(category.description).to include('<a href="https://example.com')
          expect(category.description).not_to include("**test**")
          expect(category.topic.first_post.raw).to include("**test**")
          expect(category.topic.first_post.raw).to include("[link](https://example.com)")
        end

        it "publishes a simple description without creating an About topic" do
          description = "**Welcome**\n\n- First rule\n- Second rule"
          post "/categories.json",
               params: {
                 name: "Simple Category",
                 description_mode: "simple",
                 simple_description: description,
               }

          expect(response.status).to eq(200)
          category = response.parsed_body.fetch("category")
          expect(category).to include(
            "description_mode" => "simple",
            "simple_description" => description,
            "topic_url" => nil,
          )
          expect(category["description"]).to include("<strong>Welcome</strong>", "<ul>")
          expect(Category.find(category["id"]).topic_id).to be_nil

          sign_in(Fabricate(:user))
          get "/c/#{category["id"]}/show.json"

          expect(response.status).to eq(200)
          public_category = response.parsed_body.fetch("category")
          expect(public_category["description"]).to eq(category["description"])
          expect(public_category).not_to have_key("simple_description")
        end

        describe "when category_type is provided" do
          it "creates a category with the category type" do
            post "/categories.json", params: { name: "Test Category", category_type: "discussion" }

            expect(response.status).to eq(200)
            cat_json = response.parsed_body["category"]
            expect(cat_json).to be_present
            expect(cat_json["category_types"]).to eq(
              {
                "discussion" => {
                  "available" => true,
                  "configuration_schema" => {
                  },
                  "description" => I18n.t("category_types.discussion.description"),
                  "icon" => "memo",
                  "id" => "discussion",
                  "name" => I18n.t("category_types.discussion.name"),
                  "svg_icon" => "paragraph",
                  "title" => "discussion",
                  "visible" => true,
                },
              },
            )
          end

          it "can set site_settings for the category type when they match the schema" do
            Categories::Types::Discussion.stubs(:configuration_schema).returns(
              { site_settings: { max_category_nesting: 2 } },
            )
            post "/categories.json",
                 params: {
                   name: "Test Category",
                   category_type: "discussion",
                   category_type_site_settings: {
                     "max_category_nesting" => 3,
                   },
                 }

            expect(response.status).to eq(200)
            cat_json = response.parsed_body["category"]
            expect(cat_json).to be_present
            expect(SiteSetting.max_category_nesting).to eq(3)
          end

          it "uses the schema value when no site-setting override is provided" do
            SiteSetting.max_category_nesting = 3
            Categories::Types::Discussion.stubs(:configuration_schema).returns(
              { site_settings: { max_category_nesting: 2 } },
            )
            post "/categories.json", params: { name: "Test Category", category_type: "discussion" }

            expect(response.status).to eq(200)
            expect(SiteSetting.max_category_nesting).to eq(2)
          end

          context "when the category type is not available" do
            before { Categories::Types::Discussion.stubs(:available?).returns(false) }

            it "does not create a category" do
              post "/categories.json",
                   params: {
                     name: "Test Category",
                     category_type: "discussion",
                   }
              expect(response.status).to eq(422)
              expect(response.parsed_body["errors"]).to be_present
              expect(response.parsed_body["errors"].first).to eq(
                I18n.t("category_types.not_available", type_name: "Discussion"),
              )
            end
          end
        end
      end
    end
  end

  describe "#types" do
    it "returns only visible name conflicts and their parents when categories load on demand" do
      SiteSetting.moderators_manage_categories = true
      SiteSetting.lazy_load_categories_groups = Group::AUTO_GROUPS[:everyone].to_s
      hidden = Fabricate(:category, name: "Discussion")
      hidden.set_permissions(admins: :full)
      hidden.save!
      Fabricate(:category, parent_category: category, name: "discussion")
      sign_in(Fabricate(:moderator))

      get "/categories/types.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["name_conflicts"]).to eq("discussion" => [category.id])
    end
  end

  describe "#show" do
    before do
      category.set_permissions(admins: :full)
      category.save!
    end

    it "requires the user to be logged in" do
      get "/c/#{category.id}/show.json"
      expect(response.status).to eq(403)
    end

    describe "logged in" do
      it "raises an exception if they don't have permission to see it" do
        admin.update!(admin: false, group_users: [])
        sign_in(admin)
        get "/c/#{category.id}/show.json"
        expect(response.status).to eq(403)
      end

      it "renders category for users that have permission" do
        sign_in(admin)
        get "/c/#{category.id}/show.json"
        expect(response.status).to eq(200)
      end
    end
  end

  describe "#find_by_slug" do
    fab!(:category) { Fabricate(:category, name: "Parent Category") }

    it "preloads user fields including has_children when category has subcategories" do
      Fabricate(:category, parent_category: category)
      sign_in(admin)

      get "/c/#{category.slug}/find_by_slug.json"

      expect(response.status).to eq(200)
      cat_json = response.parsed_body["category"]
      expect(cat_json["has_children"]).to eq(true)
      expect(cat_json["subcategory_count"]).to eq(1)
    end

    it "returns has_children false when category has no subcategories" do
      sign_in(admin)

      get "/c/#{category.slug}/find_by_slug.json"

      expect(response.status).to eq(200)
      cat_json = response.parsed_body["category"]
      expect(cat_json["has_children"]).to eq(false)
      expect(cat_json["subcategory_count"]).to eq(nil)
    end

    it "preloads user fields for restricted categories" do
      category.set_permissions(admins: :full)
      category.save!
      Fabricate(:category, parent_category: category, permissions: { admins: :full })
      sign_in(admin)

      get "/c/#{category.slug}/find_by_slug.json"

      expect(response.status).to eq(200)
      cat_json = response.parsed_body["category"]
      expect(cat_json["has_children"]).to eq(true)
      expect(cat_json["subcategory_count"]).to eq(1)
      expect(cat_json["notification_level"]).not_to be_nil
    end
  end

  describe "#destroy" do
    it "requires the user to be logged in" do
      delete "/categories/category.json"
      expect(response.status).to eq(403)
    end

    describe "logged in" do
      it "raises an exception if they don't have permission to delete it" do
        admin.update!(admin: false)
        sign_in(admin)
        delete "/categories/#{category.slug}.json"
        expect(response).to be_forbidden
      end

      it "deletes the record" do
        sign_in(admin)

        id = Fabricate(:topic_timer, category: category).id

        expect do delete "/categories/#{category.slug}.json" end.to change(Category, :count).by(-1)
        expect(response.status).to eq(200)
        expect(UserHistory.count).to eq(2) # 1 + 1 (bootstrap first admin)
        expect(TopicTimer.where(id: id).exists?).to eq(false)
      end
    end
  end

  describe "#move" do
    it "requires login" do
      post "/category/#{category.id}/move.json", params: { category_id: category.id, position: 0 }
      expect(response.status).to eq(403)
    end

    it "raises an error for a non-staff user" do
      sign_in(user)
      post "/category/#{category.id}/move.json", params: { category_id: category.id, position: 0 }
      expect(response.status).to eq(403)
    end

    it "blocks a moderator from moving a category they cannot see" do
      SiteSetting.moderators_manage_categories = true
      moderator = Fabricate(:moderator)
      group = Fabricate(:group)
      restricted_category = Fabricate(:category, read_restricted: true)
      restricted_category.set_permissions(group => :full)
      restricted_category.save!
      original_position = restricted_category.position

      sign_in(moderator)
      post "/category/#{restricted_category.id}/move.json",
           params: {
             category_id: restricted_category.id,
             position: 0,
           }

      expect(response.status).to eq(403)
      expect(restricted_category.reload.position).to eq(original_position)
    end

    it "allows an admin to move any category" do
      sign_in(admin)
      post "/category/#{category.id}/move.json", params: { category_id: category.id, position: 0 }
      expect(response.status).to eq(200)
    end
  end

  describe "#set_notifications" do
    subject(:set_notifications) do
      post "/category/#{category_id}/notifications.json", params: { notification_level: }
    end

    let(:category_id) { category.id }
    let(:notification_level) { CategoryUser.notification_levels[:tracking] }

    before { sign_in(user) }

    context "when the user can see the category" do
      it "sets the notification level" do
        expect { set_notifications }.to change {
          CategoryUser.find_by(user:, category:)&.notification_level
        }.to(notification_level)
      end
    end

    context "when the user cannot see the category" do
      let(:category) { Fabricate(:private_category, group: Fabricate(:group)) }

      it "refuses the request" do
        set_notifications
        expect(response).to have_http_status(:forbidden)
      end

      it "stores no notification level" do
        expect { set_notifications }.not_to change(CategoryUser, :count)
      end
    end

    context "when the category does not exist" do
      let(:category_id) { -1 }

      it "returns not found" do
        set_notifications
        expect(response).to have_http_status(:not_found)
      end
    end
  end

  describe "#reorder" do
    it "reorders the categories" do
      sign_in(admin)

      c1 = category
      c2 = Fabricate(:category)
      c3 = Fabricate(:category)
      c4 = Fabricate(:category)
      if c3.id < c2.id
        tmp = c3
        c2 = c3
        c3 = tmp
      end
      c1.position = 8
      c2.position = 6
      c3.position = 7
      c4.position = 5

      payload = {}
      payload[c1.id] = 4
      payload[c2.id] = 6
      payload[c3.id] = 6
      payload[c4.id] = 5

      post "/categories/reorder.json", params: { mapping: MultiJson.dump(payload) }

      SiteSetting.fixed_category_positions = true
      list = CategoryList.new(Guardian.new(admin))

      expect(list.categories).to eq(
        [Category.find(SiteSetting.uncategorized_category_id), c1, c4, c2, c3],
      )
    end
  end

  describe "#update" do
    fab!(:mod_group_1, :group)
    fab!(:mod_group_2, :group)
    fab!(:mod_group_3, :group)

    before { Jobs.run_immediately! }

    it "requires the user to be logged in" do
      put "/categories/category.json"
      expect(response.status).to eq(403)
    end

    describe "logged in" do
      before { sign_in(admin) }

      it "raises an exception if they don't have permission to edit it" do
        sign_in(Fabricate(:user))
        put "/categories/#{category.slug}.json",
            params: {
              name: "hello",
              color: "ff0",
              text_color: "fff",
            }
        expect(response).to be_forbidden
      end

      it "returns 422 when changing the permissions of a special category" do
        category.set_permissions(staff: :full)
        category.save!
        SiteSetting.staff_category_id = category.id

        put "/categories/#{category.id}.json", params: { permissions: { "everyone" => 1 } }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to contain_exactly(
          I18n.t("category.errors.special_category_permissions"),
        )
        expect(category.reload.read_restricted).to eq(true)
      end

      it "updates a special category when its current permissions are resubmitted" do
        category.set_permissions(staff: :full)
        category.save!
        SiteSetting.staff_category_id = category.id

        put "/categories/#{category.id}.json",
            params: {
              name: "Renamed staff",
              permissions: {
                "staff" => 1,
              },
            }

        expect(response.status).to eq(200)
        expect(category.reload.name).to eq("Renamed staff")
      end

      it "returns errors on a duplicate category name" do
        other_category = Fabricate(:category, name: "Other", user: admin)
        put "/categories/#{category.id}.json",
            params: {
              name: other_category.name,
              color: "ff0",
              text_color: "fff",
            }
        expect(response.status).to eq(422)
      end

      it "returns errors when there is a name conflict while moving a category into another" do
        parent_category = Fabricate(:category, name: "Parent", user: admin)
        Fabricate(
          :category,
          name: category.name,
          user: admin,
          parent_category:,
          slug: "a-different-slug",
        )

        put "/categories/#{category.id}.json", params: { parent_category_id: parent_category.id }

        expect(response.status).to eq(422)
      end

      it "returns 422 if email_in address is already in use for other category" do
        Fabricate(:category, name: "Other", email_in: "mail@example.com")

        put "/categories/#{category.id}.json",
            params: {
              name: "Email",
              email_in: "mail@example.com",
              color: "ff0",
              text_color: "fff",
            }
        expect(response.status).to eq(422)
      end

      describe "success" do
        it "updates attributes correctly" do
          SiteSetting.tagging_enabled = true
          readonly = CategoryGroup.permission_types[:readonly]
          create_post = CategoryGroup.permission_types[:create_post]
          tag_group = Fabricate(:tag_group)
          form_template_1 = Fabricate(:form_template)
          form_template_2 = Fabricate(:form_template)

          put "/categories/#{category.id}.json",
              params: {
                name: "hello",
                color: "ff0",
                text_color: "fff",
                slug: "hello-category",
                auto_close_hours: 72,
                permissions: {
                  "everyone" => readonly,
                  "staff" => create_post,
                },
                custom_fields: {
                  "dancing" => "frogs",
                  "running" => %w[turtle salamander],
                  "enable_thingy" => true,
                },
                minimum_required_tags: "",
                allow_global_tags: "true",
                required_tag_groups: [{ name: tag_group.name, min_count: 2 }],
                form_template_ids: [form_template_1.id, form_template_2.id],
                topic_title_placeholder: "test topic title placeholder",
              }

          expect(response.status).to eq(200)
          category.reload
          expect(category.category_groups.map { |g| [g.group_id, g.permission_type] }.sort).to eq(
            [[Group[:everyone].id, readonly], [Group[:staff].id, create_post]],
          )
          expect(category.name).to eq("hello")
          expect(category.slug).to eq("hello-category")
          expect(category.color).to eq("ff0")
          expect(category.auto_close_hours).to eq(72)
          expect(category.custom_fields).to eq(
            "dancing" => "frogs",
            "running" => %w[turtle salamander],
            "enable_thingy" => "true",
          )
          expect(category.minimum_required_tags).to eq(0)
          expect(category.allow_global_tags).to eq(true)
          expect(category.category_required_tag_groups.count).to eq(1)
          expect(category.category_required_tag_groups.first.tag_group.id).to eq(tag_group.id)
          expect(category.category_required_tag_groups.first.min_count).to eq(2)
          expect(category.form_template_ids).to eq([form_template_1.id, form_template_2.id])
          expect(category.topic_title_placeholder).to eq("test topic title placeholder")
        end

        it "revokes anonymous access to existing uploads when a public category becomes private" do
          setup_s3
          SiteSetting.secure_uploads = true
          topic = Fabricate(:topic, category: category)
          post = Fabricate(:post, topic: topic)
          upload = Fabricate(:upload_s3, access_control_post: post)
          UploadReference.create!(upload: upload, target: post)
          stub_upload(upload)

          delete "/session/#{admin.username}.json"
          get upload.short_path

          expect(response).to redirect_to(upload.url)

          sign_in(admin)
          put "/categories/#{category.id}.json",
              params: {
                permissions: {
                  "admins" => CategoryGroup.permission_types[:full],
                },
              }

          expect(response).to have_http_status(:ok)
          expect(response.parsed_body["category"]["read_restricted"]).to eq(true)

          delete "/session/#{admin.username}.json"
          get upload.short_path

          expect(response).to have_http_status(:forbidden)
          expect(response.body).to include(I18n.t("page_forbidden.title"))
        end

        it "revokes anonymous access to uploads retained in a deleted topic" do
          setup_s3
          SiteSetting.secure_uploads = true
          topic = Fabricate(:topic, category: category)
          post = Fabricate(:post, topic: topic)
          upload = Fabricate(:upload_s3, access_control_post: post)
          UploadReference.create!(upload: upload, target: post)
          stub_upload(upload)

          delete "/session/#{admin.username}.json"
          get upload.short_path

          expect(response).to redirect_to(upload.url)

          sign_in(admin)
          delete "/t/#{topic.id}.json"

          expect(response).to have_http_status(:ok)
          expect(Topic.with_deleted.find(topic.id)).to be_trashed
          expect(Post.with_deleted.find(post.id)).to be_trashed

          put "/categories/#{category.id}.json",
              params: {
                permissions: {
                  "admins" => CategoryGroup.permission_types[:full],
                },
              }

          expect(response).to have_http_status(:ok)
          expect(response.parsed_body["category"]["read_restricted"]).to eq(true)

          delete "/session/#{admin.username}.json"
          get upload.short_path

          expect(response).to have_http_status(:forbidden)
          expect(response.body).to include(I18n.t("page_forbidden.title"))
        end

        it "updates description and revises category topic OP to stay in sync" do
          cat = Fabricate(:category_with_definition, user: admin)
          raw_description = "New **markdown** description here"

          put "/categories/#{cat.id}.json", params: { description: raw_description }

          expect(response.status).to eq(200)
          cat.reload
          expect(cat.description).to include("<strong>markdown</strong>")
          expect(cat.topic.first_post.raw).to eq(raw_description)
          expect(cat.topic.first_post.cooked).to include("<strong>markdown</strong>")
        end

        it "updates the retained About topic's listing and pin when switching modes" do
          other_admin = Fabricate(:admin)
          cat = Fabricate(:category_with_definition, user: other_admin)
          about_post = cat.topic.first_post
          description = "**Simple** description"

          put "/categories/#{cat.id}.json",
              params: {
                description_mode: "simple",
                simple_description: description,
              }

          expect(response.status).to eq(200)
          expect(cat.reload.description).to include("<strong>Simple</strong>")
          expect(cat.topic).not_to be_visible
          expect(cat.topic.pinned_at).to be_nil
          expect(cat.topic.posts.find_by!(action_code: "visible.disabled").user).to eq(admin)
          expect(cat.topic.posts.find_by!(action_code: "pinned.disabled").user).to eq(admin)
          about_post.revise(admin, raw: "**Topic** description")
          expect(cat.reload.description).to include("<strong>Simple</strong>")

          sign_in(other_admin)
          put "/categories/#{cat.id}.json", params: { description_mode: "topic" }

          expect(response.status).to eq(200)
          expect(cat.reload.description).to eq("<strong>Topic</strong> description")
          expect(cat.topic.first_post).to eq(about_post)
          expect(cat.topic).to be_visible
          expect(cat.topic.pinned_at).to be_present
          expect(cat.topic).not_to be_pinned_globally
          expect(cat.topic.posts.find_by!(action_code: "visible.enabled").user).to eq(other_admin)
          expect(cat.topic.posts.find_by!(action_code: "pinned.enabled").user).to eq(other_admin)
          expect(cat.simple_description).to eq(description)
        end

        it "creates an About topic when a simple category switches to topic mode" do
          cat = Fabricate(:category, user: admin, description_mode: :simple)

          put "/categories/#{cat.id}.json", params: { description_mode: "topic" }

          expect(response.status).to eq(200)
          expect(cat.reload.topic.first_post.raw).to eq(Category.post_template)
          expect(response.parsed_body.dig("category", "topic_url")).to eq(cat.topic_url)
        end

        it "logs the changes correctly" do
          category.update!(
            permissions: {
              "admins" => CategoryGroup.permission_types[:create_post],
            },
          )

          put "/categories/#{category.id}.json",
              params: {
                name: "new name",
                color: category.color,
                text_color: category.text_color,
                slug: category.slug,
                permissions: {
                  "everyone" => CategoryGroup.permission_types[:create_post],
                },
              }
          expect(response.status).to eq(200)
          expect(UserHistory.count).to eq(3) # 2 + 1 (bootstrap first admin)
        end

        it "does not log false permission changes when everyone group name is localized" do
          original_name = Group[:everyone].name
          localized_name = "jeder"

          Group[:everyone].update!(name: localized_name)

          category_with_no_permissions = Fabricate(:category, user: admin)
          category_with_no_permissions.category_groups.destroy_all

          put "/categories/#{category_with_no_permissions.id}.json",
              params: {
                name: category_with_no_permissions.name,
                color: category_with_no_permissions.color,
                text_color: category_with_no_permissions.text_color,
                slug: category_with_no_permissions.slug,
                permissions: {
                  localized_name => CategoryGroup.permission_types[:full],
                },
              }

          expect(response.status).to eq(200)

          expect(
            UserHistory.exists?(
              action: UserHistory.actions[:change_category_settings],
              category_id: category_with_no_permissions.id,
              subject: "permissions",
            ),
          ).to eq(false)
        ensure
          Group[:everyone].update!(name: original_name)
        end

        it "logs the first group grant on a private category with an empty previous audience" do
          category.update!(permissions: {})
          permissions = { Group[:staff].name => CategoryGroup.permission_types[:readonly] }

          put "/categories/#{category.id}.json", params: { permissions: }, as: :json

          expect(response.status).to eq(200)
          history = UserHistory.find_by!(category_id: category.id, subject: "permissions")
          expect(history.previous_value).to eq({}.to_json)
          expect(history.new_value).to eq(permissions.to_json)
        end

        it "updates per-category settings correctly" do
          category.require_topic_approval = false
          category.require_reply_approval = false

          category.navigate_to_first_post_after_read = false
          category.save!

          put "/categories/#{category.id}.json",
              params: {
                name: category.name,
                color: category.color,
                text_color: category.text_color,
                navigate_to_first_post_after_read: true,
                category_setting_attributes: {
                  require_reply_approval: true,
                  require_topic_approval: true,
                  num_auto_bump_daily: 10,
                },
              }

          category.reload
          expect(category.require_topic_approval?).to eq(true)
          expect(category.require_reply_approval?).to eq(true)
          expect(category.num_auto_bump_daily).to eq(10)
          expect(category.navigate_to_first_post_after_read).to eq(true)
        end

        it "can remove required tag group" do
          SiteSetting.tagging_enabled = true
          category.update!(
            category_required_tag_groups: [
              CategoryRequiredTagGroup.new(tag_group: Fabricate(:tag_group)),
            ],
          )
          put "/categories/#{category.id}.json",
              params: {
                name: category.name,
                color: category.color,
                text_color: category.text_color,
                allow_global_tags: "false",
                min_tags_from_required_group: 1,
                required_tag_groups: [],
              }

          expect(response.status).to eq(200)
          category.reload
          expect(category.category_required_tag_groups).to be_empty
        end

        it "preloads user fields including has_children" do
          Fabricate(:category, parent_category: category)

          put "/categories/#{category.id}.json", params: { default_list_filter: "none" }
          expect(response.status).to eq(200)
          cat_json = response.parsed_body["category"]
          expect(cat_json["has_children"]).to eq(true)
          expect(cat_json["subcategory_count"]).to eq(1)
        end

        it "returns has_children false when category has no children" do
          put "/categories/#{category.id}.json", params: { default_list_filter: "all" }

          expect(response.status).to eq(200)
          cat_json = response.parsed_body["category"]
          expect(cat_json["has_children"]).to eq(false)
          expect(cat_json["subcategory_count"]).to eq(nil)
        end

        context "with appearance settings set" do
          before do
            category.update!(
              sort_order: "likes",
              sort_ascending: true,
              default_view: "top",
              default_top_period: "weekly",
              default_list_filter: "none",
            )
          end

          it "resets the appearance settings that are sent as null" do
            put "/categories/#{category.id}.json",
                params: {
                  sort_order: nil,
                  sort_ascending: nil,
                  default_view: nil,
                  default_top_period: nil,
                  default_list_filter: nil,
                },
                as: :json

            expect(response.status).to eq(200)
            category.reload
            expect(category.sort_order).to eq(nil)
            expect(category.sort_ascending).to eq(nil)
            expect(category.default_view).to eq(nil)
            expect(category.default_top_period).to eq(nil)
            expect(category.default_list_filter).to eq(nil)
          end

          it "keeps the appearance settings that are not sent at all" do
            put "/categories/#{category.id}.json", params: { name: "hello" }, as: :json

            expect(response.status).to eq(200)
            category.reload
            expect(category.name).to eq("hello")
            expect(category.sort_order).to eq("likes")
            expect(category.sort_ascending).to eq(true)
            expect(category.default_view).to eq("top")
            expect(category.default_top_period).to eq("weekly")
            expect(category.default_list_filter).to eq("none")
          end
        end

        it "does not update other fields" do
          SiteSetting.tagging_enabled = true
          tag_group_1 = Fabricate(:tag_group)
          tag_group_2 = Fabricate(:tag_group)

          category.update!(
            allowed_tags: %w[hello world],
            allowed_tag_groups: [tag_group_1.name],
            category_required_tag_groups: [CategoryRequiredTagGroup.new(tag_group: tag_group_2)],
            custom_fields: {
              field_1: "hello",
              field_2: "hello",
            },
          )

          put "/categories/#{category.id}.json"
          expect(response.status).to eq(200)
          category.reload
          expect(category.tags.pluck(:name)).to contain_exactly("hello", "world")
          expect(category.tag_groups.pluck(:name)).to contain_exactly(tag_group_1.name)
          expect(category.category_required_tag_groups.first.tag_group).to eq(tag_group_2)
          expect(category.custom_fields).to eq({ "field_1" => "hello", "field_2" => "hello" })

          put "/categories/#{category.id}.json",
              params: {
                allowed_tags: [],
                custom_fields: {
                  field_1: nil,
                },
              }
          expect(response.status).to eq(200)
          category.reload
          expect(category.tags).to be_blank
          expect(category.tag_groups.pluck(:name)).to contain_exactly(tag_group_1.name)
          expect(category.category_required_tag_groups.first.tag_group).to eq(tag_group_2)
          expect(category.custom_fields).to eq({ "field_2" => "hello" })

          put "/categories/#{category.id}.json",
              params: {
                allowed_tags: [],
                allowed_tag_groups: [],
                required_tag_groups: [],
                custom_fields: {
                  field_1: "hi",
                  field_2: nil,
                },
              }
          expect(response.status).to eq(200)
          category.reload
          expect(category.tags).to be_blank
          expect(category.tag_groups).to be_blank
          expect(category.category_required_tag_groups).to eq([])
          expect(category.custom_fields).to eq({ "field_1" => "hi" })
          expect(category.form_template_ids.count).to eq(0)
        end

        it "persists boolean false for custom fields" do
          put "/categories/#{category.id}.json",
              params: { custom_fields: { bool_field: false } }.to_json,
              headers: {
                "CONTENT_TYPE" => "application/json",
              }
          expect(response.status).to eq(200)
          expect(category.reload.custom_fields).to have_key("bool_field")
        end

        it "doesn't set category moderation groups if the enable_category_group_moderation setting is false" do
          SiteSetting.enable_category_group_moderation = false

          put "/categories/#{category.id}.json", params: { moderating_group_ids: [mod_group_1.id] }
          expect(response.status).to eq(200)
          expect(category.reload.moderating_groups).to be_blank
        end

        it "sets category moderation groups if the enable_category_group_moderation setting is true" do
          SiteSetting.enable_category_group_moderation = true

          put "/categories/#{category.id}.json", params: { moderating_group_ids: [mod_group_1.id] }
          expect(response.status).to eq(200)
          expect(category.reload.moderating_groups).to contain_exactly(mod_group_1)
        end

        it "removes category moderation groups and adds groups according to the moderating_group_ids param" do
          SiteSetting.enable_category_group_moderation = true

          category.update!(moderating_group_ids: [mod_group_2.id])
          expect(category.reload.moderating_groups).to contain_exactly(mod_group_2)

          put "/categories/#{category.id}.json",
              params: {
                moderating_group_ids: [mod_group_1.id, mod_group_3.id],
              }
          expect(response.status).to eq(200)
          expect(category.reload.moderating_groups).to contain_exactly(mod_group_1, mod_group_3)
        end

        it "can remove all category moderation groups" do
          SiteSetting.enable_category_group_moderation = true

          category.update!(moderating_group_ids: [mod_group_2.id, mod_group_1.id])
          expect(category.reload.moderating_groups).to contain_exactly(mod_group_2, mod_group_1)

          put "/categories/#{category.id}.json", params: { moderating_group_ids: [] }
          expect(response.status).to eq(200)
          expect(category.reload.moderating_groups).to be_blank
        end

        it "sets topic_posting_review_mode to everyone" do
          put "/categories/#{category.id}.json",
              params: {
                category_setting_attributes: {
                  topic_posting_review_mode: "everyone",
                },
              }
          expect(response.status).to eq(200)
          category.reload
          expect(category.category_setting.topic_posting_review_mode).to eq("everyone")
        end

        it "sets topic_posting_review_mode to everyone_except with group IDs" do
          put "/categories/#{category.id}.json",
              params: {
                category_setting_attributes: {
                  topic_posting_review_mode: "everyone_except",
                },
                topic_posting_review_group_ids: [mod_group_1.id, mod_group_2.id],
              }
          expect(response.status).to eq(200)
          category.reload
          expect(category.category_setting.topic_posting_review_mode).to eq("everyone_except")
          expect(category.topic_posting_review_group_ids).to contain_exactly(
            mod_group_1.id,
            mod_group_2.id,
          )
        end

        it "sets reply_posting_review_mode to no_one_except with group IDs" do
          put "/categories/#{category.id}.json",
              params: {
                category_setting_attributes: {
                  reply_posting_review_mode: "no_one_except",
                },
                reply_posting_review_group_ids: [mod_group_3.id],
              }
          expect(response.status).to eq(200)
          category.reload
          expect(category.category_setting.reply_posting_review_mode).to eq("no_one_except")
          expect(category.reply_posting_review_group_ids).to contain_exactly(mod_group_3.id)
        end

        it "returns 422 for invalid posting review modes" do
          %w[topic_posting_review_mode reply_posting_review_mode].each do |review_mode|
            expect do
              put "/categories/#{category.id}.json",
                  params: {
                    category_setting_attributes: {
                      review_mode => "invalid",
                    },
                  }
            end.not_to raise_error

            expect(response).to have_http_status(:unprocessable_entity)
            expect(response.parsed_body["errors"].join(" ").downcase).to include(
              review_mode.humanize.downcase,
              "is not included in the list",
            )
            expect(category.reload.category_setting.public_send(review_mode)).to eq("no_one")
          end
        end

        it "can correctly convert blank strings to appropriate null values" do
          put "/categories/#{category.id}.json", params: { email_in: "", minimum_required_tags: "" }
          expect(response.status).to eq(200)
          expect(category.reload.email_in).to be_nil
          expect(category.reload.minimum_required_tags).to eq(0)
        end

        it "can correctly convert explicit nulls to appropriate null values" do
          category.update!(email_in: "ted@discourse.org", minimum_required_tags: 5)

          put "/categories/#{category.id}.json",
              params: {
                email_in: nil,
                minimum_required_tags: nil,
              },
              as: :json

          expect(response.status).to eq(200)
          expect(category.reload.email_in).to be_nil
          expect(category.reload.minimum_required_tags).to eq(0)
        end

        it "does not convert params when their key isn't present" do
          category.update!(email_in: "ted@discourse.org", minimum_required_tags: 5)

          put "/categories/#{category.id}.json", params: {}

          expect(response.status).to eq(200)
          expect(category.reload.email_in).to eq("ted@discourse.org")
          expect(category.reload.minimum_required_tags).to eq(5)
        end

        context "when category_type_site_settings are provided" do
          it "can set site_settings for the category type when they match the schema" do
            Categories::Types::Discussion.stubs(:configuration_schema).returns(
              { site_settings: { max_category_nesting: 2 } },
            )
            put "/categories/#{category.id}.json",
                params: {
                  category_type_site_settings: {
                    "max_category_nesting" => 3,
                  },
                }

            expect(response.status).to eq(200)
            expect(SiteSetting.max_category_nesting).to eq(3)
          end

          it "does not set the schema value for site settings when overrides are not provided" do
            SiteSetting.max_category_nesting = 3
            Categories::Types::Discussion.stubs(:configuration_schema).returns(
              { site_settings: { max_category_nesting: 2 } },
            )
            put "/categories/#{category.id}.json", params: {}

            expect(response.status).to eq(200)
            expect(SiteSetting.max_category_nesting).to eq(3)
          end
        end

        it "updates locale when content_localization_enabled" do
          SiteSetting.content_localization_enabled = true

          put "/categories/#{category.id}.json", params: { locale: "ja" }
          expect(response.status).to eq(200)
          expect(category.reload.locale).to eq("ja")
        end

        it "does not update locale when content_localization_enabled is false" do
          SiteSetting.content_localization_enabled = false

          put "/categories/#{category.id}.json", params: { locale: "ja" }
          expect(response.status).to eq(200)
          expect(category.reload.locale).to be_nil
        end

        context "when adding category_types that enable plugins" do
          let(:test_type_class) do
            Class.new(Categories::Types::Base) do
              type_id :test_plugin_type

              def self.enable_plugin
              end

              def self.plugin_enabled?
                false
              end

              def self.category_matches?(category)
                false
              end

              def self.find_matches
                Category.none
              end

              def self.configure_category(category, guardian:, configuration_values: {})
              end

              def self.unconfigure_category(category, guardian:)
              end
            end
          end

          before do
            plugin = Plugin::Instance.new
            plugin.stubs(:humanized_name).returns("Test")
            Discourse.plugins_by_name["discourse-test-plugin"] = plugin
            Categories::TypeRegistry.register(
              test_type_class,
              plugin_identifier: "discourse-test-plugin",
            )
          end

          after do
            Discourse.plugins_by_name.delete("discourse-test-plugin")
            Categories::TypeRegistry.reset!
          end

          it "returns 422 when a moderator tries to add a plugin-enabling type" do
            sign_in(Fabricate(:moderator))
            SiteSetting.moderators_manage_categories = true

            put "/categories/#{category.id}.json", params: { category_types: %w[test_plugin_type] }

            expect(response.status).to eq(422)
            expect(response.parsed_body["errors"]).to include(
              I18n.t(
                "category_types.requires_plugin",
                type_name: "Test plugin type",
                plugin_name: "Test",
              ),
            )
          end

          it "allows an admin to add a plugin-enabling type" do
            put "/categories/#{category.id}.json", params: { category_types: %w[test_plugin_type] }

            expect(response.status).to eq(200)
          end
        end
      end
    end

    describe "plugin category parameters" do
      let(:plugin_instance) { Plugin::Instance.new.tap { |p| p.stubs(:enabled?).returns(true) } }
      let(:callback) do
        Proc.new do |category, value|
          @callback_category = category
          @callback_value = value
        end
      end

      before { sign_in(admin) }

      after { DiscoursePluginRegistry.reset_register!(:category_update_param_with_callback) }

      it "processes plugin parameters when plugin is enabled" do
        plugin_instance.register_category_update_param_with_callback(:test_param, &callback)

        put "/categories/#{category.id}.json",
            params: {
              name: category.name,
              color: category.color,
              test_param: "test_value",
            }

        expect(response.status).to eq(200)
        expect(@callback_category.id).to eq(category.id)
        expect(@callback_value).to eq("test_value")
      end

      it "ignores plugin parameters when plugin is disabled" do
        plugin_instance.register_category_update_param_with_callback(:test_param, &callback)
        plugin_instance.stubs(:enabled?).returns(false)

        put "/categories/#{category.id}.json",
            params: {
              name: category.name,
              color: category.color,
              test_param: "test_value",
            }

        expect(response.status).to eq(200)
        expect(@callback_category).to eq(nil)
        expect(@callback_value).to eq(nil)
      end

      it "safely handles when attribute is absent" do
        plugin_instance.register_category_update_param_with_callback(:test_param, &callback)

        put "/categories/#{category.id}.json", params: {}

        expect(response.status).to eq(200)
      end

      it "rolls back category update if plugin callback fails" do
        original_name = category.name
        plugin_instance.register_category_update_param_with_callback(:test_param) do |_|
          raise "Plugin callback error"
        end

        put "/categories/#{category.id}.json", params: { test_param: 1 }

        expect(response.status).to eq(500)
        category.reload
        expect(category.name).to eq(original_name)
      end
    end
  end

  describe "#update moderation ACL" do
    fab!(:admin)
    fab!(:moderator)
    fab!(:user)
    fab!(:group)
    fab!(:category)

    let(:acl) do
      [
        { type: "group", id: group.id, permission: "moderate" },
        { type: "user", id: user.id, permission: "manage_private_spaces" },
      ]
    end

    def put_category(extra = {})
      put "/categories/#{category.id}.json", params: { name: "Renamed" }.merge(extra), as: :json
    end

    before { SiteSetting.enable_category_moderation_acl = true }

    it "passes apply_to_children through to the ACL" do
      sign_in(admin)
      child = Fabricate(:category, parent_category: category)

      put_category(acl: [acl.first.merge(apply_to_children: true)])

      expect(response.status).to eq(200)
      expect(user.guardian.has_acl_permission?(child, "moderate")).to eq(false)
      group.add(user)
      expect(user.reload.guardian.has_acl_permission?(child, "moderate")).to eq(true)
    end

    it "leaves the ACL unchanged when acl is omitted" do
      sign_in(admin)
      put_category(acl:)
      expect { put_category(name: "Again") }.not_to change {
        category.reload.permission_acl.permission_lookup
      }

      expect(response.status).to eq(200)
      expect(category.reload.name).to eq("Again")
    end

    it "does not let a non-admin category editor change the ACL" do
      sign_in(moderator)
      Guardian.any_instance.stubs(:can_edit_category?).returns(true)

      expect { put_category(acl:) }.not_to change { AccessControlList.count }

      expect(response.status).to eq(403)
      expect(category.reload.name).not_to eq("Renamed")
    end

    context "when signed in as an admin" do
      before { sign_in(admin) }

      it "saves the category and the ACL" do
        put_category(acl:)

        expect(response.status).to eq(200)
        expect(response.parsed_body.dig("category", "name")).to eq("Renamed")
        expect(category.reload.name).to eq("Renamed")
        expect(category.permission_acl.permission_group_ids("moderate")).to eq([group.id])
      end

      it "keeps the mandatory admins grant when the submitted ACL is empty" do
        put_category(acl:)
        put_category(acl: [])

        expect(response.status).to eq(200)
        expect(category.reload.permission_acl.permission_group_ids("moderate")).to be_empty
        expect(response.parsed_body.dig("category", "acl")).to contain_exactly(
          a_hash_including(
            "type" => "group",
            "id" => Group::AUTO_GROUPS[:admins],
            "permission" => "manage_private_spaces",
            "mandatory" => true,
          ),
        )
      end

      it "rejects owner changes" do
        expect { put_category(owner_user_ids: [user.id]) }.not_to change { AccessControlList.count }

        expect(response.status).to eq(400)
        expect(category.reload.name).not_to eq("Renamed")
      end

      it "rejects malformed ACL values" do
        put_category(acl: "everyone")

        expect(response.status).to eq(400)
        expect(category.reload.name).not_to eq("Renamed")
      end

      it "rejects duplicate grantees" do
        put_category(acl: [acl.first, acl.first])

        expect(response.status).to eq(422)
      end

      it "rejects a conflicting admins grant before moving or renaming the category" do
        category.update!(position: 3)
        original_name = category.name

        put_category(
          position: 0,
          acl: [{ type: "group", id: Group::AUTO_GROUPS[:admins], permission: "moderate" }],
        )

        expect(response.status).to eq(422)
        expect(response.parsed_body.fetch("errors")).to include(
          a_string_including("manage_private_spaces"),
        )
        expect(category.reload.position).to eq(3)
        expect(category.name).to eq(original_name)
        expect(category.access_control_lists).to be_empty
      end

      it "returns the category errors when the ordinary save fails" do
        put_category(acl:, name: "")

        expect(response.status).to eq(422)
        expect(category.reload.name).not_to eq("")
      end

      it "does not save the category when the ACL is rejected" do
        put_category(acl: [{ type: "user", id: -1, permission: "moderate" }])

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to eq(
          [I18n.t("categories.moderation_acl.update_failed")],
        )
        expect(category.reload.name).not_to eq("Renamed")
      end
    end
  end

  describe "moderation ACL readback" do
    fab!(:admin)
    fab!(:user)
    fab!(:group)
    fab!(:category)

    before do
      SiteSetting.enable_category_moderation_acl = true
      AccessControlList::Apply.call(
        guardian: admin.guardian,
        params: {
          acl_target_type: "Category",
          acl_target_id: category.id,
          acl_entries: [
            { type: :group, id: group.id, permission: "moderate", apply_to_children: true },
            { type: :user, id: user.id, permission: "manage_private_spaces" },
          ],
          source: "core",
          initial_owner_user_id: Discourse::SYSTEM_USER_ID,
        },
      )
    end

    def readback
      response.parsed_body.dig("category", "acl")
    end

    it "round trips mixed grants at the mandatory level even with a stored conflicting grant" do
      category
        .access_control_lists
        .find_by!(permission: "moderate")
        .update!(allowed_group_ids: [group.id, Group::AUTO_GROUPS[:admins]])
      sign_in(admin)
      get "/c/#{category.id}/show.json"

      expect(response.status).to eq(200)
      entries = readback
      grants = entries.map { |entry| entry.slice("type", "id", "permission", "apply_to_children") }
      expect(grants).to contain_exactly(
        {
          "type" => "group",
          "id" => Group::AUTO_GROUPS[:admins],
          "permission" => "manage_private_spaces",
        },
        {
          "type" => "group",
          "id" => group.id,
          "permission" => "moderate",
          "apply_to_children" => true,
        },
        { "type" => "user", "id" => user.id, "permission" => "manage_private_spaces" },
      )

      put "/categories/#{category.id}.json", params: { acl: entries }, as: :json

      expect(response.status).to eq(200)
      expect(readback).to match_array(entries)
      expect(category.reload.permission_acl.permission_group_ids("moderate")).to eq([group.id])
    end

    it "is also returned by the update response" do
      sign_in(admin)
      put "/categories/#{category.id}.json", params: { name: "Renamed" }, as: :json

      expect(response.status).to eq(200)
      expect(readback.size).to eq(3)
    end

    it "is omitted for non-admins" do
      sign_in(Fabricate(:moderator))
      get "/c/#{category.id}/show.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["category"]).not_to have_key("acl")
    end

    it "is omitted when the feature is disabled" do
      SiteSetting.enable_category_moderation_acl = false
      sign_in(admin)
      get "/c/#{category.id}/show.json"

      expect(response.parsed_body["category"]).not_to have_key("acl")
    end

    it "is returned by find_by_slug and find only when requested by an admin" do
      sign_in(admin)

      get "/c/#{category.slug}/find_by_slug.json"
      expect(response.parsed_body["category"]).not_to have_key("acl")
      get "/c/#{category.slug}/find_by_slug.json", params: { include_acl: true }
      expect(readback.size).to eq(3)

      get "/categories/find.json", params: { slug_path: category.slug, include_permissions: true }
      expect(response.parsed_body["categories"].last).not_to have_key("acl")
      get "/categories/find.json",
          params: {
            slug_path: category.slug,
            include_permissions: true,
            include_acl: true,
          }
      expect(response.parsed_body["categories"].last["acl"].size).to eq(3)

      sign_in(Fabricate(:moderator))
      get "/c/#{category.slug}/find_by_slug.json", params: { include_acl: true }
      expect(response.parsed_body["category"]).not_to have_key("acl")
    end

    it "is limited to the requested category when reading with ancestors" do
      child = Fabricate(:category, parent_category: category)
      sign_in(admin)
      get "/categories/find.json",
          params: {
            slug_path: "#{category.slug}/#{child.slug}",
            include_permissions: true,
            include_acl: true,
          }

      by_id = response.parsed_body["categories"].index_by { |c| c["id"] }
      expect(by_id[category.id]).not_to have_key("acl")
      expect(by_id[child.id]).to have_key("acl")
    end

    it "is excluded from list serialization" do
      sign_in(admin)
      get "/categories.json"

      categories = response.parsed_body.dig("category_list", "categories")
      expect(categories).to be_present
      expect(categories.flat_map(&:keys)).not_to include("acl")
    end
  end

  describe "#update as a scoped manager" do
    fab!(:actor, :user)
    fab!(:parent, :category)
    fab!(:child) { Fabricate(:category_with_definition, parent_category: parent, name: "Before") }
    fab!(:outside) { Fabricate(:category, name: "Outside") }
    fab!(:group)
    fab!(:other_group, :group)

    let(:url) { "/categories/#{child.id}.json" }
    let(:params) do
      {
        name: "After",
        description: "A new description",
        color: "00ff00",
        text_color: "000000",
        topic_template: "Template body",
        search_priority: Searchable::PRIORITIES[:high],
      }
    end

    before { SiteSetting.enable_category_moderation_acl = true }

    def grant(category, permission, user: actor, cascade: true)
      AccessControlList::Apply.call(
        guardian: Fabricate(:admin).guardian,
        params: {
          acl_target_type: "Category",
          acl_target_id: category.id,
          acl_entries: [{ type: :user, id: user.id, permission:, apply_to_children: cascade }],
          source: "core",
          initial_owner_user_id: Discourse::SYSTEM_USER_ID,
        },
      )
    end

    def unchanged?(category, **expected)
      expect(category.reload).to have_attributes(**expected)
    end

    context "with a cascading manage grant" do
      before do
        grant(parent, Category::ACL_PERMISSIONS.manage_private_spaces)
        sign_in(actor)
      end

      it "saves the ordinary settings with the normal side effects" do
        expect { put url, params: }.to change { UserHistory.where(category_id: child.id).count }

        expect(response.status).to eq(200)
        expect(response.parsed_body.dig("category", "name")).to eq("After")
        expect(child.reload).to have_attributes(
          name: "After",
          color: "00ff00",
          text_color: "000000",
          topic_template: "Template body",
          search_priority: Searchable::PRIORITIES[:high],
          parent_category_id: parent.id,
        )
        expect(child.topic.first_post.reload.raw).to eq("A new description")
      end

      it "edits the explicitly granted top-level category" do
        put "/categories/#{parent.id}.json", params: { name: "Renamed parent" }

        expect(response.status).to eq(200)
        expect(parent.reload.name).to eq("Renamed parent")
      end

      it "rejects invalid values without saving" do
        put url, params: params.merge(color: "not-a-color")

        expect(response.status).to eq(422)
        unchanged?(child, name: "Before")
      end

      it "rejects everything outside the allowlist and changes nothing" do
        {
          parent_category_id: outside.id,
          position: 1,
          custom_fields: {
            a: "b",
          },
          category_setting_attributes: {
            require_topic_approval: true,
          },
          category_types: ["discussion"],
          acl: [{ type: "user", id: actor.id, permission: "moderate" }],
          owner_user_ids: [actor.id],
          moderating_group_ids: [group.id],
          email_in: "a@example.com",
          uploaded_logo_id: 1,
          allowed_tags: ["tag"],
          form_template_ids: [1],
          unknown_field: "x",
        }.each do |key, value|
          put url, params: params.merge(key => value), as: :json

          expect(response.status).to eq(400), "expected #{key} to be rejected"
        end

        unchanged?(child, name: "Before", parent_category_id: parent.id, position: child.position)
        expect(UserHistory.where(category_id: child.id)).to be_empty
      end

      it "rejects a request without any allowlisted field" do
        put url, params: {}

        expect(response.status).to eq(400)
      end

      it "returns 403 for a category outside the grant" do
        put "/categories/#{outside.id}.json", params: params

        expect(response.status).to eq(403)
        unchanged?(outside, name: "Outside")
      end

      it "cannot delete the category" do
        delete "/categories/#{child.id}.json"

        expect(response.status).to eq(403)
        expect(Category.exists?(child.id)).to eq(true)
      end

      it "sees the group permission editor data and nothing staff-only" do
        get "/c/#{child.id}/show.json"

        category = response.parsed_body["category"]
        expect(category).to include("group_permissions", "permission_groups", "available_groups")
        expect(category).not_to include("email_in", "available_category_types", "acl")
      end

      context "with group permissions" do
        before do
          child.set_permissions(group.name => :full)
          child.save!
          parent.set_permissions(group.name => :full, other_group.name => :readonly)
          parent.save!
        end

        let(:full) { CategoryGroup.permission_types[:full] }
        let(:create_post) { CategoryGroup.permission_types[:create_post] }
        let(:readonly) { CategoryGroup.permission_types[:readonly] }

        def permissions_for(category)
          category.reload.category_groups.pluck(:group_id, :permission_type).to_h
        end

        it "changes native group permissions within the parent's groups" do
          put url,
              params: {
                permissions: {
                  group.name => create_post,
                  other_group.name => readonly,
                },
              },
              as: :json

          expect(response.status).to eq(200)
          expect(permissions_for(child)).to eq(group.id => create_post, other_group.id => readonly)
          expect(child.reload.read_restricted).to eq(true)
          expect(UserHistory.where(category_id: child.id).pluck(:subject)).to be_present
        end

        it "logs adding a group to a private child with no previous group grants" do
          child.update!(permissions: {})
          permissions = { group.name => readonly }

          put url, params: { permissions: }, as: :json

          expect(response.status).to eq(200)
          history = UserHistory.find_by!(category_id: child.id, subject: "permissions")
          expect(history.previous_value).to eq({}.to_json)
          expect(history.new_value).to eq(permissions.to_json)
        end

        it "only logs the changed setting when permissions are not submitted" do
          put url, params: { color: "00ff00" }, as: :json

          expect(response.status).to eq(200)
          expect(permissions_for(child)).to eq(group.id => full)
          expect(UserHistory.where(category_id: child.id).pluck(:subject)).to contain_exactly(
            "color",
          )
        end

        it "rejects groups the parent does not grant" do
          stranger = Fabricate(:group)

          put url, params: { permissions: { stranger.name => full } }, as: :json

          expect(response.status).to eq(422)
          expect(permissions_for(child)).to eq(group.id => full)
        end

        it "rejects unknown groups and malformed permissions" do
          [
            { "no_such_group" => 1 },
            { group.name => 9 },
            { group.name => "full" },
          ].each do |permissions|
            put url, params: { permissions: }, as: :json

            expect(response.status).to be_in([400, 422])
          end
          expect(permissions_for(child)).to eq(group.id => full)
        end

        it "keeps a private category private" do
          put url, params: { permissions: { Group[:everyone].name => full } }, as: :json

          expect(response.status).to eq(422)
          expect(child.reload.read_restricted).to eq(true)
          expect(permissions_for(child)).to eq(group.id => full)
        end

        it "does not open a private category to all members" do
          parent.set_permissions(
            group.name => :full,
            Group[:trust_level_0].name => :full,
            Group[:logged_in_users].name => :full,
          )
          parent.save!

          get "/c/#{child.id}/show.json"
          selectable_ids = response.parsed_body.dig("category", "permission_groups").pluck("id")
          expect(selectable_ids).to include(group.id)
          expect(
            selectable_ids &
              Group::AUTO_GROUPS.values_at(
                :everyone,
                :logged_in_users,
                :trust_level_0,
                :anonymous_users,
              ),
          ).to be_empty

          [Group[:trust_level_0].name, Group[:logged_in_users].name].each do |name|
            put url, params: { permissions: { group.name => full, name => full } }, as: :json

            expect(response.status).to eq(422)
          end
          expect(permissions_for(child)).to eq(group.id => full)
        end

        it "keeps a public category public" do
          public_child = Fabricate(:category_with_definition, parent_category: Fabricate(:category))
          grant(public_child.parent_category, Category::ACL_PERMISSIONS.manage_private_spaces)

          put "/categories/#{public_child.id}.json",
              params: {
                permissions: {
                  group.name => full,
                },
              },
              as: :json

          expect(response.status).to eq(422)
          expect(public_child.reload.read_restricted).to eq(false)
          expect(public_child.category_groups).to be_empty
        end

        it "can lower the everyone permission of a public category" do
          top = Fabricate(:category)
          grant(top, Category::ACL_PERMISSIONS.manage_private_spaces)

          put "/categories/#{top.id}.json",
              params: {
                permissions: {
                  Group[:everyone].name => create_post,
                },
              },
              as: :json

          expect(response.status).to eq(200)
          expect(top.reload.read_restricted).to eq(false)
          expect(permissions_for(top)).to eq(Group::AUTO_GROUPS[:everyone] => create_post)
        end

        it "carries over permissions of groups the actor cannot see" do
          hidden = Fabricate(:group, visibility_level: Group.visibility_levels[:owners])
          parent.set_permissions(group.name => :full, hidden.name => :full)
          parent.save!
          child.set_permissions(group.name => :full, hidden.name => :readonly)
          child.save!

          put url, params: { permissions: { group.name => create_post } }, as: :json

          expect(response.status).to eq(200)
          expect(permissions_for(child)).to eq(group.id => create_post, hidden.id => readonly)
        end

        it "cannot assign a group the actor cannot see" do
          hidden = Fabricate(:group, visibility_level: Group.visibility_levels[:owners])
          parent.set_permissions(group.name => :full, hidden.name => :full)
          parent.save!

          put url, params: { permissions: { group.name => full, hidden.name => full } }, as: :json

          expect(response.status).to eq(422)
          expect(permissions_for(child)).to eq(group.id => full)
        end
      end
    end

    context "with a moderate-only grant" do
      before do
        grant(parent, Category::ACL_PERMISSIONS.moderate)
        sign_in(actor)
      end

      it "is refused and changes nothing" do
        put url, params: params

        expect(response.status).to eq(403)
        unchanged?(child, name: "Before")
      end
    end

    context "with a grant that does not cascade" do
      before do
        grant(parent, Category::ACL_PERMISSIONS.manage_private_spaces, cascade: false)
        sign_in(actor)
      end

      it "edits the granted category but not its child" do
        put url, params: params
        expect(response.status).to eq(403)

        put "/categories/#{parent.id}.json", params: { name: "Granted" }
        expect(response.status).to eq(200)
      end
    end

    context "when the moderation ACL setting is off" do
      before do
        grant(parent, Category::ACL_PERMISSIONS.manage_private_spaces)
        SiteSetting.enable_category_moderation_acl = false
        sign_in(actor)
      end

      it "is refused" do
        put url, params: params

        expect(response.status).to eq(403)
      end
    end

    context "without any grant" do
      before { sign_in(actor) }

      it "is refused for a regular user" do
        put url, params: params

        expect(response.status).to eq(403)
      end
    end

    context "with staff" do
      it "keeps the regular editor for admins, with fields the managed path rejects" do
        sign_in(Fabricate(:admin))

        put url, params: params.merge(position: 5, email_in: "a@example.com")

        expect(response.status).to eq(200)
        expect(child.reload).to have_attributes(name: "After", email_in: "a@example.com")
      end

      it "keeps the regular editor for managing moderators" do
        SiteSetting.moderators_manage_categories = true
        sign_in(Fabricate(:moderator))

        put url, params: params.merge(slug: "moderated")

        expect(response.status).to eq(200)
        expect(child.reload.slug).to eq("moderated")
      end

      it "gives a moderator without edit rights no extra reach" do
        SiteSetting.moderators_manage_categories = false
        sign_in(Fabricate(:moderator))

        put url, params: params

        expect(response.status).to eq(403)
      end
    end
  end

  describe "#create_restricted_child" do
    fab!(:actor, :user)
    fab!(:other_user, :user)
    fab!(:parent, :category)
    fab!(:outside, :category)
    fab!(:group)
    fab!(:other_group, :group)

    let(:url) { "/categories/#{parent.id}/create_restricted_child.json" }
    let(:params) { { name: "Delegated space", description: "Hello" } }

    before do
      SiteSetting.enable_category_moderation_acl = true
      SiteSetting.max_category_nesting = 3
    end

    def grant(category, permission, opt_in: true)
      AccessControlList::Apply.call(
        guardian: Fabricate(:admin).guardian,
        params: {
          acl_target_type: "Category",
          acl_target_id: category.id,
          acl_entries: [{ type: :user, id: actor.id, permission:, apply_to_children: opt_in }],
          source: "core",
          initial_owner_user_id: Discourse::SYSTEM_USER_ID,
        },
      )
    end

    it "requires the user to be logged in" do
      post url, params: params

      expect(response.status).to eq(403)
    end

    it "allows an admin to create a restricted child through the mandatory grant" do
      sign_in(Fabricate(:admin))

      expect { post url, params: }.to change { Category.count }.by(1)
      expect(response.status).to eq(201)
    end

    context "with a cascading manage grant on a public parent" do
      before do
        grant(parent, Category::ACL_PERMISSIONS.manage_private_spaces)
        sign_in(actor)
      end

      it "creates a restricted child and responds with the serialized category" do
        expect { post url, params: }.to change { Category.count }.by(1)

        expect(response.status).to eq(201)
        child = Category.find(response.parsed_body.dig("category", "id"))
        expect(response.parsed_body["category"]["name"]).to eq("Delegated space")
        expect(child).to have_attributes(
          parent_category_id: parent.id,
          read_restricted: true,
          user_id: actor.id,
        )
        expect(child.category_groups).to be_empty
      end

      it "serializes the new category for the creator immediately" do
        post url, params: params

        expect(response.status).to eq(201)
        category = response.parsed_body["category"]
        expect(category["can_manage_private_space"]).to eq(true)
        expect(category["can_edit"]).to be_falsey
        expect(category["permission"]).to eq(CategoryGroup.permission_types[:full])
      end

      it "rejects a malformed access_group_id with a 400 and creates nothing" do
        %w[12abc 1.9 0 -1].each do |bad|
          expect { post url, params: params.merge(access_group_id: bad) }.not_to change {
            Category.count
          }
          expect(response.status).to eq(400)
        end
      end

      it "ignores extra permission, ownership and setting fields" do
        post url,
             params:
               params.merge(
                 permissions: {
                   "everyone" => "1",
                 },
                 parent_category_id: outside.id,
                 user_id: other_user.id,
                 read_restricted: "false",
                 slug: "hijacked",
               )

        expect(response.status).to eq(201)
        child = Category.find(response.parsed_body.dig("category", "id"))
        expect(child).to have_attributes(
          parent_category_id: parent.id,
          read_restricted: true,
          user_id: actor.id,
        )
        expect(child.slug).not_to eq("hijacked")
        expect(child.category_groups).to be_empty
        expect(Guardian.new(other_user).can_see_category?(child)).to eq(false)
      end

      it "rejects a group selection under a public parent" do
        expect { post url, params: params.merge(access_group_id: group.id) }.not_to change {
          Category.count
        }

        expect(response.status).to eq(400)
      end

      it "returns a validation failure for an invalid name" do
        expect { post url, params: { name: "a" * 100 } }.not_to change { Category.count }

        expect(response.status).to eq(422)
      end

      it "returns the save validation message for a duplicate name" do
        Fabricate(:category, name: "Delegated space", parent_category: parent)

        expect { post url, params: }.not_to change { Category.count }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to eq(["Category Name has already been taken"])
      end

      it "requires a name" do
        expect { post url, params: { description: "x" } }.not_to change { Category.count }

        expect(response.status).to eq(400)
      end
    end

    context "with a restricted parent" do
      before do
        grant(parent, Category::ACL_PERMISSIONS.manage_private_spaces)
        parent.set_permissions(group.id => :readonly, other_group.id => :full)
        parent.save!
        sign_in(actor)
      end

      it "exposes the UI hint and eligible groups to the manager only" do
        get "/c/#{parent.id}/show.json"

        category = response.parsed_body["category"]
        expect(category["can_manage_private_space"]).to eq(true)
        expect(category["can_create_private_subcategory"]).to eq(true)
        expect(category["restricted_child_access_groups"].map { |g| g["id"] }).to contain_exactly(
          group.id,
          other_group.id,
        )

        group.add(other_user)
        sign_in(other_user)
        get "/c/#{parent.id}/show.json"
        expect(response.parsed_body["category"]).not_to have_key("can_manage_private_space")
        expect(response.parsed_body["category"]).not_to have_key("restricted_child_access_groups")
      end

      it "keeps management but not the creation hint for a grant that does not propagate" do
        grant(parent, Category::ACL_PERMISSIONS.manage_private_spaces, opt_in: false)

        get "/c/#{parent.id}/show.json"

        category = response.parsed_body["category"]
        expect(category["can_manage_private_space"]).to eq(true)
        expect(category).not_to have_key("can_create_private_subcategory")
      end

      it "grants only the selected parent group at the parent's level" do
        expect { post url, params: params.merge(access_group_id: group.id) }.to change {
          Category.count
        }.by(1).and not_change { GroupUser.count }

        expect(response.status).to eq(201)
        child = Category.find(response.parsed_body.dig("category", "id"))
        expect(child.category_groups.pluck(:group_id, :permission_type)).to eq(
          [[group.id, CategoryGroup.permission_types[:readonly]]],
        )
      end

      it "rejects groups the parent does not grant without leaking details" do
        ungranted = Fabricate(:group)
        missing = Group.maximum(:id) + 100

        [ungranted.id, missing, Group::AUTO_GROUPS[:everyone]].each do |id|
          expect { post url, params: params.merge(access_group_id: id) }.not_to change {
            Category.count
          }
          expect(response.status).to eq(400)
        end
      end

      it "does not let extra fields widen access beyond the selected group" do
        post url,
             params:
               params.merge(
                 access_group_id: group.id,
                 permissions: {
                   "everyone" => "1",
                   other_group.name => "1",
                 },
               )

        expect(response.status).to eq(201)
        child = Category.find(response.parsed_body.dig("category", "id"))
        expect(child.category_groups.pluck(:group_id)).to eq([group.id])
        expect(child.read_restricted).to eq(true)
      end
    end

    context "with denied callers" do
      it "forbids the lower tier even when it cascades" do
        grant(parent, Category::ACL_PERMISSIONS.moderate)
        sign_in(actor)

        expect { post url, params: }.not_to change { Category.count }
        expect(response.status).to eq(404)
      end

      it "denies a category outside the granted scope" do
        grant(parent, Category::ACL_PERMISSIONS.manage_private_spaces)
        sign_in(actor)

        expect {
          post "/categories/#{outside.id}/create_restricted_child.json", params:
        }.not_to change { Category.count }
        expect(response.status).to eq(404)
      end

      it "does not create a child for a non-cascading grant" do
        grant(parent, Category::ACL_PERMISSIONS.manage_private_spaces, opt_in: false)
        sign_in(actor)

        expect { post url, params: }.not_to change { Category.count }
        expect(response.status).to eq(422)
      end

      it "denies an unrelated user" do
        grant(parent, Category::ACL_PERMISSIONS.manage_private_spaces)
        sign_in(other_user)

        expect { post url, params: }.not_to change { Category.count }
        expect(response.status).to eq(404)
      end

      it "returns not found for a missing parent" do
        sign_in(actor)

        post "/categories/0/create_restricted_child.json", params: params

        expect(response.status).to eq(404)
      end
    end
  end

  describe "#update_slug" do
    it "requires the user to be logged in" do
      put "/category/category/slug.json"
      expect(response.status).to eq(403)
    end

    describe "logged in" do
      before { sign_in(admin) }

      it "rejects blank" do
        put "/category/#{category.id}/slug.json", params: { slug: "   " }
        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to eq(["Slug can't be blank"])
      end

      it "accepts valid custom slug" do
        put "/category/#{category.id}/slug.json", params: { slug: "valid-slug" }

        expect(response.status).to eq(200)
        expect(category.reload.slug).to eq("valid-slug")
      end

      it "accepts not well formed custom slug" do
        put "/category/#{category.id}/slug.json", params: { slug: " valid slug" }

        expect(response.status).to eq(200)
        expect(category.reload.slug).to eq("valid-slug")
      end

      it "accepts and sanitize custom slug when the slug generation method is not ascii" do
        SiteSetting.slug_generation_method = "none"
        put "/category/#{category.id}/slug.json", params: { slug: " another !_ slug @" }

        expect(response.status).to eq(200)
        expect(category.reload.slug).to eq("another-slug")
        SiteSetting.slug_generation_method = "ascii"
      end

      it "rejects invalid custom slug" do
        put "/category/#{category.id}/slug.json", params: { slug: "." }
        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to eq(["Slug is invalid"])
      end
    end
  end

  describe "#categories_and_topics" do
    fab!(:topics) { Fabricate.times(10, :topic, user: user) }

    it "works when SiteSetting.categories_topics is non-null" do
      SiteSetting.categories_topics = 5

      get "/categories_and_latest.json"
      expect(response.parsed_body["topic_list"]["topics"].size).to eq(5)
    end

    it "works when SiteSetting.categories_topics is null" do
      SiteSetting.categories_topics = 0

      get "/categories_and_latest.json"
      json = response.parsed_body

      category_list = json["category_list"]
      topic_list = json["topic_list"]

      expect(category_list["categories"].size).to eq(2) # 'Uncategorized' and category
      expect(topic_list["topics"].size).to eq(5)

      Fabricate(:category, parent_category: category)

      get "/categories_and_latest.json"
      json = response.parsed_body
      expect(json["category_list"]["categories"].size).to eq(2)
      expect(json["topic_list"]["topics"].size).to eq(5)

      Fabricate(:category)
      Fabricate(:category)

      get "/categories_and_latest.json"
      json = response.parsed_body
      expect(json["category_list"]["categories"].size).to eq(4)
      expect(json["topic_list"]["topics"].size).to eq(6)
    end

    it "does not show uncategorized unless allow_uncategorized_topics" do
      uncategorized = Category.find(SiteSetting.uncategorized_category_id)
      Fabricate(:topic, category: uncategorized)
      CategoryFeaturedTopic.feature_topics

      SiteSetting.allow_uncategorized_topics = false

      get "/categories_and_latest.json"
      expect(
        response.parsed_body["category_list"]["categories"].map { |x| x["id"] },
      ).not_to include(uncategorized.id)
    end

    it "includes more_topics_url in the response to /categories_and_latest" do
      SiteSetting.categories_topics = 5

      get "/categories_and_latest.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["topic_list"]["more_topics_url"]).to start_with("/latest")
    end

    it "includes more_topics_url in the response to /categories_and_top" do
      SiteSetting.categories_topics = 5

      Fabricate.times(
        10,
        :topic,
        user: user,
        category: category,
        like_count: 1000,
        posts_count: 100,
      )
      TopTopic.refresh!

      get "/categories_and_top.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["topic_list"]["more_topics_url"]).to start_with("/top")
    end

    it "includes more_topics_url in the response to /categories_and_hot" do
      SiteSetting.categories_topics = 5

      Fabricate.times(
        10,
        :topic,
        user: user,
        category: category,
        like_count: 1000,
        posts_count: 100,
      )
      TopicHotScore.update_scores

      get "/categories_and_hot.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["topic_list"]["more_topics_url"]).to start_with("/hot")
    end

    describe "Showing top topics from private categories" do
      it "returns the top topic from the private category when the user is a member" do
        SiteSetting.categories_topics = 5
        restricted_group = Fabricate(:group)
        private_cat = Fabricate(:private_category, group: restricted_group)
        private_topic = Fabricate(:topic, category: private_cat, like_count: 1000, posts_count: 100)
        TopTopic.refresh!
        restricted_group.add(user)
        sign_in(user)

        get "/categories_and_top.json"
        parsed_topic =
          response
            .parsed_body
            .dig("topic_list", "topics")
            .detect { |t| t.dig("id") == private_topic.id }

        expect(parsed_topic).to be_present
      end
    end

    describe "Showing hot topics from private categories" do
      it "returns the hot topic from the private category when the user is a member" do
        SiteSetting.categories_topics = 5
        restricted_group = Fabricate(:group)
        private_cat = Fabricate(:private_category, group: restricted_group)
        private_topic = Fabricate(:topic, category: private_cat, like_count: 1000, posts_count: 100)
        TopicHotScore.create!(topic_id: private_topic.id, score: 1.0)
        restricted_group.add(user)
        sign_in(user)

        get "/categories_and_hot.json"
        parsed_topic =
          response
            .parsed_body
            .dig("topic_list", "topics")
            .detect { |t| t.dig("id") == private_topic.id }

        expect(parsed_topic).to be_present
      end
    end

    it "only counts categories the user can see when calculating topics per page" do
      SiteSetting.categories_topics = 0
      restricted_group = Fabricate(:group)
      4.times { Fabricate(:private_category, group: restricted_group) }

      # anon sees 2 categories (uncategorized + category): 2 * 1.5 = 3, clamped to min 5
      get "/categories_and_latest.json"
      expect(response.parsed_body["topic_list"]["topics"].size).to eq(5)

      # member sees 6 categories (2 + 4 private): 6 * 1.5 = 9
      restricted_group.add(user)
      sign_in(user)
      get "/categories_and_latest.json"
      expect(response.parsed_body["topic_list"]["topics"].size).to eq(9)
    end

    it "enforces maximum cap on topics per page" do
      SiteSetting.categories_topics = 0
      5.times { Fabricate(:category) }

      # 7 categories (uncategorized + category + 5 new): 7 * 1.5 = 10, capped to max 7
      stub_const(CategoriesController, :MAX_CATEGORIES_TOPICS, 7) do
        sign_in(admin)
        get "/categories_and_latest.json"
        expect(response.parsed_body["topic_list"]["topics"].size).to eq(7)
      end
    end
  end

  describe "#convert_nested_replies" do
    let!(:topic) { Fabricate(:topic, category: category) }

    let(:url) { "/categories/#{category.id}/convert_nested_replies.json" }

    before do
      SiteSetting.nested_replies_enabled = true
      category.category_setting.update!(nested_replies_default: true)
    end

    it "requires the user to be logged in" do
      post url

      expect(response.status).to eq(403)
    end

    it "converts topics in the category to nested replies" do
      sign_in(admin)

      expect { post url }.to change { NestedTopic.where(topic: topic).count }.from(0).to(1)

      expect(response.status).to eq(200)
      expect(response.parsed_body["converted_topic_count"]).to eq(1)
      expect(response.parsed_body["nested_replies_conversion_completed"]).to eq(true)
      expect(category.reload.nested_replies_conversion_completed?).to eq(true)
    end

    it "does not allow users who cannot edit the category" do
      sign_in(user)

      post url

      expect(response.status).to eq(403)
      expect(NestedTopic.where(topic: topic).exists?).to eq(false)
    end

    it "returns not found for a missing category" do
      sign_in(admin)

      post "/categories/0/convert_nested_replies.json"

      expect(response.status).to eq(404)
    end
  end

  describe "#visible_groups" do
    fab!(:public_group) do
      Fabricate(:group, visibility_level: Group.visibility_levels[:public], name: "aaa")
    end
    fab!(:private_group) do
      Fabricate(:group, visibility_level: Group.visibility_levels[:staff], name: "bbb")
    end
    fab!(:user_only_group) do
      Fabricate(:group, visibility_level: Group.visibility_levels[:members], name: "ccc")
    end

    it "responds with 404 when id param is invalid" do
      get "/c/-9999/visible_groups.json"

      expect(response.status).to eq(404)
    end

    it "responds with 403 when category is restricted to the current user" do
      category.set_permissions(private_group.name => :full)
      category.save!

      get "/c/#{category.id}/visible_groups.json"

      expect(response.status).to eq(403)
    end

    it "returns the names of the groups that are visible to an admin" do
      sign_in(admin)

      category.set_permissions(
        private_group.name => :full,
        public_group.name => :full,
        user_only_group.name => :full,
      )

      category.save!

      get "/c/#{category.id}/visible_groups.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["groups"]).to eq(
        [public_group.name, private_group.name, user_only_group.name],
      )
    end

    it "returns the names of the groups that are visible to a user and excludes the everyone group" do
      private_group.add(user)
      sign_in(user)

      category.set_permissions(
        private_group.name => :full,
        public_group.name => :full,
        user_only_group.name => :full,
      )

      category.save!

      get "/c/#{category.id}/visible_groups.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["groups"]).to eq([public_group.name])
    end

    it "returns no groups if everyone can see it" do
      sign_in(user)

      category.set_permissions(
        "everyone" => :readonly,
        private_group.name => :full,
        public_group.name => :full,
        user_only_group.name => :full,
      )

      category.save!

      get "/c/#{category.id}/visible_groups.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["groups"]).to eq([])
    end
  end

  describe "#find" do
    fab!(:group)
    fab!(:category) { Fabricate(:category, name: "Foo") }
    fab!(:subcategory) { Fabricate(:category, name: "Foobar", parent_category: category) }

    context "with ids" do
      it "returns the categories" do
        get "/categories/find.json", params: { ids: [subcategory.id] }

        expect(response.parsed_body["categories"].map { |c| c["id"] }).to eq([subcategory.id])
      end

      it "preloads user-specific fields" do
        subcategory.update!(read_restricted: true)

        get "/categories/find.json", params: { ids: [category.id] }

        serialized = response.parsed_body["categories"].first
        expect(serialized["notification_level"]).to eq(CategoryUser.default_notification_level)
        expect(serialized["permission"]).to eq(nil)
        expect(serialized["has_children"]).to eq(false)
        expect(serialized["subcategory_count"]).to eq(nil)
      end

      it "does not return hidden category" do
        subcategory.update!(read_restricted: true)
        category.update!(read_restricted: true)

        get "/categories/find.json", params: { ids: [category.id] }

        expect(response.status).to eq(404)
      end

      it "does not perform N+1 queries when finding multiple categories" do
        form_template = Fabricate(:form_template)
        categories =
          3.times.map do |index|
            Fabricate(:category, name: "Find perf #{index}", form_template_ids: [form_template.id])
          end
        ids = categories.map(&:id)

        get "/categories/find.json", params: { ids: [ids.first], include_permissions: true }
        single_queries =
          track_sql_queries do
            get "/categories/find.json", params: { ids: [ids.first], include_permissions: true }
          end
        multi_queries =
          track_sql_queries do
            get "/categories/find.json", params: { ids: ids, include_permissions: true }
          end

        expect(response.status).to eq(200)
        expect(response.parsed_body["categories"].map { |cat| cat["id"] }).to contain_exactly(*ids)
        expect(multi_queries.length).to eq(single_queries.length)
      end
    end

    context "with slug path" do
      it "returns the category" do
        get "/categories/find.json",
            params: {
              slug_path_with_id: "#{category.slug}/#{category.id}",
            }

        expect(response.parsed_body["categories"].map { |c| c["id"] }).to eq([category.id])
      end

      it "returns the subcategory and ancestors" do
        get "/categories/find.json",
            params: {
              slug_path_with_id: "#{subcategory.slug}/#{subcategory.id}",
            }

        expect(response.parsed_body["categories"].map { |c| c["id"] }).to eq(
          [category.id, subcategory.id],
        )
      end

      it "does not return hidden category" do
        subcategory.update!(read_restricted: true)
        category.update!(read_restricted: true)

        get "/categories/find.json",
            params: {
              slug_path_with_id: "#{category.slug}/#{category.id}",
            }

        expect(response.status).to eq(403)
      end
    end

    it "returns user fields" do
      sign_in(admin)

      get "/categories/find.json", params: { slug_path_with_id: "#{category.slug}/#{category.id}" }

      category = response.parsed_body["categories"].first
      expect(category["notification_level"]).to eq(NotificationLevels.all[:regular])
      expect(category["permission"]).to eq(CategoryGroup.permission_types[:full])
      expect(category["has_children"]).to eq(true)
      expect(category["subcategory_count"]).to eq(1)
    end

    it "returns preloaded custom fields" do
      Site.preloaded_category_custom_fields << "bob"
      category.upsert_custom_fields("bob" => "marley")

      get "/categories/find.json", params: { slug_path_with_id: "#{category.slug}/#{category.id}" }

      expect(response.parsed_body["categories"].first["custom_fields"]).to eq("bob" => "marley")
    ensure
      Site.reset_preloaded_category_custom_fields
    end

    it "returns all custom fields when permissions are included" do
      Site.preloaded_category_custom_fields << "bob"
      category.upsert_custom_fields("bob" => "marley", "tosh" => "peter")

      get "/categories/find.json",
          params: {
            slug_path_with_id: "#{category.slug}/#{category.id}",
            include_permissions: true,
          }

      expect(response.parsed_body["categories"].first["custom_fields"]).to eq(
        "bob" => "marley",
        "tosh" => "peter",
      )
    ensure
      Site.reset_preloaded_category_custom_fields
    end

    context "with a read restricted child category" do
      before_all { subcategory.update!(read_restricted: true) }

      it "indicates to an admin that the category has a child" do
        sign_in(admin)

        get "/categories/find.json", params: { ids: [category.id] }
        category = response.parsed_body["categories"].first
        expect(category["has_children"]).to eq(true)
        expect(category["subcategory_count"]).to eq(1)
      end

      it "indicates to a normal user that the category has no child" do
        sign_in(user)

        get "/categories/find.json", params: { ids: [category.id] }
        category = response.parsed_body["categories"].first
        expect(category["has_children"]).to eq(false)
        expect(category["subcategory_count"]).to eq(nil)
      end
    end
  end

  describe "#search" do
    fab!(:category) { Fabricate(:category, name: "Foo") }
    fab!(:subcategory) { Fabricate(:category, name: "Foobar", parent_category: category) }
    fab!(:category2) { Fabricate(:category, name: "Notfoo") }

    before do
      SearchIndexer.enable
      [category, category2, subcategory].each { |c| SearchIndexer.index(c, force: true) }
    end

    it "does not generate N+1 queries" do
      # Set up custom fields
      Site.preloaded_category_custom_fields << "bob"
      category2.upsert_custom_fields("bob" => "marley")

      # Warm up caches
      post "/categories/search.json", params: { term: "Notfoo" }

      queries = track_sql_queries { post "/categories/search.json", params: { term: "Notfoo" } }

      expect(queries.length).to eq(6)

      expect(response.parsed_body["categories"].length).to eq(1)
      expect(response.parsed_body["categories"][0]["custom_fields"]).to eq("bob" => "marley")
    ensure
      Site.reset_preloaded_category_custom_fields
    end

    context "without include_ancestors" do
      it "doesn't return ancestors" do
        post "/categories/search.json", params: { term: "Notfoo" }

        expect(response.parsed_body).not_to have_key("ancestors")
      end
    end

    context "with include_ancestors=false" do
      it "returns ancestors" do
        post "/categories/search.json", params: { term: "Notfoo", include_ancestors: false }

        expect(response.parsed_body).not_to have_key("ancestors")
      end
    end

    context "with include_ancestors=true" do
      it "returns ancestors" do
        post "/categories/search.json", params: { term: "Notfoo", include_ancestors: true }

        expect(response.parsed_body).to have_key("ancestors")
      end
    end

    context "with term" do
      it "returns categories" do
        post "/categories/search.json", params: { term: "Foo" }

        expect(response.parsed_body["categories"].size).to eq(3)
        expect(response.parsed_body["categories"].map { |c| c["name"] }).to contain_exactly(
          "Foo",
          "Foobar",
          "Notfoo",
        )
      end

      it "matches categories with accented names using unaccented search term" do
        Fabricate(:category, name: "Éditions")

        post "/categories/search.json", params: { term: "editions" }

        expect(response.parsed_body["categories"].map { |c| c["name"] }).to include("Éditions")
      end

      it "matches categories with unaccented names using accented search term" do
        Fabricate(:category, name: "Editions")

        post "/categories/search.json", params: { term: "Éditions" }

        expect(response.parsed_body["categories"].map { |c| c["name"] }).to include("Editions")
      end

      it "matches an underscore literally" do
        Fabricate(:category, name: "a_b")
        Fabricate(:category, name: "axb")

        post "/categories/search.json", params: { term: "a_b" }

        expect(response.parsed_body["categories"].map { |c| c["name"] }).to contain_exactly("a_b")
      end

      it "matches a percent sign literally" do
        Fabricate(:category, name: "100% cotton")
        Fabricate(:category, name: "100 cotton")

        post "/categories/search.json", params: { term: "100%" }

        expect(response.parsed_body["categories"].map { |c| c["name"] }).to contain_exactly(
          "100% cotton",
        )
      end

      it "matches a fullwidth percent sign literally after normalizing it" do
        Fabricate(:category, name: "100% cotton")
        Fabricate(:category, name: "100 cotton")

        post "/categories/search.json", params: { term: "100％" }

        expect(response.parsed_body["categories"].map { |c| c["name"] }).to contain_exactly(
          "100% cotton",
        )
      end

      it "matches a fullwidth underscore literally after normalizing it" do
        Fabricate(:category, name: "a_b")
        Fabricate(:category, name: "axb")

        post "/categories/search.json", params: { term: "a＿b" }

        expect(response.parsed_body["categories"].map { |c| c["name"] }).to contain_exactly("a_b")
      end

      it "matches a backslash literally" do
        Fabricate(:category, name: "a\\b")
        Fabricate(:category, name: "ab")

        post "/categories/search.json", params: { term: "a\\b" }

        expect(response.parsed_body["categories"].map { |c| c["name"] }).to contain_exactly("a\\b")
      end

      it "limits the number of term words used in SQL filters" do
        long_term = 50.times.map { |index| "word#{index}" }.join(" ")

        queries = track_sql_queries { post "/categories/search.json", params: { term: long_term } }

        expect(response.status).to eq(200)

        category_search_queries =
          queries.select { |query| query.match?(/FROM "?categories"?/i) && query.match?(/ILIKE/i) }
        ilike_counts = category_search_queries.map { |query| query.scan(/\bILIKE\b/i).size }

        expect(ilike_counts).to be_present
        expect(ilike_counts.max).to be <= 25
      end

      it "limits the term length used in SQL filters" do
        long_term = "a" * 300

        queries = track_sql_queries { post "/categories/search.json", params: { term: long_term } }

        expect(response.status).to eq(200)
        expect(queries.join("\n")).not_to include(long_term)
      end
    end

    context "with parent_category_id" do
      it "returns categories" do
        post "/categories/search.json", params: { parent_category_id: category.id }

        expect(response.parsed_body["categories"].size).to eq(1)
        expect(response.parsed_body["categories"].map { |c| c["name"] }).to contain_exactly(
          "Foobar",
        )
      end

      it "can return only top-level categories" do
        post "/categories/search.json", params: { parent_category_id: -1 }

        expect(response.parsed_body["categories"].size).to eq(3)
        expect(response.parsed_body["categories"].map { |c| c["name"] }).to contain_exactly(
          "Uncategorized",
          "Foo",
          "Notfoo",
        )
      end
    end

    context "with include_uncategorized" do
      it "returns Uncategorized" do
        post "/categories/search.json", params: { include_uncategorized: true }

        expect(response.parsed_body["categories"].size).to eq(4)
        expect(response.parsed_body["categories"].map { |c| c["name"] }).to contain_exactly(
          "Uncategorized",
          "Foo",
          "Foobar",
          "Notfoo",
        )
      end

      it "does not return Uncategorized" do
        post "/categories/search.json", params: { include_uncategorized: false }

        expect(response.parsed_body["categories"].size).to eq(3)
        expect(response.parsed_body["categories"].map { |c| c["name"] }).to contain_exactly(
          "Foo",
          "Foobar",
          "Notfoo",
        )
      end
    end

    context "with select_category_ids" do
      it "returns categories" do
        post "/categories/search.json", params: { select_category_ids: [category.id] }

        expect(response.parsed_body["categories"].size).to eq(1)
        expect(response.parsed_body["categories"].map { |c| c["name"] }).to contain_exactly("Foo")
      end

      it "works with empty categories list" do
        post "/categories/search.json", params: { select_category_ids: [""] }

        expect(response.parsed_body["categories"].size).to eq(0)
      end
    end

    context "with reject_category_ids" do
      it "returns categories" do
        post "/categories/search.json", params: { reject_category_ids: [category2.id] }

        expect(response.parsed_body["categories"].size).to eq(3)
        expect(response.parsed_body["categories"].map { |c| c["name"] }).to contain_exactly(
          "Uncategorized",
          "Foo",
          "Foobar",
        )
      end

      it "works with empty categories list" do
        post "/categories/search.json", params: { reject_category_ids: [""] }

        expect(response.parsed_body["categories"].size).to eq(4)
        expect(response.parsed_body["categories"].map { |c| c["name"] }).to contain_exactly(
          "Uncategorized",
          "Foo",
          "Foobar",
          "Notfoo",
        )
      end
    end

    it "rejects more category ids than the limit, counting nested ids" do
      stub_const(CategoriesController, "MAX_CATEGORY_SEARCH_IDS", 2) do
        post "/categories/search.json",
             params: {
               reject_category_ids: [[category.id, category2.id, subcategory.id]],
             },
             as: :json
      end

      expect(response.status).to eq(400)
    end

    context "with include_subcategories" do
      it "returns categories" do
        post "/categories/search.json", params: { include_subcategories: false }

        expect(response.parsed_body["categories"].size).to eq(3)
        expect(response.parsed_body["categories"].map { |c| c["name"] }).to contain_exactly(
          "Uncategorized",
          "Foo",
          "Notfoo",
        )
      end

      it "returns categories and subcategories" do
        post "/categories/search.json", params: { include_subcategories: true }

        expect(response.parsed_body["categories"].size).to eq(4)
        expect(response.parsed_body["categories"].map { |c| c["name"] }).to contain_exactly(
          "Uncategorized",
          "Foo",
          "Foobar",
          "Notfoo",
        )
      end
    end

    context "with prioritized_category_id" do
      it "returns categories" do
        post "/categories/search.json", params: { prioritized_category_id: category2.id }

        expect(response.parsed_body["categories"].size).to eq(4)
        expect(response.parsed_body["categories"][0]["name"]).to eq("Notfoo")
      end
    end

    context "with limit" do
      it "returns categories" do
        post "/categories/search.json", params: { limit: 2 }

        expect(response.parsed_body["categories"].size).to eq(2)
      end
    end

    context "with order" do
      fab!(:category1) { Fabricate(:category, name: "Category Ordered", parent_category: category) }
      fab!(:category2) { Fabricate(:category, name: "Ordered Category", parent_category: category) }
      fab!(:category3) { Fabricate(:category, name: "Category Ordered") }
      fab!(:category4) { Fabricate(:category, name: "Ordered Category") }

      before do
        [category1, category2, category3, category4].each do |c|
          SearchIndexer.index(c, force: true)
        end
      end

      it "returns in correct order" do
        post "/categories/search.json", params: { term: "ordered" }

        expect(response.parsed_body["categories"].map { |c| c["id"] }).to eq(
          [category4.id, category2.id, category3.id, category1.id],
        )
      end

      it "returns categories in the correct order when the limit is lower than the total number of categories" do
        categories =
          4.times.flat_map do |i|
            post "/categories/search.json", params: { term: "ordered", page: i + 1, limit: 1 }
            response.parsed_body["categories"]
          end

        expect(categories.map { |c| c["id"] }).to eq(
          [category4.id, category2.id, category3.id, category1.id],
        )
      end
    end

    it "returns user fields" do
      sign_in(admin)

      post "/categories/search.json", params: { select_category_ids: [category.id] }

      category = response.parsed_body["categories"].first
      expect(category["notification_level"]).to eq(NotificationLevels.all[:regular])
      expect(category["permission"]).to eq(CategoryGroup.permission_types[:full])
      expect(category["has_children"]).to eq(true)
      expect(category["subcategory_count"]).to eq(1)
    end

    it "doesn't expose secret categories" do
      subcategory.update!(read_restricted: true)
      category.update!(read_restricted: true)

      post "/categories/search.json", params: { term: "" }

      expect(response.status).to eq(200)
      expect(response.parsed_body["categories"].map { |c| c["id"] }).not_to include(category.id)
    end

    context "when not logged in" do
      before { ActionController::Base.allow_forgery_protection = true }
      after { ActionController::Base.allow_forgery_protection = false }

      it "works and is not CSRF protected" do
        post "/categories/search.json", params: { term: "" }

        expect(response.status).to eq(200)
        expect(response.parsed_body["categories"].map { |c| c["id"] }).to contain_exactly(
          SiteSetting.uncategorized_category_id,
          category.id,
          subcategory.id,
          category2.id,
        )
      end
    end

    context "when in readonly mode" do
      before { Discourse.enable_readonly_mode }

      it "returns category search results in read-only mode" do
        post "/categories/search.json", params: { term: "" }

        expect(response.status).to eq(200)
        expect(response.parsed_body["categories"].map { |c| c["id"] }).to contain_exactly(
          SiteSetting.uncategorized_category_id,
          category.id,
          subcategory.id,
          category2.id,
        )
      end
    end

    context "with only_postable" do
      fab!(:group)
      fab!(:moderator)
      fab!(:reply_only) do
        Fabricate(
          :private_category,
          group: group,
          permission_type: CategoryGroup.permission_types[:create_post],
        )
      end

      before { group.add(user) }

      def postable_ids(params = {})
        post "/categories/search.json", params: { term: "" }.merge(params)
        expect(response.status).to eq(200)
        response.parsed_body["categories"].map { |c| c["id"] }
      end

      it "returns every visible category to an admin" do
        sign_in(admin)

        expect(postable_ids(only_postable: true)).to include(reply_only.id, category.id)
      end

      it "returns nothing to an anonymous visitor" do
        expect(postable_ids(only_postable: true)).to be_empty
      end

      it "treats false values as absent" do
        sign_in(user)
        params = { term: "", select_category_ids: [category.id, reply_only.id] }

        [false, "false", "0"].each do |only_postable|
          post "/categories/search.json", params: params.merge(only_postable: only_postable)

          expect(response.parsed_body["categories"].map { |row| row["id"] }).to contain_exactly(
            category.id,
            reply_only.id,
          )
        end
      end

      it "filters before paginating" do
        sign_in(user)
        params = {
          term: "",
          only_postable: true,
          select_category_ids: [category.id, reply_only.id, category2.id],
          limit: 1,
        }

        [category, category2].sort_by(&:id)
          .each_with_index do |expected, index|
            post "/categories/search.json", params: params.merge(page: index + 1)

            expect(response.parsed_body["categories"].map { |row| row["id"] }).to eq([expected.id])
            expect(response.parsed_body["categories_count"]).to eq(2)
          end
      end

      it "uses topic creation permissions for staged users" do
        sign_in(Fabricate(:staged))

        post "/categories/search.json",
             params: {
               term: "",
               only_postable: true,
               select_category_ids: [category.id, reply_only.id],
             }

        expect(response.parsed_body["categories"].map { |row| row["id"] }).to eq([category.id])
      end

      it "works in read-only mode" do
        Discourse.enable_readonly_mode
        sign_in(user)

        expect(postable_ids(only_postable: true)).not_to include(reply_only.id)
      end
    end
  end

  describe "#hierarchical_search" do
    fab!(:category) { Fabricate(:category, name: "Parent Category") }
    fab!(:category_child_2) { Fabricate(:category, name: "Child Two", parent_category: category) }
    fab!(:category_child_1) { Fabricate(:category, name: "Child One", parent_category: category) }

    before { sign_in(user) }

    it "returns the right categories when term param is present" do
      get "/categories/hierarchical_search.json", params: { term: "Child One" }

      expect(response.status).to eq(200)

      categories = response.parsed_body["categories"]

      expect(categories.length).to eq(2)
      expect(categories.map { |c| c["id"] }).to eq([category.id, category_child_1.id])
    end

    it "returns the right categories when except param is present" do
      get "/categories/hierarchical_search.json", params: { except: [category_child_1.id] }

      expect(response.status).to eq(200)

      expect(response.parsed_body["categories"].map { |c| c["id"] }).to eq(
        [category.id, category_child_2.id],
      )
    end

    it "returns the right categories when only param is present" do
      get "/categories/hierarchical_search.json", params: { only: [category_child_1.id] }

      expect(response.status).to eq(200)

      expect(response.parsed_body["categories"].map { |c| c["id"] }).to eq(
        [category.id, category_child_1.id],
      )
    end

    it "returns the right categories when page param is present" do
      stub_const(CategoriesController, "MAX_CATEGORIES_LIMIT", 1) do
        get "/categories/hierarchical_search.json", params: { page: 2 }

        expect(response.status).to eq(200)

        categories = response.parsed_body["categories"]

        expect(categories.length).to eq(1)
        expect(categories[0]["id"]).to eq(category_child_1.id)
      end
    end

    it "doesn't produce categories with a very specific term" do
      get "/categories/hierarchical_search.json", params: { term: "acategorythatdoesnotexist" }

      expect(response.status).to eq(200)
      expect(response.parsed_body["categories"].length).to eq(0)
    end

    it "doesn't expose secret categories" do
      category_child_1.update!(read_restricted: true)
      category_child_2.update!(read_restricted: true)
      category.update!(read_restricted: true)

      get "/categories/hierarchical_search.json", params: { term: "" }

      expect(response.status).to eq(200)
      expect(response.parsed_body["categories"].map { |c| c["id"] }).not_to include(category.id)
    end
  end
end

# frozen_string_literal: true

RSpec.describe Search do
  describe "in:docs" do
    fab!(:category, :category_with_definition)
    fab!(:topic) { Fabricate(:topic, category: category, title: "looking for this?") }
    fab!(:post) { Fabricate(:post, topic: topic, post_number: 1) }
    fab!(:documentation_category, :category_with_definition)
    fab!(:documentation_category_index_topic) do
      Fabricate(:topic, category: documentation_category)
    end
    fab!(:documentation_category_topic) do
      Fabricate(:topic, category: documentation_category, title: "looking for this in the docs?")
    end
    fab!(:documentation_category_post) do
      Fabricate(:post, topic: documentation_category_topic, post_number: 1)
    end
    fab!(:documentation_subcategory) do
      Fabricate(:category_with_definition, parent_category_id: documentation_category.id)
    end
    fab!(:documentation_subcategory_topic) do
      Fabricate(
        :topic,
        category: documentation_subcategory,
        title: "looking for this in the docs subcategory?",
      )
    end
    fab!(:documentation_subcategory_post) do
      Fabricate(:post, topic: documentation_subcategory_topic, post_number: 1)
    end

    before do
      SearchIndexer.enable
      Jobs.run_immediately!

      [topic, documentation_category_topic, documentation_subcategory_topic].each do |t|
        SearchIndexer.index(t, force: true)
      end
    end

    context "when the plugin is enabled" do
      before { SiteSetting.documentation_enabled = true }

      it "includes only posts from the documentation categories (including subcategories) in the results" do
        Jobs.with_immediate_jobs do
          Documentation::CategoryIndexManager.call(
            params: {
              category_id: documentation_category.id,
              topic_id: documentation_category_topic.id,
            },
          )
        end

        results_with_advanced_search_trigger = Search.execute("looking in:docs").posts.map(&:id)
        results_without_advanced_search_trigger = Search.execute("looking").posts.map(&:id)

        expect(results_with_advanced_search_trigger).to contain_exactly(
          documentation_category_post.id,
          documentation_subcategory_post.id,
        )
        expect(results_with_advanced_search_trigger).not_to match_array(
          results_without_advanced_search_trigger,
        )
        expect(results_without_advanced_search_trigger).to include(
          *results_with_advanced_search_trigger,
        )
      end

      it "doesn't return anything if there are no documentation categories" do
        results_with_advanced_search_trigger = Search.execute("looking in:docs").posts.map(&:id)

        expect(results_with_advanced_search_trigger).to be_blank
      end
    end

    context "when the plugin is disabled" do
      before { SiteSetting.documentation_enabled = false }

      it "does not modify the search results" do
        results_with_advanced_search_trigger = Search.execute("looking in:docs").posts.map(&:id)
        results_without_advanced_search_trigger = Search.execute("looking").posts.map(&:id)

        expect(results_without_advanced_search_trigger).to contain_exactly(
          post.id,
          documentation_category_post.id,
          documentation_subcategory_post.id,
        )
        expect(results_with_advanced_search_trigger).to match_array(
          results_without_advanced_search_trigger,
        )
      end
    end
  end
end

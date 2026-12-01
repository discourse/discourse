# frozen_string_literal: true

describe Documentation::Initializers::HandleTopicChanges do
  fab!(:documentation_category, :category_with_definition)
  fab!(:index_topic) do
    Fabricate(:topic, category: documentation_category).tap do |topic|
      Fabricate(:post, topic: topic)
    end
  end
  fab!(:other_topic) do
    Fabricate(:topic, category: documentation_category).tap do |topic|
      Fabricate(:post, topic: topic)
    end
  end

  let!(:doc_index) do
    Fabricate(:doc_categories_index, category: documentation_category, index_topic: index_topic)
  end

  before do
    SiteSetting.documentation_enabled = true
    Jobs::DocumentationRefreshIndex.jobs.clear
  end

  it "destroys the index when the index topic is trashed" do
    index_topic.trash!

    expect(Documentation::Index.exists?(category_id: documentation_category.id)).to eq(false)
  end

  it "does nothing when another topic is trashed" do
    expect_not_enqueued_with(job: :documentation_refresh_index) { other_topic.trash! }

    expect(Documentation::Index.exists?(category_id: documentation_category.id)).to eq(true)
  end
end

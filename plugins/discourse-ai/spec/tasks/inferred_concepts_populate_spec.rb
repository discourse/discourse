# frozen_string_literal: true

RSpec.describe DiscourseAi::DiscourseDev::InferredConcepts do
  fab!(:vector_def, :cloudflare_embedding_def)

  before do
    enable_current_plugin
    SiteSetting.ai_embeddings_selected_model = vector_def.id
    SiteSetting.ai_embeddings_enabled = true
  end

  it "creates linked sample data and removes it again" do
    described_class.new(topics: 4, days: 30, users: 6, log: ->(_) {}).populate!

    record = PluginStore.get(DiscourseAi::PLUGIN_NAME, described_class::STORE_KEY)
    topic_ids = record["topic_ids"]
    post_ids = Post.where(topic_id: topic_ids).pluck(:id)

    expect(topic_ids.size).to eq(4)
    expect(InferredConcept.where(parent_id: nil).count).to eq(described_class::MODEL[:roots])
    expect(InferredConcept.where.not(parent_id: nil).count).to be >=
      2 * described_class::MODEL[:roots]
    expect(InferredConceptTopic.where(topic_id: topic_ids, primary: true).count).to eq(4)
    expect(ClassificationResult.where(target_type: "Post", target_id: post_ids).count).to eq(
      post_ids.size,
    )
    expect(TopicViewStat.where(topic_id: topic_ids)).to exist
    expect(TopicViewItem.where(topic_id: topic_ids).where.not(user_id: nil)).to exist
    expect(
      DB.query_single(
        "SELECT COUNT(*) FROM #{DiscourseAi::Embeddings::Schema::INFERRED_CONCEPTS_TABLE}",
      ).first,
    ).to eq(InferredConcept.count)
    expect { described_class.new(log: ->(_) {}).populate! }.to raise_error(/already present/)

    described_class.depopulate!(log: ->(_) {})

    expect(Topic.with_deleted.where(id: topic_ids)).to be_empty
    expect(InferredConcept.count).to eq(0)
    expect(TopicViewItem.where(topic_id: topic_ids)).to be_empty
    expect(User.where(id: record["user_ids"])).to be_empty
    expect(described_class.populated?).to eq(false)
  end

  it "only runs on production sites with ALLOW_DEV_POPULATE=1" do
    Rails.env.stubs(:production?).returns(true)

    expect { described_class.new(log: ->(_) {}).populate! }.to raise_error(/ALLOW_DEV_POPULATE/)
    expect { described_class.depopulate!(log: ->(_) {}) }.to raise_error(/ALLOW_DEV_POPULATE/)
  end
end

# frozen_string_literal: true

RSpec.describe "ai:concepts:populate and ai:concepts:depopulate" do
  let(:sample_data) { DiscourseAi::InferredConceptsSampleData }

  fab!(:vector_def, :cloudflare_embedding_def)

  def invoke(name, *args)
    Rake::Task[name].reenable
    Rake::Task[name].invoke(*args)
  end

  before do
    enable_current_plugin
    SiteSetting.ai_embeddings_selected_model = vector_def.id
    SiteSetting.ai_embeddings_enabled = true
  end

  it "creates linked sample data and removes it again" do
    capture_stdout { invoke("ai:concepts:populate", 4, 30) }

    record = PluginStore.get(DiscourseAi::PLUGIN_NAME, sample_data::STORE_KEY)
    topic_ids = record["topic_ids"]
    post_ids = Post.where(topic_id: topic_ids).pluck(:id)

    expect(topic_ids.size).to eq(4)
    expect(InferredConcept.where(parent_id: nil).count).to eq(sample_data::MODEL[:roots])
    expect(InferredConcept.where.not(parent_id: nil).count).to be >= 2 * sample_data::MODEL[:roots]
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
    expect { invoke("ai:concepts:populate", 4, 30) }.to raise_error(/already present/)

    capture_stdout { invoke("ai:concepts:depopulate") }

    expect(Topic.with_deleted.where(id: topic_ids)).to be_empty
    expect(InferredConcept.count).to eq(0)
    expect(TopicViewItem.where(topic_id: topic_ids)).to be_empty
    expect(User.where(id: record["user_ids"])).to be_empty
    expect(sample_data.populated?).to eq(false)
  end

  it "only runs on production sites with ALLOW_DEV_POPULATE=1" do
    Rails.env.stubs(:production?).returns(true)

    expect { invoke("ai:concepts:populate") }.to raise_error(/ALLOW_DEV_POPULATE/)
    expect { invoke("ai:concepts:depopulate") }.to raise_error(/ALLOW_DEV_POPULATE/)
  end

  it "keeps a cleanup record when population fails part way" do
    User.stubs(:create!).raises(StandardError, "boom")

    expect { invoke("ai:concepts:populate", 4, 30) }.to raise_error("boom")
    expect(sample_data.populated?).to eq(true)
    expect(InferredConcept.count).to be > 0

    User.unstub(:create!)
    capture_stdout { invoke("ai:concepts:depopulate") }

    expect(InferredConcept.count).to eq(0)
  end
end

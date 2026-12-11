# frozen_string_literal: true

RSpec.describe DiscourseAi::InferredConcepts::SampleData do
  before { enable_current_plugin }

  it "creates linked sample data and removes it again" do
    described_class.new(topics: 4, days: 30, log: ->(_) {}).populate!

    record = PluginStore.get(DiscourseAi::PLUGIN_NAME, described_class::STORE_KEY)
    topic_ids = record["topic_ids"]
    post_ids = Post.where(topic_id: topic_ids).pluck(:id)

    expect(topic_ids.size).to eq(4)
    expect(InferredConcept.where.not(parent_id: nil).count).to eq(17)
    expect(InferredConceptTopic.where(topic_id: topic_ids, primary: true).count).to eq(4)
    expect(ClassificationResult.where(target_type: "Post", target_id: post_ids).count).to eq(
      post_ids.size,
    )
    expect(TopicViewStat.where(topic_id: topic_ids)).to exist
    expect { described_class.new(log: ->(_) {}).populate! }.to raise_error(/already present/)

    described_class.depopulate!(log: ->(_) {})

    expect(Topic.with_deleted.where(id: topic_ids)).to be_empty
    expect(InferredConcept.count).to eq(0)
    expect(User.where(id: record["user_ids"])).to be_empty
    expect(described_class.populated?).to eq(false)
  end
end

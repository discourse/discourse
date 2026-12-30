# frozen_string_literal: true

RSpec.describe Jobs::EmbeddingsBackfill do
  fab!(:second_topic) do
    topic = Fabricate(:topic, created_at: 1.year.ago, bumped_at: 2.days.ago)
    Fabricate(:post, topic: topic)
    topic
  end

  fab!(:first_topic) do
    topic = Fabricate(:topic, created_at: 1.year.ago, bumped_at: 1.day.ago)
    Fabricate(:post, topic: topic)
    topic
  end

  fab!(:third_topic) do
    topic = Fabricate(:topic, created_at: 1.year.ago, bumped_at: 3.days.ago)
    Fabricate(:post, topic: topic)
    topic
  end

  fab!(:vector_def, :embedding_definition)
  fab!(:vector_def2, :embedding_definition)
  fab!(:embedding_array) { Array.new(1024) { 1 } }

  before do
    enable_current_plugin

    SiteSetting.ai_embeddings_selected_model = vector_def.id
    SiteSetting.ai_embeddings_enabled = true
    SiteSetting.ai_embeddings_backfill_batch_size = 1
    SiteSetting.ai_embeddings_per_post_enabled = true
    Jobs.run_immediately!

    WebMock.stub_request(:post, "https://test.com/embeddings").to_return(
      status: 200,
      body: JSON.dump(embedding_array),
    )
  end

  after do
    [vector_def, vector_def2].each do |definition|
      DiscourseAi::Embeddings::ProviderHealth.clear!(definition)
    end
  end

  it "skips a paused definition before generating embeddings" do
    error =
      DiscourseAi::Inference::EmbeddingInferenceError.new(
        provider: vector_def.provider,
        category: :quota_exhausted,
      )
    expect do
      DiscourseAi::Embeddings::ProviderHealth.request!(vector_def) { raise error }
    end.to raise_error(DiscourseAi::Inference::EmbeddingInferenceError)

    described_class.new.execute({})

    expect(a_request(:post, vector_def.url)).not_to have_been_made
  end

  it "backfills topics based on bumped_at date" do
    Jobs::EmbeddingsBackfill.new.execute({})

    topic_ids =
      DB.query_single("SELECT topic_id from #{DiscourseAi::Embeddings::Schema::TOPICS_TABLE}")

    expect(topic_ids).to eq([first_topic.id])

    # pulse again for the rest (and cover code)
    SiteSetting.ai_embeddings_backfill_batch_size = 100
    Jobs::EmbeddingsBackfill.new.execute({})

    topic_ids =
      DB.query_single("SELECT topic_id from #{DiscourseAi::Embeddings::Schema::TOPICS_TABLE}")

    expect(topic_ids).to contain_exactly(first_topic.id, second_topic.id, third_topic.id)

    freeze_time 1.day.from_now

    # new title forces a reindex
    third_topic.update!(updated_at: Time.zone.now, title: "new title - 123")

    Jobs::EmbeddingsBackfill.new.execute({})

    index_date =
      DB.query_single(
        "SELECT updated_at from #{DiscourseAi::Embeddings::Schema::TOPICS_TABLE} WHERE topic_id = ?",
        third_topic.id,
      ).first

    expect(index_date).to be_within_one_second_of(Time.zone.now)
  end

  it "refreshes other outdated topics when the most recently bumped one has unchanged text" do
    SiteSetting.ai_embeddings_backfill_batch_size = 10
    described_class.new.execute({})

    freeze_time 1.day.from_now
    first_topic.update_columns(updated_at: Time.zone.now)
    second_topic.update_columns(updated_at: Time.zone.now, title: "A completely different title")

    schema = DiscourseAi::Embeddings::Schema.for(Topic)

    # each run refreshes a single outdated topic
    expect { 2.times { described_class.new.execute({}) } }.to change {
      schema.find_by_target(second_topic).digest
    }.and not_change { schema.find_by_target(first_topic).digest }
  end

  it "backfills embeddings for the ai_embeddings_backfill_model" do
    SiteSetting.ai_embeddings_backfill_model = vector_def2.id
    SiteSetting.ai_embeddings_backfill_batch_size = 100

    Jobs::EmbeddingsBackfill.new.execute({})

    topic_ids =
      DB.query_single(
        "SELECT topic_id from #{DiscourseAi::Embeddings::Schema::TOPICS_TABLE} WHERE model_id = ?",
        vector_def2.id,
      )

    expect(topic_ids).to contain_exactly(first_topic.id, second_topic.id, third_topic.id)
  end

  it "backfills personal messages when personal-message embeddings are enabled" do
    personal_message = Fabricate(:private_message_post)
    SiteSetting.ai_embeddings_generate_for_pms = true
    SiteSetting.ai_embeddings_backfill_batch_size = 100

    described_class.new.execute({})

    topic_ids =
      DB.query_single("SELECT topic_id from #{DiscourseAi::Embeddings::Schema::TOPICS_TABLE}")
    expect(topic_ids).to include(personal_message.topic_id)

    post_ids =
      DB.query_single("SELECT post_id from #{DiscourseAi::Embeddings::Schema::POSTS_TABLE}")
    expect(post_ids).to include(personal_message.id)
  end

  it "does not backfill personal messages when personal-message embeddings are disabled" do
    personal_message = Fabricate(:private_message_post)
    SiteSetting.ai_embeddings_generate_for_pms = false
    SiteSetting.ai_embeddings_backfill_batch_size = 100

    described_class.new.execute({})

    topic_ids =
      DB.query_single("SELECT topic_id from #{DiscourseAi::Embeddings::Schema::TOPICS_TABLE}")
    expect(topic_ids).not_to include(personal_message.topic_id)

    post_ids =
      DB.query_single("SELECT post_id from #{DiscourseAi::Embeddings::Schema::POSTS_TABLE}")
    expect(post_ids).not_to include(personal_message.id)
  end
end

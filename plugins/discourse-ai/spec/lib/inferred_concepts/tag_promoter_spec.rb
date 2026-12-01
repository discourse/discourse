# frozen_string_literal: true

RSpec.describe DiscourseAi::InferredConcepts::TagPromoter do
  fab!(:admin)
  fab!(:group)
  fab!(:public_category, :category)
  fab!(:private_category) { Fabricate(:private_category, group: group) }
  fab!(:concept) do
    Fabricate(
      :inferred_concept,
      name: "Service Mesh",
      description: "Service-to-service traffic and mTLS",
      status: :active,
    )
  end

  before do
    enable_current_plugin
    SiteSetting.tagging_enabled = true
  end

  describe "#promote!" do
    it "creates a tag, tags visible regular topics while preserving existing tags, and updates counts" do
      existing_tag = Fabricate(:tag, name: "existing")
      public_topic = Fabricate(:topic, category: public_category, tags: [existing_tag])
      private_topic = Fabricate(:topic, category: private_category)
      deleted_topic = Fabricate(:topic, category: public_category, deleted_at: 1.day.ago)
      pm_topic = Fabricate(:private_message_topic)

      [public_topic, private_topic, deleted_topic, pm_topic].each do |topic|
        InferredConceptTopic.create!(inferred_concept: concept, topic: topic)
      end

      result =
        described_class.new.promote!(
          concept: concept,
          tag_name: "Service Mesh",
          tag_description: "  Traffic management with mTLS  ",
          guardian: admin.guardian,
        )

      expect(result.queued).to eq(false)
      expect(result.tag.name).to eq("service-mesh")
      expect(result.tag.description).to eq("Traffic management with mTLS")
      expect(result.tagged_topics_count).to eq(2)
      expect(result.tag.staff_topic_count).to eq(2)
      expect(result.tag.public_topic_count).to eq(1)

      expect(public_topic.reload.tags).to contain_exactly(existing_tag, result.tag)
      expect(private_topic.reload.tags).to contain_exactly(result.tag)
      expect(deleted_topic.tags).to be_empty
      expect(pm_topic.tags).to be_empty

      expect(CategoryTagStat.find_by(category: public_category, tag: result.tag).topic_count).to eq(
        1,
      )
      expect(
        CategoryTagStat.find_by(category: private_category, tag: result.tag).topic_count,
      ).to eq(1)
    end

    it "queues search reindexing for affected posts so search finds the promoted tag" do
      SearchIndexer.enable
      topic = Fabricate(:topic, category: public_category, title: "Cluster networking guide")
      post = Fabricate(:post, topic: topic, raw: "Detailed instructions for ingress routing")
      InferredConceptTopic.create!(inferred_concept: concept, topic: topic)

      expect(post.post_search_data.reload.version).to eq(SearchIndexer::POST_INDEX_VERSION)

      result =
        described_class.new.promote!(
          concept: concept,
          tag_name: "service-mesh",
          guardian: admin.guardian,
        )

      expect(result.tagged_topics_count).to eq(1)
      expect(post.post_search_data.reload.version).to eq(SearchIndexer::REINDEX_VERSION)

      Jobs::ReindexSearch.new.execute({})

      expect(Search.execute("service-mesh", guardian: admin.guardian).posts).to include(post)
    end

    it "respects category tag restrictions when applying the promoted tag" do
      allowed_tag = Fabricate(:tag, name: "allowed-only")
      restricted_category = Fabricate(:category, allow_global_tags: false, tags: [allowed_tag])
      restricted_topic = Fabricate(:topic, category: restricted_category)
      open_topic = Fabricate(:topic, category: public_category)

      InferredConceptTopic.create!(inferred_concept: concept, topic: restricted_topic)
      InferredConceptTopic.create!(inferred_concept: concept, topic: open_topic)

      result =
        described_class.new.promote!(
          concept: concept,
          tag_name: "service-mesh",
          guardian: admin.guardian,
        )

      expect(result.tagged_topics_count).to eq(1)
      expect(open_topic.reload.tags).to contain_exactly(result.tag)
      expect(restricted_topic.reload.tags).to be_empty
    end

    it "enqueues a background job when eligible topics exceed SYNC_TOPIC_LIMIT" do
      stub_const(described_class, "SYNC_TOPIC_LIMIT", 1) do
        topic1 = Fabricate(:topic, category: public_category)
        topic2 = Fabricate(:topic, category: public_category)
        InferredConceptTopic.create!(inferred_concept: concept, topic: topic1)
        InferredConceptTopic.create!(inferred_concept: concept, topic: topic2)

        result = nil
        expect do
          result =
            described_class.new.promote!(
              concept: concept,
              tag_name: "service-mesh",
              guardian: admin.guardian,
            )
        end.to change { Jobs::PromoteInferredConceptToTag.jobs.size }.by(1)

        expect(result.queued).to eq(true)
        expect(result.tagged_topics_count).to eq(2)
        expect(topic1.reload.tags).to be_empty

        job_args = Jobs::PromoteInferredConceptToTag.jobs.last["args"].first.symbolize_keys
        Jobs::PromoteInferredConceptToTag.new.execute(job_args)

        expect(topic1.reload.tags).to contain_exactly(result.tag)
        expect(topic2.reload.tags).to contain_exactly(result.tag)
        expect(result.tag.reload.staff_topic_count).to eq(2)

        expect do Jobs::PromoteInferredConceptToTag.new.execute(job_args) end.not_to change {
          TopicTag.where(tag: result.tag).count
        }
      end
    end

    it "creates a tag cleanly when the concept has zero eligible topics" do
      result =
        described_class.new.promote!(
          concept: concept,
          tag_name: "service-mesh",
          guardian: admin.guardian,
        )

      expect(result.queued).to eq(false)
      expect(result.tag).to be_persisted
      expect(result.tagged_topics_count).to eq(0)
      expect(result.tag.staff_topic_count).to eq(0)
      expect(result.tag.public_topic_count).to eq(0)
    end

    it "validates tagging setting, concept status, and tag constraints" do
      SiteSetting.tagging_enabled = false
      expect do
        described_class.new.promote!(
          concept: concept,
          tag_name: "service-mesh",
          guardian: admin.guardian,
        )
      end.to raise_error(described_class::InvalidTagError)

      SiteSetting.tagging_enabled = true
      retired = Fabricate(:inferred_concept, name: "Legacy VM", status: :retired)
      expect do
        described_class.new.promote!(
          concept: retired,
          tag_name: "legacy-vm",
          guardian: admin.guardian,
        )
      end.to raise_error(described_class::InvalidTagError)

      expect do
        described_class.new.promote!(concept: concept, tag_name: "   ", guardian: admin.guardian)
      end.to raise_error(described_class::InvalidTagError)

      SiteSetting.max_tag_length = 5
      expect do
        described_class.new.promote!(
          concept: concept,
          tag_name: "too-long",
          guardian: admin.guardian,
        )
      end.to raise_error(described_class::InvalidTagError)

      SiteSetting.max_tag_length = 20
      Fabricate(:tag, name: "existing-tag")
      expect do
        described_class.new.promote!(
          concept: concept,
          tag_name: "EXISTING-TAG",
          guardian: admin.guardian,
        )
      end.to raise_error(described_class::InvalidTagError)

      expect do
        described_class.new.promote!(concept: concept, tag_name: "none", guardian: admin.guardian)
      end.to raise_error(described_class::InvalidTagError)

      expect do
        described_class.new.promote!(
          concept: concept,
          tag_name: "valid-tag",
          tag_description: "a" * 1001,
          guardian: admin.guardian,
        )
      end.to raise_error(described_class::InvalidTagError)

      expect(Tag.find_by(name: "valid-tag")).to be_nil
    end
  end
end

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

  def run_latest_promote_job!
    job_args = Jobs::PromoteInferredConceptToTag.jobs.last["args"].first.symbolize_keys
    Jobs::PromoteInferredConceptToTag.new.execute(job_args)
  end

  describe "#promote! and Jobs::PromoteInferredConceptToTag" do
    it "creates a tag synchronously, queues tagging in the background, preserves existing tags, and updates counts" do
      existing_tag = Fabricate(:tag, name: "existing")
      public_topic = Fabricate(:topic, category: public_category, tags: [existing_tag])
      private_topic = Fabricate(:topic, category: private_category)
      deleted_topic = Fabricate(:topic, category: public_category, deleted_at: 1.day.ago)
      pm_topic = Fabricate(:private_message_topic)

      [public_topic, private_topic, deleted_topic, pm_topic].each do |topic|
        InferredConceptTopic.create!(inferred_concept: concept, topic: topic)
      end

      result = nil
      expect do
        result =
          described_class.new.promote!(
            concept: concept,
            tag_name: "Service Mesh",
            tag_description: "  Traffic management with mTLS  ",
            guardian: admin.guardian,
          )
      end.to change { Jobs::PromoteInferredConceptToTag.jobs.size }.by(1)

      expect(result.tag.name).to eq("service-mesh")
      expect(result.tag.description).to eq("Traffic management with mTLS")
      expect(result.eligible_topics_count).to eq(2)
      expect(public_topic.reload.tags).to contain_exactly(existing_tag)

      run_latest_promote_job!

      expect(result.tag.reload.staff_topic_count).to eq(2)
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

      expect { run_latest_promote_job! }.not_to change { TopicTag.where(tag: result.tag).count }
    end

    it "uses the current tag id if renamed and stops cleanly if deleted before or during the job" do
      topic = Fabricate(:topic, category: public_category)
      InferredConceptTopic.create!(inferred_concept: concept, topic: topic)

      result =
        described_class.new.promote!(concept: concept, tag_name: "mesh", guardian: admin.guardian)

      result.tag.update!(name: "service-mesh")

      run_latest_promote_job!

      expect(topic.reload.tags.pluck(:name)).to eq(["service-mesh"])
      expect(Tag.where(name: "mesh")).not_to exist

      topic2 = Fabricate(:topic, category: public_category)
      InferredConceptTopic.create!(inferred_concept: concept, topic: topic2)
      result.tag.destroy!

      run_latest_promote_job!

      expect(topic2.reload.tags).to be_empty
      expect(Tag.where(name: "service-mesh")).not_to exist
    end

    it "skips topics already at max_tags_per_topic" do
      SiteSetting.max_tags_per_topic = 2
      tag1 = Fabricate(:tag, name: "alpha")
      tag2 = Fabricate(:tag, name: "beta")

      full_topic = Fabricate(:topic, category: public_category, tags: [tag1, tag2])
      open_topic = Fabricate(:topic, category: public_category, tags: [tag1])

      InferredConceptTopic.create!(inferred_concept: concept, topic: full_topic)
      InferredConceptTopic.create!(inferred_concept: concept, topic: open_topic)

      result =
        described_class.new.promote!(
          concept: concept,
          tag_name: "service-mesh",
          guardian: admin.guardian,
        )

      run_latest_promote_job!

      expect(full_topic.reload.tags).to contain_exactly(tag1, tag2)
      expect(open_topic.reload.tags).to contain_exactly(tag1, result.tag)
      expect(result.tag.reload.staff_topic_count).to eq(1)
    end

    it "queues search reindexing for affected posts so search finds the promoted tag" do
      SearchIndexer.enable
      topic = Fabricate(:topic, category: public_category, title: "Cluster networking guide")
      post = Fabricate(:post, topic: topic, raw: "Detailed instructions for ingress routing")
      InferredConceptTopic.create!(inferred_concept: concept, topic: topic)

      expect(post.post_search_data.reload.version).to eq(SearchIndexer::POST_INDEX_VERSION)

      described_class.new.promote!(
        concept: concept,
        tag_name: "service-mesh",
        guardian: admin.guardian,
      )
      run_latest_promote_job!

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
      run_latest_promote_job!

      expect(open_topic.reload.tags).to contain_exactly(result.tag)
      expect(restricted_topic.reload.tags).to be_empty
    end

    it "creates a tag without enqueuing a job when the concept has zero eligible topics" do
      result = nil
      expect do
        result =
          described_class.new.promote!(
            concept: concept,
            tag_name: "service-mesh",
            guardian: admin.guardian,
          )
      end.not_to change { Jobs::PromoteInferredConceptToTag.jobs.size }

      expect(result.tag).to be_persisted
      expect(result.eligible_topics_count).to eq(0)
      expect(result.tag.staff_topic_count).to eq(0)
      expect(result.tag.public_topic_count).to eq(0)
    end

    it "no-ops cleanly in the job when tagging is disabled, concept is retired, or user is missing" do
      topic = Fabricate(:topic, category: public_category)
      InferredConceptTopic.create!(inferred_concept: concept, topic: topic)

      result =
        described_class.new.promote!(
          concept: concept,
          tag_name: "service-mesh",
          guardian: admin.guardian,
        )

      SiteSetting.tagging_enabled = false
      run_latest_promote_job!
      expect(topic.reload.tags).to be_empty

      SiteSetting.tagging_enabled = true
      concept.update!(status: :retired)
      run_latest_promote_job!
      expect(topic.reload.tags).to be_empty

      concept.update!(status: :active)
      job_args = Jobs::PromoteInferredConceptToTag.jobs.last["args"].first.symbolize_keys
      Jobs::PromoteInferredConceptToTag.new.execute(job_args.merge(user_id: -999))
      expect(topic.reload.tags).to be_empty

      expect(result.tag.reload.staff_topic_count).to eq(0)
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

      expect do
        described_class.new.promote!(
          concept: concept,
          tag_name: {
            a: "b",
          },
          guardian: admin.guardian,
        )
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

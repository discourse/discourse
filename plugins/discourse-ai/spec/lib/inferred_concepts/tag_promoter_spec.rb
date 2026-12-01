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
    it "creates a tag, tags visible regular topics, and updates tag and category stats" do
      public_topic = Fabricate(:topic, category: public_category)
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

      expect(result.tag.name).to eq("service-mesh")
      expect(result.tag.description).to eq("Traffic management with mTLS")
      expect(result.tagged_topics_count).to eq(2)
      expect(result.tag.staff_topic_count).to eq(2)
      expect(result.tag.public_topic_count).to eq(1)

      expect(public_topic.reload.tags).to contain_exactly(result.tag)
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

    it "creates a tag cleanly when the concept has zero eligible topics" do
      result =
        described_class.new.promote!(
          concept: concept,
          tag_name: "service-mesh",
          guardian: admin.guardian,
        )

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

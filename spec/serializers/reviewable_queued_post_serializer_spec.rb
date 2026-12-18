# frozen_string_literal: true

RSpec.describe ReviewableQueuedPostSerializer do
  fab!(:admin)

  describe "new topic" do
    fab!(:reviewable, :reviewable_queued_post_topic)

    it "allows us to edit category / title" do
      json =
        ReviewableQueuedPostSerializer.new(
          reviewable,
          scope: Guardian.new(admin),
          root: nil,
        ).as_json

      payload = json[:payload]
      expect(payload["raw"]).to eq("hello world post contents.")
      expect(payload["title"]).to eq("queued post title")
      expect(payload["tags"]).to eq(%w[cool neat])
      expect(json[:topic_id]).to be_blank
      expect(json[:can_edit]).to eq(true)

      fields = json[:editable_fields]
      expect(fields).to be_present

      category_field = fields.find { |f| f[:id] == "category_id" }
      expect(category_field).to be_present
      expect(category_field[:type]).to eq(:category)

      title_field = fields.find { |f| f[:id] == "payload.title" }
      expect(title_field).to be_present
      expect(title_field[:type]).to eq(:text)

      raw_field = fields.find { |f| f[:id] == "payload.raw" }
      expect(raw_field).to be_present
      expect(raw_field[:type]).to eq(:editor)

      tags_field = fields.find { |f| f[:id] == "payload.tags" }
      expect(tags_field).to be_present
      expect(tags_field[:type]).to eq(:tags)
    end
  end

  describe "reply to an existing topic" do
    fab!(:reviewable, :reviewable_queued_post)

    it "includes correct user fields" do
      json =
        ReviewableQueuedPostSerializer.new(
          reviewable,
          scope: Guardian.new(admin),
          root: nil,
        ).as_json

      payload = json[:payload]

      expect(payload["raw"]).to eq("hello world post contents.")
      expect(payload["title"]).to be_blank
      expect(payload["via_email"]).to eq(true)
      expect(payload["raw_email"]).to eq("store_me")
      expect(json[:topic_id]).to eq(reviewable.topic_id)
      expect(json[:topic_url]).to eq(reviewable.topic.url)
      expect(json[:can_edit]).to eq(true)

      fields = json[:editable_fields]
      expect(fields).to be_present

      expect(fields.any? { |f| f[:id] == "payload.title" }).to eq(false)
      expect(fields.any? { |f| f[:id] == "category_id" }).to eq(false)

      raw_field = fields.find { |f| f[:id] == "payload.raw" }
      expect(raw_field).to be_present
      expect(raw_field[:type]).to eq(:editor)
    end
  end

  describe "raw email visibility" do
    fab!(:reviewable, :reviewable_queued_post)
    fab!(:user)
    fab!(:group)
    fab!(:group_user) { Fabricate(:group_user, group: group, user: user) }

    def serialized_payload(scope_user)
      ReviewableQueuedPostSerializer.new(
        reviewable,
        scope: Guardian.new(scope_user),
        root: nil,
      ).as_json[
        :payload
      ]
    end

    it "redacts raw_email when the user is not in view_raw_email_allowed_groups" do
      SiteSetting.view_raw_email_allowed_groups = Group::AUTO_GROUPS[:admins].to_s

      payload = serialized_payload(user)

      expect(payload["via_email"]).to eq(true)
      expect(payload).not_to have_key("raw_email")
    end

    it "exposes raw_email when the user is in view_raw_email_allowed_groups" do
      SiteSetting.view_raw_email_allowed_groups = "#{Group::AUTO_GROUPS[:admins]}|#{group.id}"

      payload = serialized_payload(user)

      expect(payload["raw_email"]).to eq("store_me")
    end
  end

  describe "payload tags visibility" do
    fab!(:reviewer, :user)
    fab!(:staff_group, :group)
    fab!(:visible_tag) { Fabricate(:tag, name: "qp-visible-tag") }
    fab!(:hidden_tag) { Fabricate(:tag, name: "qp-hidden-tag") }
    fab!(:hidden_synonym) { Fabricate(:tag, name: "qp-hidden-syn", target_tag: hidden_tag) }
    fab!(:hidden_tag_group) do
      Fabricate(
        :tag_group,
        tags: [hidden_tag],
        permissions: {
          staff_group.name => TagGroupPermission.permission_types[:full],
        },
      )
    end
    fab!(:reviewable, :reviewable_queued_post_topic)

    before do
      reviewable.payload["tags"] = [
        visible_tag.name,
        hidden_tag.name,
        hidden_synonym.name,
        "brand-new-proposed-tag",
      ]
    end

    it "strips hidden tags and synonyms of hidden tags for non-admin reviewers while keeping visible and new tags" do
      json = described_class.new(reviewable, scope: Guardian.new(reviewer), root: nil).as_json
      expect(json[:payload]["tags"]).to eq([visible_tag.name, "brand-new-proposed-tag"])
    end

    it "handles hash tag objects without crashing and strips hidden tag objects" do
      reviewable.payload["tags"] = [
        { "id" => visible_tag.id, "name" => visible_tag.name },
        { "id" => hidden_tag.id, "name" => hidden_tag.name },
        { "id" => hidden_synonym.id, "name" => hidden_synonym.name },
      ]

      json = described_class.new(reviewable, scope: Guardian.new(reviewer), root: nil).as_json
      expect(json[:payload]["tags"]).to eq([{ "id" => visible_tag.id, "name" => visible_tag.name }])
    end

    it "preserves hidden tags when a non-admin reviewer edits visible payload tags" do
      moderator = Fabricate(:moderator)
      reviewable.payload["tags"] = [visible_tag.name, hidden_tag.name]
      reviewable.save!

      added_tag = Fabricate(:tag, name: "qp-added-tag")
      reviewable.update_fields(
        { payload: { "tags" => [visible_tag.name, added_tag.name] } },
        moderator,
        version: reviewable.version,
      )

      expect(reviewable.reload.payload["tags"]).to eq(
        [visible_tag.name, added_tag.name, hidden_tag.name],
      )
    end

    it "keeps all payload tags for admins" do
      json = described_class.new(reviewable, scope: Guardian.new(admin), root: nil).as_json
      expect(json[:payload]["tags"]).to eq(
        [visible_tag.name, hidden_tag.name, hidden_synonym.name, "brand-new-proposed-tag"],
      )
    end
  end
end

# frozen_string_literal: true

RSpec.describe PostRevisionSerializer do
  fab!(:post) { Fabricate(:post, version: 2) }

  it "does not include body or title diffs when an earlier revision is hidden" do
    SiteSetting.editing_grace_period = 0
    revised_post = Fabricate(:post)
    revised_post.revise(revised_post.user, raw: "Hidden historical content")
    revised_post.revisions.find_by!(number: 2).hide!
    revised_post.revise(revised_post.user, title: "First visible title edit")
    revised_post.revise(revised_post.user, title: "Second visible title edit")
    revised_post.revise(revised_post.user, raw: "Current public content")

    json =
      described_class.new(
        revised_post.revisions.find_by!(number: 5),
        scope: Guardian.new,
        root: false,
      ).as_json

    expect(json).to include(previous_hidden: true, body_changes: nil)
    expect(json).not_to have_key(:title_changes)
  end

  context "with hidden field provenance across intervening edits" do
    fab!(:moderator)

    before { SiteSetting.editing_grace_period = 0 }

    it "suppresses body changes across intervening visible edits while keeping staff access" do
      secret_body = "HiddenBodyAcrossGapToken"
      revised_post = Fabricate(:post, raw: "Initial public body")
      revised_post.revise(revised_post.user, raw: secret_body)
      revised_post.revise(revised_post.user, title: "Updated public topic title")
      revised_post.revise(moderator, wiki: true)
      revised_post.revise(moderator, raw: "Redacted public body")
      revised_post.revisions.find_by!(number: 5).hide!

      rev2_anon =
        described_class.new(
          revised_post.revisions.find_by!(number: 2),
          scope: Guardian.new,
          root: false,
        ).as_json
      rev3_anon =
        described_class.new(
          revised_post.revisions.find_by!(number: 3),
          scope: Guardian.new,
          root: false,
        ).as_json
      rev2_staff =
        described_class.new(
          revised_post.revisions.find_by!(number: 2),
          scope: moderator.guardian,
          root: false,
        ).as_json

      expect(rev2_anon).to include(previous_hidden: false, current_hidden: true, body_changes: nil)
      expect(rev2_anon.to_json).not_to include(secret_body)
      expect(rev3_anon).to include(previous_hidden: true, current_hidden: true, body_changes: nil)
      expect(rev3_anon.to_json).not_to include(secret_body)
      expect(rev2_staff[:current_hidden]).to eq(false)
      expect(rev2_staff.dig(:body_changes, :inline_markdown)).to include(secret_body)
    end

    it "suppresses hidden title changes without hiding unrelated body changes" do
      secret_title = "HiddenTitleAcrossGapToken"
      revised_post = Fabricate(:post, raw: "Initial public body")
      revised_post.revise(revised_post.user, title: secret_title)
      revised_post.revise(revised_post.user, raw: "Updated visible body")
      revised_post.revise(moderator, title: "Redacted public topic title")
      revised_post.revisions.find_by!(number: 4).hide!

      json =
        described_class.new(
          revised_post.revisions.find_by!(number: 2),
          scope: Guardian.new,
          root: false,
        ).as_json

      expect(json).to include(previous_hidden: false, current_hidden: false)
      expect(json[:body_changes]).to be_present
      expect(json).not_to have_key(:title_changes)
      expect(json.to_json).not_to include(secret_title)
    end

    it "omits edit_reason when displaced by a later hidden revision or after an earlier hidden revision" do
      later_secret_reason = "LaterHiddenEditReasonToken"
      later_post = Fabricate(:post, raw: "Initial body")
      later_post.revise(later_post.user, raw: "Body v2", edit_reason: later_secret_reason)
      later_post.revise(later_post.user, raw: "Body v3", edit_reason: later_secret_reason)
      later_post.revise(moderator, raw: "Body v4", edit_reason: "Cleaned reason")
      later_post.revisions.find_by!(number: 4).hide!

      later_json =
        described_class.new(
          later_post.revisions.find_by!(number: 2),
          scope: Guardian.new,
          root: false,
        ).as_json

      earlier_secret_reason = "EarlierHiddenEditReasonToken"
      earlier_post = Fabricate(:post, raw: "Initial body")
      earlier_post.revise(earlier_post.user, raw: "Body v2", edit_reason: earlier_secret_reason)
      earlier_post.revisions.find_by!(number: 2).hide!
      earlier_post.revise(earlier_post.user, raw: "Body v3", edit_reason: earlier_secret_reason)
      earlier_post.revise(moderator, raw: "Body v4", edit_reason: "Cleaned reason")

      earlier_json =
        described_class.new(
          earlier_post.revisions.find_by!(number: 3),
          scope: Guardian.new,
          root: false,
        ).as_json

      expect(later_json).not_to have_key(:edit_reason)
      expect(later_json.to_json).not_to include(later_secret_reason)
      expect(earlier_json).not_to have_key(:edit_reason)
      expect(earlier_json.to_json).not_to include(earlier_secret_reason)
    end

    it "suppresses compared fields displaced by a later hidden revision" do
      SiteSetting.topic_featured_link_enabled = true
      secret_link = "https://secret.example.com/private-path"
      revised_post = Fabricate(:post, raw: "Initial body")
      Fabricate(
        :post_revision,
        post: revised_post,
        number: 2,
        modifications: {
          "featured_link" => [nil, secret_link],
        },
      )
      Fabricate(
        :post_revision,
        post: revised_post,
        number: 3,
        modifications: {
          "raw" => ["Initial body", "Updated body"],
          "cooked" => ["<p>Initial body</p>", "<p>Updated body</p>"],
        },
      )
      Fabricate(
        :post_revision,
        post: revised_post,
        number: 4,
        hidden: true,
        modifications: {
          "featured_link" => [secret_link, nil],
        },
      )
      revised_post.update_columns(version: 4, public_version: 3, raw: "Updated body")

      json =
        described_class.new(
          revised_post.revisions.find_by!(number: 2),
          scope: Guardian.new,
          root: false,
        ).as_json

      expect(json).not_to have_key(:featured_link_changes)
      expect(json.to_json).not_to include(secret_link)
      expect(json[:body_changes]).to be_present
    end

    it "keeps earlier public body diffs visible when a later hidden revision only changes staff tags" do
      SiteSetting.tagging_enabled = true
      staff_tag = Fabricate(:tag, name: "staff-internal")
      Fabricate(:tag_group, permissions: { "staff" => 1 }, tag_names: [staff_tag.name])
      revised_post = Fabricate(:post, raw: "First public body")
      revised_post.revise(revised_post.user, raw: "Second public body")
      revised_post.revise(revised_post.user, raw: "Third public body")
      revised_post.revise(moderator, tags: [staff_tag.name])

      json =
        described_class.new(
          revised_post.revisions.find_by!(number: 2),
          scope: Guardian.new,
          root: false,
        ).as_json

      expect(json).to include(previous_hidden: false, current_hidden: false)
      expect(json.dig(:body_changes, :inline_markdown)).to eq(
        DiscourseDiff.new("First public body", "Second public body").inline_markdown,
      )
    end
  end

  it "keeps all comparison modes available when replacing a long run of blank lines" do
    SiteSetting.editing_grace_period = 0
    revised_post = Fabricate(:post, raw: "Introduction\n" + "\n" * 1000 + "Conclusion")
    revised_post.revise(
      revised_post.user,
      raw: "Introduction\n" + "different\n" * 1000 + "Conclusion",
    )
    revision = revised_post.revisions.find_by!(number: 2)
    json = described_class.new(revision, scope: Guardian.new, root: false).as_json

    expect(json[:body_changes]).to include(
      inline: be_present,
      side_by_side: be_present,
      inline_markdown: be_present,
      side_by_side_markdown: be_present,
    )
  end

  context "with secured categories" do
    fab!(:group)
    fab!(:private_category) { Fabricate(:private_category, group: group) }
    fab!(:post_revision) do
      Fabricate(
        :post_revision,
        post: post,
        modifications: {
          "category_id" => [private_category.id, post.topic.category_id],
        },
      )
    end

    it "returns category changes to staff" do
      json =
        PostRevisionSerializer.new(
          post_revision,
          scope: Guardian.new(Fabricate(:admin)),
          root: false,
        ).as_json

      expect(json[:category_id_changes][:previous]).to eq(private_category.id)
      expect(json[:category_id_changes][:current]).to eq(post.topic.category_id)
    end

    it "does not return all category changes to non-staff" do
      json =
        PostRevisionSerializer.new(
          post_revision,
          scope: Guardian.new(Fabricate(:user)),
          root: false,
        ).as_json

      expect(json[:category_id_changes][:previous]).to eq(nil)
      expect(json[:category_id_changes][:current]).to eq(post.topic.category_id)
    end
  end

  it "handles tags not being an array" do
    pr = Fabricate(:post_revision, post: post, modifications: { "tags" => ["[]", ""] })

    json =
      PostRevisionSerializer.new(pr, scope: Guardian.new(Fabricate(:user)), root: false).as_json

    expect(json[:tags_changes][:previous]).to eq("[]")
    expect(json[:tags_changes][:current]).to eq([])
  end

  it "preserves the revision tag order when filtering visible tags" do
    SiteSetting.tagging_enabled = true
    tags = %w[alpha bravo charlie].map { |name| Fabricate(:tag, name: name) }
    post.topic.tags = tags
    revision =
      Fabricate(
        :post_revision,
        post: post,
        modifications: {
          "tags" => [%w[charlie alpha], %w[alpha bravo charlie]],
        },
      )

    json = described_class.new(revision, scope: Guardian.new, root: false).as_json

    expect(json[:tags_changes]).to eq(previous: %w[charlie alpha], current: %w[alpha bravo charlie])
  end

  context "with hidden tags" do
    fab!(:public_tag) { Fabricate(:tag, name: "public") }
    fab!(:public_tag2) { Fabricate(:tag, name: "visible") }
    fab!(:hidden_tag) { Fabricate(:tag, name: "hidden") }
    fab!(:hidden_tag2) { Fabricate(:tag, name: "secret") }

    fab!(:staff_tag_group) do
      Fabricate(
        :tag_group,
        permissions: {
          "staff" => 1,
        },
        tag_names: [hidden_tag.name, hidden_tag2.name],
      )
    end

    let(:post_revision) do
      Fabricate(
        :post_revision,
        post: post,
        modifications: {
          "tags" => [%w[public hidden], %w[visible hidden]],
        },
      )
    end

    let(:post_revision2) do
      Fabricate(
        :post_revision,
        post: post,
        modifications: {
          "tags" => [%w[visible hidden secret], %w[visible hidden]],
        },
      )
    end

    before do
      SiteSetting.tagging_enabled = true
      post.topic.tags = [public_tag2, hidden_tag]
    end

    it "returns all tag changes to staff" do
      json =
        PostRevisionSerializer.new(
          post_revision,
          scope: Guardian.new(Fabricate(:admin)),
          root: false,
        ).as_json

      expect(json[:tags_changes][:previous]).to contain_exactly(public_tag.name, hidden_tag.name)
      expect(json[:tags_changes][:current]).to contain_exactly(public_tag2.name, hidden_tag.name)
    end

    it "does not return hidden tags to non-staff" do
      json =
        PostRevisionSerializer.new(
          post_revision,
          scope: Guardian.new(Fabricate(:user)),
          root: false,
        ).as_json

      expect(json[:tags_changes][:previous]).to contain_exactly(public_tag.name)
      expect(json[:tags_changes][:current]).to contain_exactly(public_tag2.name)
    end

    it "does not show tag modifications if changes are not visible to the user" do
      json =
        PostRevisionSerializer.new(
          post_revision2,
          scope: Guardian.new(Fabricate(:user)),
          root: false,
        ).as_json

      expect(json[:tags_changes]).to_not be_present
    end
  end

  context "when some tracked topic fields are associations" do
    let(:serializer) { described_class.new(post_revision, scope: guardian, root: false) }
    let(:post_revision) { Fabricate(:post_revision, post:) }
    let(:guardian) { Discourse.system_user.guardian }

    before do
      allow(PostRevisor).to receive(:tracked_topic_fields).and_wrap_original do |original_method|
        original_method.call.merge(allowed_users: -> {}, allowed_groups: -> {})
      end
    end

    it "skips them" do
      expect { serializer.as_json }.not_to raise_error
    end
  end

  describe "unlisted revisions" do
    fab!(:admin)
    fab!(:post_owner, :user)
    fab!(:revised_post) { Fabricate(:post, user: post_owner, raw: "First version") }

    before do
      SiteSetting.editing_grace_period = 0

      revised_post.revise(post_owner, raw: "Second version")
      revised_post.revise(post_owner, raw: "Unlisted version")
      revised_post.revise(post_owner, raw: "Fourth version")
      revised_post.revisions.find_by(number: 3).unlist!
    end

    def serialize(number, guardian: Guardian.new, **options)
      described_class.new(
        revised_post.revisions.find_by(number:),
        scope: guardian,
        root: false,
        **options,
      ).as_json
    end

    it "skips unlisted revisions when non-staff navigate" do
      expect(serialize(2)).to include(
        first_revision: 2,
        next_revision: 4,
        last_revision: 4,
        current_version: 2,
        version_count: 4,
        unlisted_revision_count: 1,
      )
      expect(serialize(4)).to include(previous_revision: 2, current_version: 4, version_count: 4)
    end

    it "diffs each revision against its direct predecessor for every viewer" do
      expected_diffs = {
        2 => ["First version", "Second version"],
        3 => ["Second version", "Unlisted version"],
        4 => ["Unlisted version", "Fourth version"],
      }
      viewers = [
        { guardian: admin.guardian },
        { guardian: Guardian.new },
        { guardian: Guardian.new, include_unlisted: true },
      ]

      viewers.each do |viewer|
        expected_diffs.each do |number, (previous_raw, current_raw)|
          expect(serialize(number, **viewer)[:body_changes][:side_by_side_markdown]).to eq(
            DiscourseDiff.new(previous_raw, current_raw).side_by_side_markdown,
          )
          expect(serialize(number, **viewer)[:body_changes][:inline_markdown]).to eq(
            DiscourseDiff.new(previous_raw, current_raw).inline_markdown,
          )
        end
      end
    end

    it "lets staff navigate every revision" do
      expect(serialize(2, guardian: admin.guardian)).to include(next_revision: 3, version_count: 4)
    end

    it "lets non-staff include unlisted revisions" do
      expect(serialize(2, include_unlisted: true)).to include(next_revision: 3, version_count: 4)
    end

    it "keeps suppressing diffs next to a hidden revision while skipping unlisted ones" do
      revised_post.revise(post_owner, raw: "Fifth version")
      revised_post.revisions.find_by(number: 4).hide!

      expect(serialize(2)).to include(next_revision: 5)
      expect(serialize(2)[:body_changes][:side_by_side_markdown]).to eq(
        DiscourseDiff.new("First version", "Second version").side_by_side_markdown,
      )
      expect(serialize(3)).to include(current_hidden: true, body_changes: nil)
      expect(serialize(5)).to include(
        previous_revision: 2,
        previous_hidden: true,
        body_changes: nil,
      )
    end

    it "renders an unlisted revision opened directly" do
      json = serialize(3)

      expect(json).to include(
        unlisted: true,
        current_revision: 3,
        previous_revision: 2,
        next_revision: 4,
      )
    end
  end

  describe "post locale edits" do
    it "returns the locale changes when set to nothing" do
      post_revision =
        Fabricate(:post_revision, post: post, modifications: { "locale" => ["ja", ""] })

      json =
        PostRevisionSerializer.new(
          post_revision,
          scope: Guardian.new(Fabricate(:user)),
          root: false,
        ).as_json

      expect(json[:locale_changes][:previous]).to eq("ja")
      expect(json[:locale_changes][:current]).to eq(nil)
    end

    it "returns the locale changes when set from nothing to something" do
      post.update!(locale: "ja")
      post_revision =
        Fabricate(:post_revision, post: post, modifications: { "locale" => ["", "ja"] })

      json =
        PostRevisionSerializer.new(
          post_revision,
          scope: Guardian.new(Fabricate(:user)),
          root: false,
        ).as_json

      expect(json[:locale_changes][:previous]).to eq(nil)
      expect(json[:locale_changes][:current]).to eq("ja")
    end
  end

  describe "reply_to_post_number edits" do
    fab!(:topic)
    fab!(:op) { Fabricate(:post, topic: topic, post_number: 1) }
    fab!(:other_parent) { Fabricate(:post, topic: topic, post_number: 2) }
    fab!(:subject_post) do
      Fabricate(
        :post,
        topic: topic,
        post_number: 3,
        version: 2,
        reply_to_post_number: other_parent.post_number,
      )
    end

    def serialize(revision)
      PostRevisionSerializer.new(
        revision,
        scope: Guardian.new(Fabricate(:user)),
        root: false,
      ).as_json
    end

    it "exposes the change with user info enrichment when the target still exists" do
      revision =
        Fabricate(
          :post_revision,
          post: subject_post,
          modifications: {
            "reply_to_post_number" => [op.post_number, other_parent.post_number],
          },
        )

      json = serialize(revision)

      expect(json[:reply_to_post_number_changes][:previous][:post_number]).to eq(op.post_number)
      expect(json[:reply_to_post_number_changes][:previous][:username]).to eq(
        op.user.username_lower,
      )
      expect(json[:reply_to_post_number_changes][:current][:post_number]).to eq(
        other_parent.post_number,
      )
      expect(json[:reply_to_post_number_changes][:current][:username]).to eq(
        other_parent.user.username_lower,
      )
    end

    it "returns nil on the side that has no reply target" do
      revision =
        Fabricate(
          :post_revision,
          post: subject_post,
          modifications: {
            "reply_to_post_number" => [nil, other_parent.post_number],
          },
        )

      json = serialize(revision)

      expect(json[:reply_to_post_number_changes][:previous]).to be_nil
      expect(json[:reply_to_post_number_changes][:current][:post_number]).to eq(
        other_parent.post_number,
      )
    end

    it "omits the field when reply_to_post_number didn't change" do
      revision =
        Fabricate(:post_revision, post: subject_post, modifications: { "raw" => %w[old new] })

      json = serialize(revision)

      expect(json).not_to have_key(:reply_to_post_number_changes)
    end

    it "omits target info for a reply target the viewer cannot see" do
      SiteSetting.whispers_allowed_groups = Group::AUTO_GROUPS[:staff]
      whisper =
        Fabricate(
          :post,
          topic: topic,
          post_number: 4,
          post_type: Post.types[:whisper],
          user: Fabricate(:user),
        )
      subject_post.update!(reply_to_post_number: whisper.post_number)

      revision =
        Fabricate(
          :post_revision,
          post: subject_post,
          modifications: {
            "reply_to_post_number" => [other_parent.post_number, whisper.post_number],
          },
        )

      json =
        PostRevisionSerializer.new(
          revision,
          scope: Guardian.new(Fabricate(:user)),
          root: false,
        ).as_json

      expect(json[:reply_to_post_number_changes][:previous][:post_number]).to eq(
        other_parent.post_number,
      )
      expect(json[:reply_to_post_number_changes][:current]).to be_nil
    end
  end
end

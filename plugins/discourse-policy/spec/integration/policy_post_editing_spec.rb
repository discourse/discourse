# frozen_string_literal: true

RSpec.describe "Policy post editing" do
  fab!(:group)
  fab!(:user1, :user)
  fab!(:user2, :user)

  before do
    enable_current_plugin
    Jobs.run_immediately!
    group.add(user1)
    group.add(user2)
  end

  let(:raw) { <<~MD }
      [policy group=#{group.name}]
      I always open **doors**!
      [/policy]
    MD

  describe "policy validation" do
    fab!(:admin)
    fab!(:editor, :trust_level_4)
    fab!(:audience_group, :group)
    fab!(:target_group, :group)
    fab!(:post) { Fabricate(:post, user: admin, raw: "Original content") }

    before do
      audience_group.add(editor)
      target_group.add_owner(admin)
    end

    it "prevents a policy editor from redirecting a group grant to themselves" do
      SiteSetting.create_policy_allowed_groups = "#{audience_group.id}"
      policy_post = create_post(user: admin, raw: <<~MD)
        [policy group=#{group.name} add-users-to-group=#{target_group.name}]
        I agree
        [/policy]
      MD
      original_raw = policy_post.raw

      sign_in(editor)
      put "/posts/#{policy_post.id}.json",
          params: {
            post: {
              raw: original_raw.sub("group=#{group.name}", "groups=#{audience_group.name}"),
            },
          }

      aggregate_failures do
        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to include(
          I18n.t("discourse_policy.errors.no_policy_permission"),
        )
        expect(policy_post.reload.raw).to eq(original_raw)

        put "/policy/accept.json", params: { post_id: policy_post.id }
        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to include(
          I18n.t("discourse_policy.errors.user_missing"),
        )
        expect(target_group.users.exists?(editor.id)).to eq(false)
      end
    end

    it "keeps the previous policy when processing an edit fails" do
      SiteSetting.create_policy_allowed_groups = "#{audience_group.id}"
      policy_post = create_post(user: admin, raw: <<~MD)
        [policy group=#{group.name} add-users-to-group=#{target_group.name}]
        I agree
        [/policy]
      MD

      Jobs.run_later!
      sign_in(editor)
      put "/posts/#{policy_post.id}.json", params: { post: { raw: <<~MD } }
        [policy group=#{audience_group.name} renew=2147483648]
        I agree
        [/policy]
      MD

      expect(response.status).to eq(200)

      expect { Jobs::ProcessPost.new.execute(post_id: policy_post.id, cook: true) }.to raise_error(
        ActiveModel::RangeError,
      )

      put "/policy/accept.json", params: { post_id: policy_post.id }

      aggregate_failures do
        expect(response.status).to eq(422)
        expect(policy_post.reload.post_policy.groups).to contain_exactly(group)
        expect(target_group.users.exists?(editor.id)).to eq(false)
      end
    end

    it "rejects an HTML policy from an editor without policy permissions" do
      raw = <<~HTML
        <div class="policy" data-group="#{audience_group.name}" data-add-users-to-group="#{target_group.name}">
        I agree
        </div>
      HTML

      sign_in(editor)
      put "/posts/#{post.id}.json", params: { post: { raw: raw } }

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"]).to include(
        I18n.t("discourse_policy.errors.no_policy_permission"),
      )
      expect(post.reload.raw).to eq("Original content")
      expect(post.post_policy).to be_nil
    end
  end

  describe "wiki policy posts" do
    fab!(:admin)

    let(:policy_post) { create_post(user: admin, raw: raw) }

    it "rejects making a policy post a wiki while allowing quoted policy markup" do
      sign_in(admin)

      put "/posts/#{policy_post.id}/wiki.json", params: { wiki: "true" }

      aggregate_failures do
        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to include(
          I18n.t("discourse_policy.errors.policy_cannot_be_wiki"),
        )
        expect(policy_post.reload).not_to be_wiki
      end

      quoted_policy_post = create_post(user: admin, raw: <<~MD)
        [quote="someone, post:1, topic:1"]
        #{raw}
        [/quote]
      MD

      put "/posts/#{quoted_policy_post.id}/wiki.json", params: { wiki: "true" }

      aggregate_failures do
        expect(response.status).to eq(200)
        expect(response.body).to be_blank
        expect(quoted_policy_post.reload).to be_wiki
      end
    end

    it "prevents a wiki editor from activating a code-hidden policy through hotlinked image rewriting" do
      tl1_user = Fabricate(:user, trust_level: TrustLevel[1])
      target_group = Fabricate(:group)
      private_category = Fabricate(:private_category, group: target_group)
      private_topic = Fabricate(:topic, category: private_category, user: admin)
      private_post = Fabricate(:post, topic: private_topic, user: admin, raw: "Secret content")
      wiki_post = Fabricate(:post, user: admin, wiki: true, raw: "Initial wiki content")
      image_url = "http://example.com/hotlinked.png"
      image_upload = Fabricate(:upload)

      PostHotlinkedMedia.create!(
        post: wiki_post,
        url: PostHotlinkedMedia.normalize_src(image_url),
        upload: image_upload,
        status: :downloaded,
      )

      sign_in(tl1_user)
      get "/t/#{private_topic.id}.json"
      expect(response.status).to eq(404)

      edited_raw = <<~MD
        [code]
        ![alt\\'](#{image_url})
        [policy group=trust_level_1 add-users-to-group=#{target_group.name}]
        I agree
        [/policy]
        [/code]
        hello
      MD

      put "/posts/#{wiki_post.id}.json", params: { post: { raw: edited_raw } }
      expect(response.status).to eq(200)

      Jobs::UpdateHotlinkedRaw.new.execute(post_id: wiki_post.id)
      Jobs::ProcessPost.new.execute(post_id: wiki_post.id, cook: true)

      wiki_post.reload
      expect(wiki_post.raw).to include("![alt\\'](#{image_upload.short_url})")
      expect(wiki_post.post_policy).to be_nil

      put "/policy/accept.json", params: { post_id: wiki_post.id }
      expect(response.status).to eq(422)
      expect(target_group.users.exists?(tl1_user.id)).to eq(false)

      get "/t/#{private_topic.id}.json"
      expect(response.status).to eq(404)
      expect(response.body).not_to include(private_post.raw)
    end
  end
end

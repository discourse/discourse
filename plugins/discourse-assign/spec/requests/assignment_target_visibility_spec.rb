# frozen_string_literal: true

RSpec.describe "Assignment target visibility" do
  fab!(:assign_group, :group)
  fab!(:participant) { Fabricate(:user, groups: [assign_group]) }
  fab!(:outsider) { Fabricate(:user, groups: [assign_group]) }
  fab!(:recipient, :user)
  fab!(:private_message_post) do
    Fabricate(:private_message_post, user: participant, recipient: recipient)
  end

  let(:private_message) { private_message_post.topic }

  def post_stream
    response.parsed_body.dig("post_stream", "posts")
  end

  def post_stream_cooked
    post_stream.map { |post| post["cooked"] }
  end

  before do
    SiteSetting.assign_enabled = true
    SiteSetting.assign_allowed_on_groups = assign_group.id.to_s
  end

  it "does not broadcast an assignment note to an assigner who cannot see the target" do
    channel = "/staff/topic-assignment"
    category_group = Fabricate(:group)
    private_category = Fabricate(:private_category, group: category_group)
    category_group.add(participant)
    restricted_topic = Fabricate(:topic_with_op, category: private_category, user: participant)

    [private_message, restricted_topic].each do |target|
      note = "confidential note #{SecureRandom.hex}"
      last_id = MessageBus.last_id(channel)

      sign_in(participant)
      put "/assign/assign.json",
          params: {
            target_id: target.id,
            target_type: "Topic",
            username: participant.username,
            note: note,
          }
      expect(response.status).to eq(200)

      sign_in(outsider)
      expect(outsider.guardian.can_see_topic?(target)).to eq(false)
      get "/t/#{target.id}.json"
      expect(response.status).to eq(404)

      expect(channel_messages(outsider, channel, last_id)).to be_empty
      expect(
        channel_messages(participant, channel, last_id).map do |message|
          message.dig("data", "assignment_note")
        end,
      ).to include(note)
    end
  end

  describe "post assignments in topic JSON" do
    fab!(:admin)
    fab!(:topic)
    fab!(:whisper) { Fabricate(:post, topic: topic, user: admin, post_type: Post.types[:whisper]) }

    before { SiteSetting.whispers_allowed_groups = Group::AUTO_GROUPS[:staff].to_s }

    it "does not expose a whisper assignment in topic JSON or topic lists" do
      note = "confidential whisper note #{SecureRandom.hex}"

      sign_in(admin)
      put "/assign/assign.json",
          params: {
            target_id: whisper.id,
            target_type: "Post",
            username: admin.username,
            note: note,
          }
      expect(response.status).to eq(200)

      sign_in(outsider)
      expect(outsider.guardian.can_see_post?(whisper.reload)).to eq(false)
      get "/t/#{topic.id}.json"
      expect(response.status).to eq(200)
      expect(post_stream.map { |post| post["id"] }).not_to include(whisper.id)
      expect(response.parsed_body["indirectly_assigned_to"]).to be_blank

      get "/latest.json"
      expect(topic_from(response.parsed_body.dig("topic_list", "topics"))).not_to have_key(
        "indirectly_assigned_to",
      )

      sign_in(admin)
      get "/t/#{topic.id}.json"
      expect(
        response.parsed_body.dig("indirectly_assigned_to", whisper.id.to_s, "assignment_note"),
      ).to eq(note)

      get "/latest.json"
      expect(
        topic_from(response.parsed_body.dig("topic_list", "topics")).dig(
          "indirectly_assigned_to",
          whisper.id.to_s,
          "assigned_to",
          "username",
        ),
      ).to eq(admin.username)
    end

    it "does not broadcast whisper assignment or unassignment to an assigner who cannot see the post" do
      channel = "/staff/topic-assignment"
      note = "confidential whisper note #{SecureRandom.hex}"
      last_id = MessageBus.last_id(channel)

      sign_in(admin)
      put "/assign/assign.json",
          params: {
            target_id: whisper.id,
            target_type: "Post",
            username: admin.username,
            note: note,
          }
      expect(response.status).to eq(200)
      expect(channel_messages(outsider, channel, last_id)).to be_empty

      last_id = MessageBus.last_id(channel)
      sign_in(admin)
      put "/assign/unassign.json", params: { target_id: whisper.id, target_type: "Post" }
      expect(response.status).to eq(200)
      expect(channel_messages(outsider, channel, last_id)).to be_empty
    end

    def topic_from(topics)
      topics.find { |item| item["id"] == topic.id }
    end

    context "with assigns_public enabled" do
      before { SiteSetting.assigns_public = true }

      it "does not expose whisper assignment or unassignment tracking to non-whisperers" do
        note = "confidential whisper note #{SecureRandom.hex}"
        updated_note = "updated whisper note #{SecureRandom.hex}"

        sign_in(admin)
        put "/assign/assign.json",
            params: {
              target_id: whisper.id,
              target_type: "Post",
              username: admin.username,
              note: note,
            }
        expect(response.status).to eq(200)

        put "/assign/assign.json",
            params: {
              target_id: whisper.id,
              target_type: "Post",
              username: admin.username,
              note: updated_note,
            }
        expect(response.status).to eq(200)

        sign_in(outsider)
        get "/t/#{topic.id}.json"
        expect(response.status).to eq(200)
        expect(post_stream_cooked.join).not_to include(note)
        expect(post_stream_cooked.join).not_to include(updated_note)

        sign_in(admin)
        get "/t/#{topic.id}.json"
        expect(post_stream_cooked.join).to include(updated_note)

        put "/assign/unassign.json", params: { target_id: whisper.id, target_type: "Post" }
        expect(response.status).to eq(200)
        get "/t/#{topic.id}.json"
        expect(post_stream.map { |post| post["action_code_path"] }).to include("/p/#{whisper.id}")

        sign_in(outsider)
        get "/t/#{topic.id}.json"
        expect(post_stream.map { |post| post["action_code_path"] }).not_to include(
          "/p/#{whisper.id}",
        )
      end

      it "keeps public tracking posts for posts the whole topic audience can see" do
        note = "public assignment note #{SecureRandom.hex}"
        post = Fabricate(:post, topic: topic, user: admin)

        sign_in(admin)
        put "/assign/assign.json",
            params: {
              target_id: post.id,
              target_type: "Post",
              username: admin.username,
              note: note,
            }
        expect(response.status).to eq(200)

        sign_in(outsider)
        get "/t/#{topic.id}.json"
        expect(post_stream_cooked.join).to include(note)
      end
    end
  end

  describe "tracking posts for post targets the topic audience cannot see" do
    fab!(:admin)
    fab!(:topic)
    fab!(:hidden_post) { Fabricate(:post, topic: topic, user: admin, hidden: true) }
    fab!(:whisper_group, :group)
    fab!(:whisper_reader) { Fabricate(:user, groups: [whisper_group]) }

    before do
      SiteSetting.assigns_public = true
      SiteSetting.whispers_allowed_groups = whisper_group.id.to_s
    end

    it "does not expose a hidden post's assignment note, updated note, or link to whisperers" do
      note = "hidden post note #{SecureRandom.hex}"
      updated_note = "updated hidden note #{SecureRandom.hex}"

      sign_in(admin)
      put "/assign/assign.json",
          params: {
            target_id: hidden_post.id,
            target_type: "Post",
            username: admin.username,
            note: note,
          }
      expect(response.status).to eq(200)

      put "/assign/assign.json",
          params: {
            target_id: hidden_post.id,
            target_type: "Post",
            username: admin.username,
            note: updated_note,
          }
      expect(response.status).to eq(200)

      sign_in(whisper_reader)
      expect(whisper_reader.guardian.can_see_post?(hidden_post.reload)).to eq(false)
      get "/t/#{topic.id}.json"
      expect(response.status).to eq(200)

      expect(post_stream_cooked.join).not_to include(note)
      expect(post_stream_cooked.join).not_to include(updated_note)
      expect(post_stream.map { |post| post["action_code_path"] }).not_to include(
        "/p/#{hidden_post.id}",
      )
    end
  end

  describe "private message assignment tracking" do
    fab!(:assignee_group) { Fabricate(:group, assignable_level: Group::ALIAS_LEVELS[:everyone]) }
    let(:channel) { "/private-messages/assigned" }

    before do
      Jobs.run_immediately!
      assignee_group.add(participant)
    end

    def assign_pm_to_group
      sign_in(participant)
      put "/assign/assign.json",
          params: {
            target_id: private_message.id,
            target_type: "Topic",
            group_name: assignee_group.name,
          }
      expect(response.status).to eq(200)
    end

    it "does not deliver unassign tracking to a group member who cannot see the PM" do
      assign_pm_to_group

      assignee_group.add(outsider)
      expect(outsider.guardian.can_see_topic?(private_message)).to eq(false)

      last_id = MessageBus.last_id(channel)
      put "/assign/unassign.json", params: { target_id: private_message.id, target_type: "Topic" }
      expect(response.status).to eq(200)

      expect(channel_messages(outsider, channel, last_id)).to be_empty
      expect(channel_messages(participant, channel, last_id)).to include(
        include("data" => { "topic_id" => private_message.id }),
      )
    end

    it "does not deliver archive tracking to a group member who cannot see the PM" do
      assign_pm_to_group

      acting_group = Fabricate(:group)
      actor = Fabricate(:user, groups: [acting_group])
      private_message.topic_allowed_groups.create!(group: acting_group)
      assignee_group.add(outsider)
      expect(outsider.guardian.can_see_topic?(private_message)).to eq(false)

      last_id = MessageBus.last_id(channel)
      sign_in(actor)
      put "/t/#{private_message.id}/archive-message.json"
      expect(response.status).to eq(200)

      expect(channel_messages(outsider, channel, last_id)).to be_empty
      expect(channel_messages(participant, channel, last_id)).to include(
        include("data" => { "topic_id" => private_message.id }),
      )
    end
  end

  describe "group assignment counts" do
    fab!(:counted_group) { Fabricate(:group, assignable_level: Group::ALIAS_LEVELS[:everyone]) }
    fab!(:counted_member) { Fabricate(:user, groups: [counted_group]) }
    fab!(:hidden_category_group, :group)
    fab!(:hidden_category) { Fabricate(:private_category, group: hidden_category_group) }
    fab!(:visible_topic, :topic)
    fab!(:hidden_topic) { Fabricate(:topic_with_op, category: hidden_category) }
    fab!(:hidden_private_message) { Fabricate(:private_message_post, user: recipient).topic }
    fab!(:admin)

    before do
      Fabricate(
        :topic_assignment,
        topic: visible_topic,
        target: visible_topic,
        assigned_to: counted_member,
        assigned_by_user: participant,
      )
      Fabricate(
        :topic_assignment,
        topic: hidden_topic,
        target: hidden_topic,
        assigned_to: counted_member,
        assigned_by_user: participant,
      )
      Fabricate(
        :topic_assignment,
        topic: hidden_private_message,
        target: hidden_private_message,
        assigned_to: counted_group,
        assigned_by_user: participant,
      )
    end

    def expect_group_counts(member:, total:, group:)
      get "/assign/members/#{counted_group.name}.json"
      expect(response.status).to eq(200)
      expect(
        response.parsed_body["members"].find { |m| m["id"] == counted_member.id }[
          "assignments_count"
        ],
      ).to eq(member)
      expect(response.parsed_body["assignment_count"]).to eq(total)
      expect(response.parsed_body["group_assignment_count"]).to eq(group)

      get "/g/#{counted_group.name}.json"
      expect(response.parsed_body.dig("group", "assignment_count")).to eq(total)
    end

    it "scopes the group counts to topics the assigner can see" do
      sign_in(outsider)
      expect(outsider.guardian.can_see_topic?(hidden_topic)).to eq(false)
      expect(outsider.guardian.can_see_topic?(hidden_private_message)).to eq(false)
      expect_group_counts(member: 1, total: 1, group: 0)

      sign_in(admin)
      expect_group_counts(member: 2, total: 3, group: 1)
    end

    it "counts assignments in private messages the assigner participates in" do
      hidden_private_message.topic_allowed_users.create!(user: participant)

      sign_in(participant)
      expect(participant.guardian.can_see_topic?(hidden_private_message)).to eq(true)
      expect_group_counts(member: 1, total: 2, group: 1)
    end

    context "with assignments to invisible posts and shared drafts" do
      fab!(:shared_drafts_category, :category)
      fab!(:member_shared_draft_topic) do
        Fabricate(:topic, category: shared_drafts_category, user: admin)
      end
      fab!(:group_shared_draft_topic) do
        Fabricate(:topic, category: shared_drafts_category, user: admin)
      end
      fab!(:member_whisper) do
        Fabricate(:post, topic: visible_topic, user: admin, post_type: Post.types[:whisper])
      end
      fab!(:group_whisper) do
        Fabricate(:post, topic: visible_topic, user: admin, post_type: Post.types[:whisper])
      end

      before do
        SiteSetting.whispers_allowed_groups = Group::AUTO_GROUPS[:staff].to_s
        SiteSetting.shared_drafts_category = shared_drafts_category.id
        Fabricate(:shared_draft, topic: member_shared_draft_topic, category: shared_drafts_category)
        Fabricate(:shared_draft, topic: group_shared_draft_topic, category: shared_drafts_category)
        Fabricate(
          :post_assignment,
          post: member_whisper,
          assigned_to: counted_member,
          assigned_by_user: participant,
        )
        Fabricate(
          :post_assignment,
          post: group_whisper,
          assigned_to: counted_group,
          assigned_by_user: participant,
        )
        Fabricate(
          :topic_assignment,
          topic: member_shared_draft_topic,
          target: member_shared_draft_topic,
          assigned_to: counted_member,
          assigned_by_user: participant,
        )
        Fabricate(
          :topic_assignment,
          topic: group_shared_draft_topic,
          target: group_shared_draft_topic,
          assigned_to: counted_group,
          assigned_by_user: participant,
        )
      end

      it "scopes counts to posts and shared drafts the assigner can see" do
        sign_in(outsider)
        expect(outsider.guardian.can_see_post?(member_whisper)).to eq(false)
        expect(outsider.guardian.can_see_post?(group_whisper)).to eq(false)
        expect(outsider.guardian.can_see_topic?(member_shared_draft_topic)).to eq(false)
        expect(outsider.guardian.can_see_topic?(group_shared_draft_topic)).to eq(false)
        expect_group_counts(member: 1, total: 1, group: 0)

        sign_in(admin)
        expect_group_counts(member: 4, total: 7, group: 3)
      end
    end
  end

  describe "assignment filters" do
    before { SearchIndexer.enable }

    fab!(:admin)
    let!(:admin_topic) { Fabricate(:topic_with_op) }
    let!(:admin_whisper) do
      Fabricate(:post, topic: admin_topic, user: admin, post_type: Post.types[:whisper])
    end
    let!(:visible_assigned_topic) { Fabricate(:topic_with_op) }

    before do
      SiteSetting.whispers_allowed_groups = Group::AUTO_GROUPS[:staff].to_s

      Fabricate(
        :post_assignment,
        post: admin_whisper,
        assigned_to: recipient,
        assigned_by_user: admin,
      )
      Fabricate(
        :topic_assignment,
        topic: visible_assigned_topic,
        target: visible_assigned_topic,
        assigned_to: recipient,
        assigned_by_user: admin,
      )
    end

    def filter_ids(query)
      get "/filter.json", params: { q: query }
      expect(response.status).to eq(200)
      response.parsed_body.dig("topic_list", "topics").map { |topic| topic["id"] }
    end

    def latest_assigned_ids(assigned)
      get "/latest.json", params: { assigned: assigned }
      expect(response.status).to eq(200)
      response.parsed_body.dig("topic_list", "topics").map { |topic| topic["id"] }
    end

    def search_topic_ids(term)
      get "/search/query.json", params: { term: term }
      expect(response.status).to eq(200)
      response.parsed_body["posts"].map { |post| post["topic_id"] }.uniq
    end

    it "scopes /filter assignment predicates to readable targets" do
      sign_in(outsider)
      expect(outsider.guardian.can_see_post?(admin_whisper)).to eq(false)
      expect(filter_ids("assigned:#{recipient.username}")).to contain_exactly(
        visible_assigned_topic.id,
      )
      expect(filter_ids("assigned:*")).to contain_exactly(visible_assigned_topic.id)
      expect(filter_ids("assigned:nobody")).to contain_exactly(admin_topic.id)
      expect(filter_ids("-assigned:#{recipient.username}")).to contain_exactly(admin_topic.id)

      sign_in(admin)
      expect(admin.guardian.can_see_post?(admin_whisper)).to eq(true)
      expect(filter_ids("assigned:#{recipient.username}")).to contain_exactly(
        admin_topic.id,
        visible_assigned_topic.id,
      )
      expect(filter_ids("assigned:nobody")).to be_empty
      expect(filter_ids("-assigned:#{recipient.username}")).to be_empty
    end

    it "matches a named assignee only through an assignment whose target is readable" do
      hidden_assignee = Fabricate(:user)
      mixed_topic = Fabricate(:topic_with_op)
      mixed_whisper =
        Fabricate(:post, topic: mixed_topic, user: admin, post_type: Post.types[:whisper])
      Fabricate(
        :topic_assignment,
        topic: mixed_topic,
        target: mixed_topic,
        assigned_to: recipient,
        assigned_by_user: admin,
      )
      Fabricate(
        :post_assignment,
        post: mixed_whisper,
        assigned_to: hidden_assignee,
        assigned_by_user: admin,
      )

      sign_in(outsider)
      expect(outsider.guardian.can_see_post?(mixed_whisper)).to eq(false)
      expect(filter_ids("assigned:#{hidden_assignee.username}")).not_to include(mixed_topic.id)
      expect(filter_ids("-assigned:#{hidden_assignee.username}")).to include(mixed_topic.id)
      expect(filter_ids("assigned:#{recipient.username}")).to include(mixed_topic.id)

      sign_in(admin)
      expect(admin.guardian.can_see_post?(mixed_whisper)).to eq(true)
      expect(filter_ids("assigned:#{hidden_assignee.username}")).to include(mixed_topic.id)
    end

    it "does not match a topic by an unreadable whisper assignment in topic lists" do
      sign_in(outsider)
      expect(latest_assigned_ids(recipient.username)).to contain_exactly(visible_assigned_topic.id)
      expect(latest_assigned_ids("nobody")).to contain_exactly(admin_topic.id)

      sign_in(admin)
      expect(latest_assigned_ids(recipient.username)).to contain_exactly(
        admin_topic.id,
        visible_assigned_topic.id,
      )
      expect(latest_assigned_ids("nobody")).to be_empty
    end

    it "does not match posts by an unreadable whisper assignment in advanced search" do
      sign_in(outsider)
      expect(search_topic_ids("assigned:#{recipient.username}")).to contain_exactly(
        visible_assigned_topic.id,
      )
      expect(search_topic_ids("in:assigned")).to contain_exactly(visible_assigned_topic.id)
      expect(search_topic_ids("in:unassigned")).to contain_exactly(admin_topic.id)

      sign_in(admin)
      expect(search_topic_ids("assigned:#{recipient.username}")).to contain_exactly(
        admin_topic.id,
        visible_assigned_topic.id,
      )
      expect(search_topic_ids("in:unassigned")).to be_empty
    end
  end

  describe "post assignment fields in the post stream" do
    fab!(:admin)
    fab!(:topic, :topic_with_op)
    fab!(:hidden_post) { Fabricate(:post, topic: topic, user: admin, hidden: true) }
    fab!(:hidden_reader_group, :group)
    fab!(:hidden_reader) { Fabricate(:user, groups: [hidden_reader_group, assign_group]) }
    fab!(:member, :user)
    let(:note) { "hidden reply note #{SecureRandom.hex}" }
    let(:assignment_fields) do
      %w[assigned_to_user assigned_to_group assignment_note assignment_status]
    end

    before do
      SiteSetting.enable_assign_status = true
      SiteSetting.hidden_post_visible_groups = hidden_reader_group.id.to_s

      sign_in(admin)
      put "/assign/assign.json",
          params: {
            target_id: hidden_post.id,
            target_type: "Post",
            username: hidden_reader.username,
            note: note,
            status: "In Progress",
          }
      expect(response.status).to eq(200)
    end

    def stream_post(id)
      response.parsed_body.dig("post_stream", "posts").find { |post| post["id"] == id }
    end

    it "omits assignment fields from hidden post placeholders for unreadable readers" do
      sign_in(outsider)
      expect(outsider.guardian.can_see_post?(hidden_post.reload)).to eq(false)

      get "/t/#{topic.id}.json"
      expect(response.status).to eq(200)
      expect(stream_post(hidden_post.id)["cooked_hidden"]).to eq(true)
      expect(stream_post(hidden_post.id).keys).not_to include(*assignment_fields)

      get "/t/#{topic.id}/posts.json", params: { post_ids: [hidden_post.id] }
      expect(response.status).to eq(200)
      expect(stream_post(hidden_post.id)["cooked_hidden"]).to eq(true)
      expect(stream_post(hidden_post.id).keys).not_to include(*assignment_fields)

      SiteSetting.assigns_public = true
      sign_in(member)
      expect(member.guardian.can_see_post?(hidden_post.reload)).to eq(false)
      get "/t/#{topic.id}.json"
      expect(response.status).to eq(200)
      expect(stream_post(hidden_post.id)["cooked_hidden"]).to eq(true)
      expect(stream_post(hidden_post.id).keys).not_to include(*assignment_fields)
    end

    it "keeps the assignment fields for a reader who can see the post" do
      sign_in(hidden_reader)
      expect(hidden_reader.guardian.can_see_post?(hidden_post.reload)).to eq(true)

      get "/t/#{topic.id}.json"
      expect(response.status).to eq(200)

      post = stream_post(hidden_post.id)
      expect(post["can_see_hidden_post"]).to eq(true)
      expect(post["assignment_note"]).to eq(note)
      expect(post.dig("assigned_to_user", "id")).to eq(hidden_reader.id)
      expect(post["assignment_status"]).to eq("In Progress")
    end

    it "omits an assigned group from a hidden post placeholder" do
      assignee_group = Fabricate(:group, assignable_level: Group::ALIAS_LEVELS[:everyone])

      sign_in(admin)
      put "/assign/assign.json",
          params: {
            target_id: hidden_post.id,
            target_type: "Post",
            group_name: assignee_group.name,
          }
      expect(response.status).to eq(200)

      sign_in(outsider)
      get "/t/#{topic.id}.json"
      expect(response.status).to eq(200)
      expect(stream_post(hidden_post.id)["cooked_hidden"]).to eq(true)
      expect(stream_post(hidden_post.id)).not_to have_key("assigned_to_group")

      sign_in(hidden_reader)
      get "/t/#{topic.id}.json"
      expect(stream_post(hidden_post.id).dig("assigned_to_group", "name")).to eq(
        assignee_group.name,
      )
    end
  end

  describe "automatic groups used for category moderation" do
    fab!(:admin)
    fab!(:category, :category)
    fab!(:hidden_post) do
      Fabricate(
        :post,
        topic: Fabricate(:topic, category: category),
        user: participant,
        hidden: true,
      )
    end
    let(:note) { "automatic moderation group note #{SecureRandom.hex}" }

    before do
      SiteSetting.enable_category_group_moderation = true
      CategoryModerationGroup.create!(
        category: category,
        group: Group.find(Group::AUTO_GROUPS[:logged_in_users]),
      )
    end

    it "does not broadcast a hidden post note to assigners who cannot see the post" do
      channel = "/staff/topic-assignment"
      last_id = MessageBus.last_id(channel)

      sign_in(admin)
      put "/assign/assign.json",
          params: {
            target_id: hidden_post.id,
            target_type: "Post",
            username: participant.username,
            note: note,
          }
      expect(response.status).to eq(200)

      expect(outsider.guardian.can_see_post?(hidden_post.reload)).to eq(false)
      expect(channel_messages(outsider, channel, last_id)).to be_empty
      expect(
        channel_messages(participant, channel, last_id).map do |m|
          m.dig("data", "assignment_note")
        end,
      ).to include(note)
    end
  end

  describe "private message tracking for post assignments" do
    fab!(:admin)
    fab!(:whisper_group, :group)
    fab!(:whisper_reader) { Fabricate(:user, groups: [whisper_group]) }
    fab!(:assignee_group) { Fabricate(:group, assignable_level: Group::ALIAS_LEVELS[:everyone]) }
    let(:channel) { "/private-messages/assigned" }
    let!(:whisper_post) do
      Fabricate(:post, topic: private_message, user: admin, post_type: Post.types[:whisper])
    end

    before do
      Jobs.run_immediately!
      SiteSetting.whispers_allowed_groups = whisper_group.id.to_s
      private_message.topic_allowed_groups.create!(group: assignee_group)
      assignee_group.add(whisper_reader)
    end

    it "does not deliver unassign tracking to a member who cannot see the assigned post" do
      sign_in(admin)
      put "/assign/assign.json",
          params: {
            target_id: whisper_post.id,
            target_type: "Post",
            group_name: assignee_group.name,
          }
      expect(response.status).to eq(200)

      assignee_group.add(outsider)
      expect(outsider.guardian.can_see_topic?(private_message)).to eq(true)
      expect(outsider.guardian.can_see_post?(whisper_post.reload)).to eq(false)

      last_id = MessageBus.last_id(channel)
      put "/assign/unassign.json", params: { target_id: whisper_post.id, target_type: "Post" }
      expect(response.status).to eq(200)

      expect(channel_messages(outsider, channel, last_id)).to be_empty
      expect(channel_messages(whisper_reader, channel, last_id)).to include(
        include("data" => { "topic_id" => private_message.id }),
      )
    end
  end

  describe "review queue assignment filter" do
    fab!(:admin)
    fab!(:moderator)
    fab!(:whisper_group, :group)
    fab!(:assignee) { Fabricate(:user, groups: [assign_group, whisper_group]) }
    fab!(:topic, :topic_with_op)
    let!(:whisper) { Fabricate(:post, topic: topic, user: admin, post_type: Post.types[:whisper]) }
    let!(:flagged_post) { Fabricate(:post, topic: topic, user: participant) }
    let!(:reviewable) { Fabricate(:reviewable_flagged_post, target: flagged_post) }

    before do
      SiteSetting.whispers_allowed_groups = whisper_group.id.to_s

      sign_in(admin)
      put "/assign/assign.json",
          params: {
            target_id: whisper.id,
            target_type: "Post",
            username: assignee.username,
          }
      expect(response.status).to eq(200)
    end

    def assigned_to_filter(username)
      { additional_filters: { assigned_to: username }.to_json }
    end

    it "scopes review queue assignment filters to readable assignments" do
      sign_in(moderator)
      expect(moderator.guardian.can_see_post?(whisper.reload)).to eq(false)
      get "/review.json", params: assigned_to_filter(assignee.username)
      expect(response.status).to eq(200)
      expect(response.parsed_body["reviewables"].map { |reviewable| reviewable["id"] }).to be_empty

      sign_in(admin)
      expect(admin.guardian.can_see_post?(whisper.reload)).to eq(true)
      get "/review.json", params: assigned_to_filter(assignee.username)
      expect(response.status).to eq(200)
      expect(response.parsed_body["reviewables"].map { |reviewable| reviewable["id"] }).to include(
        reviewable.id,
      )
    end
  end

  describe "tracking posts following the target's current visibility" do
    fab!(:admin)
    fab!(:topic, :topic_with_op)
    let(:note) { "assignment note #{SecureRandom.hex}" }
    let!(:assigned_post) { Fabricate(:post, topic: topic, user: admin) }

    before do
      SiteSetting.assigns_public = true
      SiteSetting.whispers_allowed_groups = Group::AUTO_GROUPS[:staff].to_s
    end

    def assign_post
      sign_in(admin)
      put "/assign/assign.json",
          params: {
            target_id: assigned_post.id,
            target_type: "Post",
            username: admin.username,
            note: note,
          }
      expect(response.status).to eq(200)
    end

    def move_to_restricted_topic(post)
      restricted_group = Fabricate(:group)
      restricted_category = Fabricate(:private_category, group: restricted_group)
      destination_topic = Fabricate(:topic_with_op, category: restricted_category, user: admin)
      sign_in(admin)
      post "/t/#{topic.id}/move-posts.json",
           params: {
             post_ids: [post.id],
             destination_topic_id: destination_topic.id,
           }
      expect(response.status).to eq(200)
      destination_topic
    end

    it "removes a public tracking post when the assigned post is hidden" do
      assign_post

      sign_in(outsider)
      get "/t/#{topic.id}.json"
      expect(post_stream_cooked.join).to include(note)

      assigned_post.hide!(PostActionType.types[:off_topic])
      expect(outsider.guardian.can_see_post?(assigned_post.reload)).to eq(false)

      get "/t/#{topic.id}.json"
      expect(response.status).to eq(200)
      expect(post_stream_cooked.join).not_to include(note)
      expect(post_stream.map { |post| post["action_code_path"] }).not_to include(
        "/p/#{assigned_post.id}",
      )
    end

    it "downgrades a public tracking post when the assigned post becomes a whisper" do
      assign_post

      PostRevisor.new(assigned_post, assigned_post.topic).revise!(
        admin,
        post_type: Post.types[:whisper],
      )
      expect(assigned_post.reload.whisper?).to eq(true)

      sign_in(outsider)
      get "/t/#{topic.id}.json"
      expect(response.status).to eq(200)
      expect(post_stream_cooked.join).not_to include(note)

      sign_in(admin)
      get "/t/#{topic.id}.json"
      expect(post_stream_cooked.join).to include(note)
    end

    it "does not expose moved cross-topic tracking posts to viewers who cannot see the destination" do
      moderator_group = Fabricate(:group)
      category_moderator = Fabricate(:user, refresh_auto_groups: true)
      moderator_group.add(category_moderator)
      SiteSetting.enable_category_group_moderation = true
      Fabricate(:category_moderation_group, category: topic.category, group: moderator_group)

      assign_post
      destination_topic = move_to_restricted_topic(assigned_post)
      expect(assigned_post.reload.topic_id).to eq(destination_topic.id)

      sign_in(outsider)
      expect(outsider.guardian.can_see_post?(assigned_post)).to eq(false)
      get "/t/#{topic.id}.json"
      expect(response.status).to eq(200)
      expect(post_stream_cooked.join).not_to include(note)
      expect(post_stream.map { |post| post["action_code_path"] }).not_to include(
        "/p/#{assigned_post.id}",
      )

      sign_in(category_moderator)
      expect(category_moderator.guardian.can_see_post?(assigned_post.reload)).to eq(false)
      expect(category_moderator.guardian.can_see_deleted_posts?(topic.category)).to eq(true)
      get "/t/#{topic.id}.json", params: { show_deleted: true }
      expect(response.status).to eq(200)
      expect(post_stream_cooked.join).not_to include(note)
      expect(post_stream.map { |post| post["action_code_path"] }).not_to include(
        "/p/#{assigned_post.id}",
      )
    end

    it "removes a whisper tracking post when the assigned reply moves to a restricted topic" do
      SiteSetting.assigns_public = false
      whisper_group = Fabricate(:group)
      whisper_reader = Fabricate(:user, groups: [whisper_group])
      SiteSetting.whispers_allowed_groups = whisper_group.id.to_s

      assign_post

      sign_in(whisper_reader)
      get "/t/#{topic.id}.json"
      expect(post_stream_cooked.join).to include(note)

      move_to_restricted_topic(assigned_post)

      sign_in(whisper_reader)
      expect(whisper_reader.guardian.can_see_post?(assigned_post.reload)).to eq(false)
      get "/t/#{topic.id}.json"
      expect(response.status).to eq(200)
      expect(post_stream_cooked.join).not_to include(note)
    end

    it "redacts a tracking whisper moved alone when its target stays in a restricted topic" do
      SiteSetting.assigns_public = false
      restricted_group = Fabricate(:group)
      restricted_category = Fabricate(:private_category, group: restricted_group)
      restricted_topic = Fabricate(:topic_with_op, category: restricted_category, user: admin)
      restricted_post = Fabricate(:post, topic: restricted_topic, user: admin)
      whisper_group = Fabricate(:group)
      whisper_reader = Fabricate(:user, groups: [whisper_group])
      SiteSetting.whispers_allowed_groups = whisper_group.id.to_s

      sign_in(admin)
      put "/assign/assign.json",
          params: {
            target_id: restricted_post.id,
            target_type: "Post",
            username: admin.username,
            note: note,
          }
      expect(response.status).to eq(200)
      tracking_post =
        PostCustomField.find_by(name: "action_code_post_id", value: restricted_post.id.to_s).post
      expect(tracking_post).to be_whisper

      public_destination = Fabricate(:topic_with_op, user: admin)
      post "/t/#{restricted_topic.id}/move-posts.json",
           params: {
             post_ids: [tracking_post.id],
             destination_topic_id: public_destination.id,
           }
      expect(response.status).to eq(200)

      sign_in(whisper_reader)
      expect(whisper_reader.guardian.can_see_post?(restricted_post.reload)).to eq(false)
      get "/t/#{public_destination.id}.json"
      expect(response.status).to eq(200)
      expect(post_stream_cooked.join).not_to include(note)
      expect(post_stream.map { |post| post["action_code_path"] }).not_to include(
        "/p/#{restricted_post.id}",
      )
    end

    it "preserves a tracking whisper when a topic merge moves it along with its target" do
      SiteSetting.assigns_public = false
      source_topic = Fabricate(:topic_with_op, user: admin)
      assigned_reply = Fabricate(:post, topic: source_topic, user: admin)
      destination_topic = Fabricate(:topic_with_op, user: admin)

      sign_in(admin)
      put "/assign/assign.json",
          params: {
            target_id: assigned_reply.id,
            target_type: "Post",
            username: admin.username,
            note: note,
          }
      expect(response.status).to eq(200)
      tracking_post =
        PostCustomField.find_by(name: "action_code_post_id", value: assigned_reply.id.to_s).post
      expect(tracking_post.created_at).to be >= assigned_reply.created_at

      post "/t/#{source_topic.id}/merge-topic.json",
           params: {
             destination_topic_id: destination_topic.id,
           }
      expect(response.status).to eq(200)

      moved_tracking = Post.with_deleted.find(tracking_post.id)
      expect(assigned_reply.reload.topic_id).to eq(destination_topic.id)
      expect(moved_tracking.topic_id).to eq(destination_topic.id)
      expect(moved_tracking.deleted_at).to be_nil
      expect(moved_tracking.raw).to include(note)
      expect(moved_tracking.custom_fields["action_code_path"]).to eq("/p/#{assigned_reply.id}")

      get "/t/#{destination_topic.id}.json"
      expect(response.status).to eq(200)
      expect(post_stream_cooked.join).to include(note)
    end
  end

  def channel_messages(viewer, channel, last_id)
    sign_in(viewer)
    post "/message-bus/#{SecureRandom.hex}/poll?dlp=t", params: { channel => last_id }
    expect(response.status).to eq(200)
    response.parsed_body.select { |message| message["channel"] == channel }
  end
end

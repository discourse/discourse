# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::McpAppSetup do
  fab!(:admin)

  before { enable_current_plugin }

  describe ".app_steps" do
    it "has steps for every app, with the site's MCP URL filled in" do
      described_class::APPS.each do |app|
        expect(described_class.app_steps(app, site_name: "Acme Forum")).to include(
          DiscourseMcp.resource_url,
        )
        expect(described_class.app_name(app)).to be_present
      end
    end
  end

  describe ".connections" do
    it "says whether each connected app has the scopes a task needs" do
      client =
        McpOauthClient.create!(
          client_id: "claude-client",
          name: "Claude",
          registration_type: "pre_registered",
          trust_state: "approved",
          redirect_uris: ["http://127.0.0.1/callback"],
        )
      authorization =
        McpOauthAuthorization.create!(
          user: admin,
          client:,
          resource: DiscourseMcp.resource_url,
          consented_at: Time.zone.now,
          status: "active",
        )
      authorization.scope_records.create!(name: DiscourseMcp::Scopes::THEMES_READ)

      expect(
        described_class.connections(admin, scopes: [DiscourseMcp::Scopes::THEMES_READ]),
      ).to contain_exactly(a_hash_including(app: "Claude", has_scopes: true))
      expect(
        described_class.connections(admin, scopes: [DiscourseMcp::Scopes::THEMES_WRITE]),
      ).to contain_exactly(a_hash_including(app: "Claude", has_scopes: false))
    end
  end
<<<<<<< refs/backport/target
=======

  describe ".private_conversation?" do
    fab!(:other_user, :admin)
    fab!(:agent) { Fabricate(:ai_agent).tap(&:ensure_user!) }

    context "with a private message" do
      fab!(:topic) { Fabricate(:private_message_topic, user: admin, recipient: agent.user) }
      fab!(:post) { Fabricate(:post, topic:, user: admin) }

      def private_conversation?(**options)
        context = DiscourseAi::Agents::BotContext.new(user: admin, topic:, **options)
        described_class.private_conversation?(context)
      end

      it "is private when only local agents have taken part" do
        former_agent = Fabricate(:ai_agent).tap(&:ensure_user!)
        Fabricate(:post, topic:, user: former_agent.user)

        expect(private_conversation?).to eq(true)
      end

      it "is shared when another person is a member" do
        topic.allowed_users << other_user

        expect(private_conversation?).to eq(false)
      end

      it "is shared when an external agent is a member" do
        external_user = Fabricate(:bot, interactive_bot: true)
        Fabricate(:ai_agent, external_bot: true, user: external_user)
        topic.topic_allowed_users.create!(user: external_user)

        expect(private_conversation?).to eq(false)
      end

      it "is shared after another person posts and leaves, even if the user edits the post" do
        other_post = Fabricate(:post, topic:, user: other_user)
        other_post.revise(admin, raw: "This is an edited message.")

        expect(private_conversation?).to eq(false)
      end

      it "is shared after another person posts and their account is deleted" do
        author = Fabricate(:user)
        Fabricate(:post, topic:, user: author)
        UserDestroyer.new(admin).destroy(author, delete_posts: true)

        expect(private_conversation?).to eq(false)
      end

      it "is shared after another person edits a post that the user edits again" do
        post.revise(other_user, raw: "This is an edited message.")
        post.revise(admin, raw: "This is my own message again.")

        expect(private_conversation?).to eq(false)
      end

      it "is shared after another person's edit history is deleted" do
        post.revise(other_user, raw: "This is an edited message.")
        post.revisions.destroy_all

        expect(private_conversation?).to eq(false)
      end

      it "is shared when the reply is visible to someone other than the user" do
        expect(private_conversation?(guardian: other_user.guardian)).to eq(false)
      end
    end

    it "treats a public topic as shared" do
      context = DiscourseAi::Agents::BotContext.new(post: Fabricate(:post, user: admin))

      expect(described_class.private_conversation?(context)).to eq(false)
    end

    context "with a chat" do
      fab!(:channel) { Fabricate(:direct_message_channel, users: [admin, agent.user]) }
      fab!(:message) { Fabricate(:chat_message, chat_channel: channel, user: admin) }

      def private_conversation?(channel_id: channel.id)
        context = DiscourseAi::Agents::BotContext.new(user: admin, channel_id:)
        described_class.private_conversation?(context)
      end

      it "is private when only a local agent is a member" do
        expect(private_conversation?).to eq(true)
      end

      it "is shared when another person is a member" do
        group_channel = Fabricate(:direct_message_channel, users: [admin, other_user, agent.user])

        expect(private_conversation?(channel_id: group_channel.id)).to eq(false)
      end

      it "is shared after another person writes and leaves, even if the user edits the message" do
        Fabricate(:chat_message, chat_channel: channel, user: other_user, last_editor: admin)

        expect(private_conversation?).to eq(false)
      end

      it "is shared after another person edits a message that the user edits again" do
        Fabricate(:chat_message_revision, chat_message: message, user: other_user)

        expect(private_conversation?).to eq(false)
      end

      it "is shared after another person's small edit leaves no revision" do
        message.update!(last_editor: other_user)

        expect(private_conversation?).to eq(false)
      end
    end
  end

  describe ".suggest_connection?" do
    before { SiteSetting.mcp_server_enabled = true }

    it "suggests connecting an app to an admin who hasn't" do
      expect(described_class.suggest_connection?(admin)).to eq(true)
    end

    def approve_app(user)
      client =
        McpOauthClient.create!(
          client_id: "claude-client",
          name: "Claude",
          registration_type: "pre_registered",
          trust_state: "approved",
          redirect_uris: ["http://127.0.0.1/callback"],
        )
      McpOauthAuthorization.create!(
        user:,
        client:,
        resource: DiscourseMcp.resource_url,
        consented_at: Time.zone.now,
        status: "active",
      )
    end

    it "stops once the admin has connected an app" do
      authorization = approve_app(admin)
      McpOauthAccessToken.create!(
        authorization:,
        client: authorization.client,
        user: admin,
        token_hash: SecureRandom.hex,
        resource: DiscourseMcp.resource_url,
        scopes: [],
        grant_version: authorization.grant_version,
        expires_at: 1.hour.from_now,
      )

      expect(described_class.suggest_connection?(admin)).to eq(false)
    end

    it "keeps suggesting it when an approved app never finished signing in" do
      approve_app(admin)

      expect(described_class.suggest_connection?(admin)).to eq(true)
    end

    it "suggests it while the server is off, since an admin can turn it on" do
      SiteSetting.mcp_server_enabled = false

      expect(described_class.suggest_connection?(admin)).to eq(true)
    end

    it "doesn't suggest it when a global setting keeps the server off" do
      SiteSetting.mcp_server_enabled = false
      SiteSetting.stubs(:shadowed_settings).returns(Set[:mcp_server_enabled])

      expect(described_class.suggest_connection?(admin)).to eq(false)
    end

    it "doesn't suggest it to moderators" do
      expect(described_class.suggest_connection?(Fabricate(:moderator))).to eq(false)
    end
  end
>>>>>>> refs/backport/source
end

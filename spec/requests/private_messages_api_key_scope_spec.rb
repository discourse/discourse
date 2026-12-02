# frozen_string_literal: true

RSpec.describe "private_messages:list API key scope" do
  fab!(:admin)
  fab!(:user)
  fab!(:other_user, :user)
  fab!(:user_message) do
    Fabricate(:private_message_topic, user: other_user, recipient: user, title: "Message for user")
  end
  fab!(:other_user_message) do
    Fabricate(:private_message_topic, user: user, recipient: other_user, title: "Reply in kind")
  end
  fab!(:admin_message) do
    Fabricate(
      :private_message_topic,
      user: other_user,
      recipient: admin,
      title: "Message for admin",
    )
  end

  def api_key_for(user: nil, allowed_parameters: {})
    Fabricate(
      :api_key,
      user:,
      api_key_scopes: [
        Fabricate.build(
          :api_key_scope,
          resource: "private_messages",
          action: "list",
          allowed_parameters:,
        ),
      ],
    )
  end

  def headers_for(api_key, username)
    { "Api-Key" => api_key.key, "Api-Username" => username }
  end

  def listed_topic_ids
    response.parsed_body.dig("topic_list", "topics").map { it["id"] }
  end

  context "with a key for a single user" do
    let(:api_key) { api_key_for(user:) }
    let(:headers) { headers_for(api_key, user.username) }

    it "allows listing the user's personal messages" do
      get "/topics/private-messages/#{user.username}.json", headers: headers

      expect(response.status).to eq(200)
      expect(listed_topic_ids).to contain_exactly(user_message.id)

      %w[
        private-messages-sent
        private-messages-unread
        private-messages-new
        private-messages-archive
      ].each do |list|
        get "/topics/#{list}/#{user.username}.json", headers: headers
        expect(response.status).to eq(200), "expected /topics/#{list} to be allowed"
      end
    end

    it "does not allow listing another user's personal messages" do
      get "/topics/private-messages/#{other_user.username}.json", headers: headers

      expect(response.status).to eq(403)
      expect(response.body).not_to include(other_user_message.title)
    end

    it "does not allow group, tag, or warning message lists" do
      group = Fabricate(:group, messageable_level: Group::ALIAS_LEVELS[:everyone])
      group.add(user)

      get "/topics/private-messages-group/#{user.username}/#{group.name}.json", headers: headers
      expect(response.status).to eq(403)

      get "/topics/private-messages-warnings/#{user.username}.json", headers: headers
      expect(response.status).to eq(403)

      get "/topics/private-messages-tags/#{user.username}/sometag.json", headers: headers
      expect(response.status).to eq(403)
    end

    it "does not allow reading or replying to a message" do
      get "/t/#{user_message.id}.json", headers: headers
      expect(response.status).to eq(403)

      post "/posts.json",
           headers: headers,
           params: {
             topic_id: user_message.id,
             raw: "This reply should not be created",
           }
      expect(response.status).to eq(403)
      expect(user_message.reload.posts_count).to eq(0)
    end
  end

  context "with a key for a single admin" do
    let(:headers) { headers_for(api_key_for(user: admin), admin.username) }

    it "only allows listing the admin's own personal messages" do
      get "/topics/private-messages/#{admin.username}.json", headers: headers
      expect(response.status).to eq(200)
      expect(listed_topic_ids).to contain_exactly(admin_message.id)

      get "/topics/private-messages/#{user.username}.json", headers: headers
      expect(response.status).to eq(403)
      expect(response.body).not_to include(user_message.title)

      get "/topics/private-messages-sent/#{user.username}.json", headers: headers
      expect(response.status).to eq(403)
      expect(response.body).not_to include(other_user_message.title)
    end

    it "allows other users the key is explicitly restricted to" do
      api_key = api_key_for(user: admin, allowed_parameters: { "username" => [user.username] })

      get "/topics/private-messages/#{user.username}.json",
          headers: headers_for(api_key, admin.username)

      expect(response.status).to eq(200)
      expect(listed_topic_ids).to contain_exactly(user_message.id)
    end
  end

  it "does not let a key's user list other users' messages after becoming an admin" do
    headers = headers_for(api_key_for(user:), user.username)
    user.update!(admin: true)

    get "/topics/private-messages/#{other_user.username}.json", headers: headers

    expect(response.status).to eq(403)
    expect(response.body).not_to include(other_user_message.title)
  end

  it "denies existing keys for all users without a username restriction" do
    api_key =
      ApiKey.new(
        scope_mode: "granular",
        api_key_scopes: [ApiKeyScope.new(resource: "private_messages", action: "list")],
      )
    api_key.save!(validate: false)

    get "/topics/private-messages/#{user.username}.json",
        headers: headers_for(api_key, admin.username)

    expect(response.status).to eq(403)
    expect(response.body).not_to include(user_message.title)
  end

  describe "post content in list responses" do
    fab!(:image_upload)

    before do
      SiteSetting.always_include_topic_excerpts = true
      user_message.update!(excerpt: "The whole secret body", image_upload:)
    end

    def listed_topic
      response.parsed_body.dig("topic_list", "topics").find { it["id"] == user_message.id }
    end

    it "omits excerpts and images when only this scope allows the request" do
      get "/topics/private-messages/#{user.username}.json",
          headers: headers_for(api_key_for(user:), user.username)

      expect(response.status).to eq(200)
      expect(listed_topic).to include("id" => user_message.id)
      expect(listed_topic).not_to include("excerpt", "image_url", "thumbnails")
      expect(response.body).not_to include("The whole secret body")
    end

    it "keeps them when another scope also allows the request" do
      api_key = api_key_for(user:)
      api_key.api_key_scopes.create!(resource: "global", action: "read")

      get "/topics/private-messages/#{user.username}.json",
          headers: headers_for(api_key.reload, user.username)

      expect(response.status).to eq(200)
      expect(listed_topic).to include(
        "excerpt" => "The whole secret body",
        "image_url" => be_present,
      )
    end
  end

  context "with a key for all users restricted to a username" do
    let(:api_key) { api_key_for(allowed_parameters: { "username" => [user.username] }) }

    it "only allows listing messages for the allowed username" do
      get "/topics/private-messages/#{user.username}.json",
          headers: headers_for(api_key, user.username)
      expect(response.status).to eq(200)
      expect(listed_topic_ids).to contain_exactly(user_message.id)

      get "/topics/private-messages/#{admin.username}.json",
          headers: headers_for(api_key, admin.username)
      expect(response.status).to eq(403)
      expect(response.body).not_to include(admin_message.title)
    end

    it "does not allow the username restriction to be bypassed with a query parameter" do
      get "/topics/private-messages/#{admin.username}.json",
          headers: headers_for(api_key, admin.username),
          params: {
            username: user.username,
          }

      expect(response.status).to eq(403)
      expect(response.body).not_to include(admin_message.title)
    end
  end

  describe "creating keys for all users from the admin API" do
    before { sign_in(admin) }

    # Matches the admin UI, which does not ask for JSON explicitly.
    def create_key(scope)
      post "/admin/api/keys",
           params: {
             key: {
               description: "Release notifications",
               scope_mode: "granular",
               scopes: [scope],
             },
           },
           headers: {
             "Accept" => "*/*",
             "X-Requested-With" => "XMLHttpRequest",
           }
    end

    it "requires a username restriction" do
      expect { create_key({ scope_id: "private_messages:list" }) }.not_to change { ApiKey.count }

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"]).to contain_exactly(
        I18n.t(
          "activerecord.errors.models.api_key.base.all_users_scope_requires_parameters",
          scope_name: "private_messages:list",
          parameters: "username",
        ),
      )
    end

    it "allows a key restricted to usernames" do
      expect {
        create_key({ scope_id: "private_messages:list", username: "#{user.username},system" })
      }.to change { ApiKey.count }.by(1)

      expect(response.status).to eq(200)
    end
  end

  it "can be created from the admin API with a username restriction" do
    sign_in(admin)

    post "/admin/api/keys.json",
         params: {
           key: {
             description: "Release notifications",
             username: user.username,
             scope_mode: "granular",
             scopes: [{ scope_id: "private_messages:list", username: user.username }],
           },
         }

    expect(response.status).to eq(200)
    scope = ApiKey.find(response.parsed_body.dig("key", "id")).api_key_scopes.sole
    expect(scope).to have_attributes(
      resource: "private_messages",
      action: "list",
      allowed_parameters: {
        "username" => [user.username],
      },
    )
  end
end

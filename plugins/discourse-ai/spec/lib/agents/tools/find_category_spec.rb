# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Tools::FindCategory do
  fab!(:llm_model)
  fab!(:bot_user, :admin)
  fab!(:admin)
  fab!(:group) { Fabricate(:group, name: "volunteers") }
  fab!(:public_category) { Fabricate(:category, name: "Volunteer news") }
  fab!(:private_category) { Fabricate(:private_category, name: "Volunteer coordination", group:) }

  let(:llm) { DiscourseAi::Completions::Llm.proxy(llm_model) }
  let(:context) { bot_context(admin, private_message: true) }

  include_context "with AI bot enabled"

  # A private message between the user and the assistant, or a public topic.
  def bot_context(user, private_message:)
    topic =
      if private_message
        Fabricate(:private_message_topic, user:, recipient: Discourse.system_user)
      else
        Fabricate(:topic, user:)
      end
    DiscourseAi::Agents::BotContext.new(user:, topic:)
  end

  def tool(query, context: self.context)
    described_class.new({ query: }, bot_user:, llm:, context:)
  end

  def results(result)
    result[:rows].map { |row| result[:column_names].zip(row).to_h }
  end

  it "finds public and private categories with their access and contents" do
    Fabricate(:topic, category: private_category)
    Fabricate(:private_category, group:, parent_category: private_category, name: "Shifts")
    public_category.update!(slug: "news")

    rows = results(tool("volunteer").invoke)

    expect(rows.map { |row| row["name"] }).to eq(["Volunteer coordination", "Volunteer news"])
    expect(rows.first).to include(
      "id" => private_category.id,
      "url" => "#{Discourse.base_url_no_prefix}#{private_category.url}",
      "private" => true,
      "permissions" => "volunteers: create_reply_see",
      "topic_count" => 1,
      "subcategory_count" => 1,
    )
    expect(rows.second).to include(
      "private" => false,
      "permissions" => "everyone: create_reply_see",
    )
  end

  it "counts visible subcategories and limits group names to the moderator's view" do
    SiteSetting.moderators_manage_categories = true
    moderator = Fabricate(:moderator)
    secret_group =
      Fabricate(:group, name: "hidden-group", visibility_level: Group.visibility_levels[:owners])
    public_category.category_groups.create!(group_id: Group::AUTO_GROUPS[:everyone])
    public_category.category_groups.create!(group: secret_group)
    Fabricate(:private_category, group: secret_group, parent_category: public_category)
    Fabricate(:category, parent_category: public_category)
    context = bot_context(moderator, private_message: true)

    row = results(tool(public_category.name, context:).invoke).first

    expect(row).to include("id" => public_category.id, "subcategory_count" => 1)
    expect(row["permissions"]).not_to include(secret_group.name)
  end

  it "matches slugs and lists an exact name match first" do
    exact = Fabricate(:category, name: "Volunteer")

    rows = results(tool("Volunteer").invoke)
    expect(rows.first["id"]).to eq(exact.id)

    private_category.update!(slug: "board-room")
    expect(results(tool("board").invoke).map { |row| row["id"] }).to eq([private_category.id])
  end

  it "describes a category only administrators can see" do
    private_category.category_groups.destroy_all

    row = results(tool("coordination").invoke).first

    expect(row).to include("private" => true, "permissions" => "administrators only")
  end

  it "says when nothing matches" do
    result = tool("nonexistent").invoke

    expect(result[:rows]).to eq([])
    expect(result[:message]).to include("nonexistent")
  end

  it "treats the query as text rather than a pattern" do
    expect(tool("%").invoke[:rows]).to eq([])
  end

  context "when a moderator manages categories" do
    fab!(:moderator)

    let(:context) { bot_context(moderator, private_message: true) }

    before { SiteSetting.moderators_manage_categories = true }

    it "only finds categories they can see" do
      rows = results(tool("volunteer").invoke)

      expect(rows.map { |row| row["id"] }).to eq([public_category.id])
    end
  end

  describe ".available_for_context?" do
    it "is offered to category managers in private messages" do
      expect(described_class.available_for_context?(context)).to eq(true)
    end

    it "stops offering private category results after a PM becomes public" do
      expect(described_class.available_for_context?(context)).to eq(true)

      Topic.find(context.topic_id).update!(archetype: Archetype.default, category: public_category)

      expect(described_class.available_for_context?(context)).to eq(false)
    end

    it "is not offered in public topics, where replies are public" do
      public_context = bot_context(admin, private_message: false)

      expect(described_class.available_for_context?(public_context)).to eq(false)
      expect(tool("volunteer", context: public_context).invoke[:status]).to eq("error")
    end

    it "is offered in direct messages but not in chat channels" do
      dm = Fabricate(:direct_message_channel, users: [admin, Discourse.system_user])
      channel = Fabricate(:chat_channel)

      dm_context = DiscourseAi::Agents::BotContext.new(user: admin, channel_id: dm.id)
      channel_context = DiscourseAi::Agents::BotContext.new(user: admin, channel_id: channel.id)

      expect(described_class.available_for_context?(dm_context)).to eq(true)
      expect(described_class.available_for_context?(channel_context)).to eq(false)
    end

    it "is not offered in private messages that other people can read" do
      other_user_pm =
        Fabricate(:private_message_topic, user: admin, recipient: Fabricate(:user)).tap do |topic|
          topic.allowed_users << Discourse.system_user
        end
      group_pm =
        Fabricate(
          :private_message_topic,
          user: admin,
          recipient: Discourse.system_user,
        ).tap { |topic| topic.allowed_groups << group }

      [other_user_pm, group_pm].each do |topic|
        pm_context = DiscourseAi::Agents::BotContext.new(user: admin, topic:)

        expect(described_class.available_for_context?(pm_context)).to eq(false)
        expect(tool("volunteer", context: pm_context).invoke[:status]).to eq("error")
      end
    end

    it "is not offered in direct messages that other people can read" do
      group_dm =
        Fabricate(:direct_message_channel, users: [admin, Discourse.system_user, Fabricate(:user)])
      dm_context = DiscourseAi::Agents::BotContext.new(user: admin, channel_id: group_dm.id)

      expect(described_class.available_for_context?(dm_context)).to eq(false)
    end

    it "is not offered to people who don't manage categories" do
      user_context = bot_context(Fabricate(:user), private_message: true)

      expect(described_class.available_for_context?(user_context)).to eq(false)
      expect(tool("volunteer", context: user_context).invoke[:status]).to eq("error")
    end
  end
end

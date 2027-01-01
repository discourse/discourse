# frozen_string_literal: true

require_relative "../../support/tool_replies"

RSpec.describe DiscourseAi::Agents::Bot do
  include_context "with scripted tool replies"

  def images_in_reply(context)
    model = Fabricate(:fake_model)
    model.stubs(:delegated_vision?).returns(true)
    agent = DiscourseAi::Agents::General.new
    agent.stubs(:runtime_tools).returns(
      [DiscourseAi::Agents::Tools::ListCategories, DiscourseAi::Agents::Tools::ViewImage],
    )
    bot = described_class.as(context.user, agent:, model:)
    tool =
      DiscourseAi::Agents::Tools::ListCategories.new(
        {},
        bot_user: context.user,
        llm: bot.llm,
        context:,
      )
    tool.stubs(:invoke).returns({ image: secure_upload.short_url })
    reply_with_tool(bot, tool, context).fetch(:available_images, [])
  end

  fab!(:invoking_user, :user)
  fab!(:upload_owner, :user)
  fab!(:private_group, :group)
  fab!(:private_category) { Fabricate(:private_category, group: private_group) }
  fab!(:private_topic) { Fabricate(:topic, category: private_category, user: upload_owner) }
  fab!(:private_post) { Fabricate(:post, topic: private_topic, user: upload_owner) }

  let(:secure_upload) do
    upload =
      UploadCreator.new(plugin_file_from_fixtures("1x1.jpg"), "secure-tool-image.jpg").create_for(
        upload_owner.id,
      )
    upload.update!(secure: true, access_control_post_id: private_post.id)
    upload
  end

  before do
    enable_current_plugin
    private_group.add(upload_owner)
  end

  it "does not register tool-returned images hidden from the execution Guardian" do
    context = DiscourseAi::Agents::BotContext.new(user: invoking_user)

    expect(images_in_reply(context)).to be_empty
    expect(context.image_upload_authorized?(secure_upload.id)).to eq(false)
  end

  it "does not register unrelated secure images for the system user" do
    context = DiscourseAi::Agents::BotContext.new(user: Discourse.system_user)

    expect(images_in_reply(context)).to be_empty
    expect(context.image_upload_authorized?(secure_upload.id)).to eq(false)
  end

  it "registers secure images belonging to the system user's current topic" do
    context = DiscourseAi::Agents::BotContext.new(user: Discourse.system_user, topic: private_topic)

    expect(images_in_reply(context)).to contain_exactly(secure_upload.short_url)
    expect(context.image_upload_authorized?(secure_upload.id)).to eq(true)
  end
end

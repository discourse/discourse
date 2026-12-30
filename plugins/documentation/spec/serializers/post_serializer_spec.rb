# frozen_string_literal: true

describe PostSerializer do
  fab!(:author, :user)
  fab!(:editor_1, :admin)
  fab!(:editor_2, :user)
  fab!(:viewer, :user)
  fab!(:documentation_category)
  fab!(:regular_category, :category)

  before do
    SiteSetting.documentation_enabled = true
    SiteSetting.documentation_simple_mode = true
  end

  def serialize_post(post, acting_user = editor_1)
    described_class.new(post, scope: acting_user.guardian, root: false).as_json
  end

  it "serializes doc_editors as just the author for an unedited documentation OP" do
    topic = Fabricate(:topic, category: documentation_category, user: author)
    op = Fabricate(:post, topic: topic, user: author)

    json = serialize_post(op)

    expect(json[:doc_editors][:total_count]).to eq(1)
    expect(json[:doc_editors][:users].map { |user| user[:id] }).to eq([author.id])
  end

  it "orders multiple editors most-recent first and excludes system edits" do
    topic = Fabricate(:topic, category: documentation_category, user: author)
    op = Fabricate(:post, topic: topic, user: author, raw: "Original documentation content")
    op.revise(editor_1, { raw: "First edit" }, force_new_version: true)
    op.revise(Discourse.system_user, { raw: "System edit" }, force_new_version: true)
    op.revise(editor_2, { raw: "Second edit" }, force_new_version: true)

    json = serialize_post(op.reload)

    expect(json[:doc_editors][:total_count]).to eq(3)
    expect(json[:doc_editors][:users].map { |user| user[:id] }).to eq(
      [editor_2.id, editor_1.id, author.id],
    )
  end

  it "respects hidden revisions and private edit history for non-staff viewers" do
    topic = Fabricate(:topic, category: documentation_category, user: author)
    op = Fabricate(:post, topic: topic, user: author, raw: "Original documentation content")
    op.revise(editor_1, { raw: "Hidden edit" }, force_new_version: true)
    op.revisions.last.hide!

    json = serialize_post(op.reload, viewer)
    expect(json[:doc_editors][:users].map { |user| user[:id] }).to eq([author.id])

    op.revise(editor_2, { raw: "Public edit" }, force_new_version: true)
    SiteSetting.edit_history_visible_to_public = false

    json = serialize_post(op.reload, viewer)
    expect(json[:doc_editors][:users].map { |user| user[:id] }).to eq([author.id])
  end

  it "omits doc_editors for replies, regular categories, and when simple mode is disabled" do
    doc_topic = Fabricate(:topic, category: documentation_category, user: author)
    op = Fabricate(:post, topic: doc_topic, user: author)
    reply = Fabricate(:post, topic: doc_topic, user: editor_1)
    regular_topic = Fabricate(:topic, category: regular_category, user: author)
    regular_op = Fabricate(:post, topic: regular_topic, user: author)

    expect(serialize_post(reply)).not_to have_key(:doc_editors)
    expect(serialize_post(regular_op)).not_to have_key(:doc_editors)

    documentation_category.custom_fields["doc_simple_mode"] = false
    documentation_category.save_custom_fields
    expect(serialize_post(op.reload)).not_to have_key(:doc_editors)

    documentation_category.custom_fields["doc_simple_mode"] = true
    documentation_category.save_custom_fields
    SiteSetting.documentation_simple_mode = false
    expect(serialize_post(op.reload)).not_to have_key(:doc_editors)
  end
end

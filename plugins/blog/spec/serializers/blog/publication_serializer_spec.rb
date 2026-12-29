# frozen_string_literal: true

RSpec.describe Blog::PublicationSerializer do
  fab!(:admin)
  fab!(:category)
  fab!(:drafts) { Fabricate(:private_category, group: Group[:staff]) }
  fab!(:topic) { Fabricate(:topic, category: drafts, user: admin) }
  fab!(:first_post) do
    Fabricate(:post, topic:, user: admin, raw: "An article ready for a careful review.")
  end

  let(:publication) { Blog::Publication.for_topic(topic) }

  before { enable_blog!(category:, drafts:) }

  def serialize(**options)
    described_class.new(publication, scope: admin.guardian, root: false, **options).as_json
  end

  it "names the role of the viewed topic" do
    publish_blog_draft(publication, admin)

    expect(serialize[:role]).to eq("source")
    expect(serialize(viewed_topic: topic)[:role]).to eq("draft")
    expect(serialize(viewed_topic: publication.discussion_topic)[:role]).to eq("discussion")
  end

  it "follows the article through its publishing states" do
    publication.save!
    expect(serialize[:status]).to eq("draft")

    publish_blog_draft(publication, admin)
    expect(serialize[:status]).to eq("live")

    first_post.revise(admin, raw: "A correction to the live article, waiting to go out.")
    publication.reload
    expect(serialize[:status]).to eq("changes_pending")

    unpublish_blog_article(publication, admin)
    expect(serialize[:status]).to eq("unpublished")
  end

  it "flags public tag edits as pending changes" do
    SiteSetting.tagging_enabled = true
    publish_blog_draft(publication, admin)
    expect(serialize[:changes]).to be_empty

    DiscourseTagging.tag_topic_by_names(topic, admin.guardian, %w[code mobile])
    publication.reload

    expect(serialize[:status]).to eq("changes_pending")
    expect(serialize[:changes]).to contain_exactly("tags")
  end

  it "names staged co-authors by username, in order" do
    ada = Fabricate(:user, username: "ada")
    bob = Fabricate(:user, username: "bob")
    publication.update!(co_author_ids: [bob.id, ada.id])

    expect(serialize[:co_authors]).to eq(%w[bob ada])
  end

  it "names the staged author: a chosen group or user, else the topic's owner" do
    team = Fabricate(:group, name: "team")
    ada = Fabricate(:user, username: "ada")
    expect(serialize[:author]).to eq(admin.username)

    publication.update!(author_user_id: ada.id)
    expect(serialize[:author]).to eq("ada")

    publication.update!(author_user_id: nil, author_group_id: team.id)
    expect(serialize[:author]).to eq("team")

    team.destroy!
    expect(serialize[:author]).to eq(admin.username)
  end

  it "names no author for a topic the system user owns" do
    topic.update!(user: Discourse.system_user)

    expect(serialize[:author]).to be_nil
  end

  it "reports public visibility unless the caller already knows it" do
    publish_blog_draft(publication, admin)

    expect(serialize[:live]).to eq(true)
    expect(serialize(live: false)[:live]).to eq(false)
  end

  it "describes a scheduled revision" do
    revision = submit_blog_draft(publication, admin)
    approve_blog_revision(publication, revision, admin)
    schedule_blog_revision(publication, revision, admin)

    json = serialize
    expect(json).to include(status: "scheduled", scheduled_by: admin.username)
    expect(json[:submitted_revision]).to eq(
      id: revision.id,
      title: topic.title,
      approved_by: admin.username,
      preview_url: "#{publication.preview_url}?revision_id=#{revision.id}",
    )
    expect(json[:scheduled_revision]).to eq(json[:submitted_revision])
  end
end

# frozen_string_literal: true

require_relative "../../../../script/bulk_import/discourse_merger/redirect_review"

RSpec.describe BulkImport::DiscourseMerge::RedirectReview do
  let(:connection) { ActiveRecord::Base.connection.raw_connection }
  let(:settings) do
    { "source_url" => "https://old.example", "destination_url" => "https://new.example" }
  end
  let(:configuration) do
    instance_double(BulkImport::DiscourseMerge::Configuration, namespace: "harbor", data: settings)
  end
  let(:source_category) { { "id" => "2", "slug" => "private", "read_restricted" => "t" } }
  let(:category_key) { "destination:12" }
  let(:instruction) do
    {
      "source_topic_id" => 41,
      "source_category_id" => 2,
      "source_archetype" => "regular",
      "action" => "copy_discussion",
      "destination_key" => category_key,
      "add_tags" => [],
      "source_state" => {
        "visible" => true,
      },
    }
  end
  let(:posts) { Fabricate(:post) }
  let(:member) { Fabricate(:user, username: "OldMember") }
  let(:source) do
    {
      "topics" => [{ "id" => "41", "slug" => "old-name" }],
      "categories" => [source_category],
      "groups" => [],
      "login_required" => false,
      "canonical_account_matches" => [],
      "importable_user_ids" => [member.id],
      "content" => {
        "historical_users" => [],
        "tags" => [],
        "badges" => [],
        "permalinks" => [],
        "published_pages" => [],
        "source_settings" => {
        },
      },
    }
  end
  let(:destination) do
    {
      "groups" => [],
      "login_required" => false,
      "content" => {
        "badges" => [],
        "permalinks" => [],
        "settings" => {
        },
      },
    }
  end
  let(:plan) do
    {
      "policy" => {
        "import_tags" => true,
      },
      "groups" => [],
      "topics" => [instruction],
      "categories" => [{ "key" => category_key, "access" => "restricted" }],
      "source_category_actions" => [
        { "source_category_id" => 2, "action" => "reuse", "destination_key" => category_key },
      ],
      "content" => {
        "permalinks" => [],
        "published_pages" => [],
      },
    }
  end

  def review
    described_class.build(
      plan,
      { "source" => source, "destination" => destination },
      connection,
      configuration,
    )
  end

  it "uses imported identities and post numbers for native targets, including restricted content" do
    topic_id = posts.topic_id
    source.fetch("topics").first["id"] = topic_id.to_s
    instruction["source_topic_id"] = topic_id
    reply = Fabricate(:post, topic: posts.topic)
    Fabricate(:post, topic: posts.topic, hidden: true)
    source.fetch("content").fetch("tags") << { "id" => "8", "name" => "café", "slug" => "cafe" }

    result = review
    rows = result.fetch("rows").index_by { |row| row.fetch("key") }
    expect(result.fetch("blocked")).to be_empty
    expect(rows.keys).to contain_exactly(
      "harbor/t/#{topic_id}",
      "harbor/t/#{topic_id}/#{posts.post_number}",
      "harbor/t/#{topic_id}/#{reply.post_number}",
      "harbor/c/2",
      "harbor/u/#{member.username}",
      "harbor/tag/8",
    )
    expect(rows.fetch("harbor/t/#{topic_id}/#{reply.post_number}")).to include(
      "source_id" => reply.id,
      "kind" => "post",
      "restricted" => true,
      "example" => "/t/old-name/#{topic_id}/#{reply.post_number}",
    )
    expect(rows.fetch("harbor/c/2")).to include("category_key" => category_key)
    expect(rows.fetch("harbor/tag/8")).to include("source_name" => "caf%C3%A9")
  end

  it "maps a dissolved category using its reviewed tag and the complete source category path" do
    source_category.merge!("parent_category_id" => "1", "read_restricted" => "f", "slug" => "sails")
    source.fetch("categories") << { "id" => "1", "slug" => "rigging", "read_restricted" => "f" }
    plan.fetch("categories").first["access"] = "public"
    plan.fetch("source_category_actions").first.merge!("action" => "topics_only", "tag" => "canvas")
    expect(review.fetch("rows").pluck("key")).not_to include("harbor/c/2")

    instruction["add_tags"] = ["canvas"]
    expect(review.fetch("rows")).to include(
      include(
        "key" => "harbor/c/2",
        "example" => "/c/rigging/sails/2",
        "kind" => "category_tag",
        "tag_name" => "canvas",
      ),
    )
  end

  it "preserves numeric tag names alongside source IDs without adding permalinks" do
    source.fetch("content")["tags"] = [
      { "id" => "4", "slug" => "test", "name" => "boats" },
      { "id" => "5", "slug" => "numeric", "name" => "4" },
    ]
    result = review
    expect(result.fetch("blocked")).to be_empty
    expect(result.fetch("rows").select { |row| row["kind"] == "tag" }).to contain_exactly(
      include("key" => "harbor/tag/4", "source_name" => "boats"),
      include("key" => "harbor/tag/5", "source_name" => "4"),
    )
    settings["redirect_decisions"] = { "harbor/tag/4" => "skip" }
    result = review
    expect(result.fetch("occupied_tag_ids")).to eq([4, 5])
    expect(result.fetch("rows").pluck("key")).not_to include("harbor/tag/4")
    settings["redirect_decisions"]["harbor/tag/4"] = "tag:54"
    expect { review }.to raise_error(BulkImport::DiscourseMerge::Error, /choose skip, tag:4/)
  end

  it "reports old-host short-post and name-only tag collisions with reviewed legacy aliases" do
    source.fetch("topics").first["id"] = posts.topic_id.to_s
    instruction["source_topic_id"] = posts.topic_id
    source.fetch("content")["tags"] = [{ "id" => "8", "slug" => "rigging", "name" => "sail" }]
    source.fetch("content")["permalinks"] = [
      { "id" => "15", "url" => "p/#{posts.id}" },
      { "id" => "16", "url" => "tag/sail" },
    ]
    plan.fetch("content")["permalinks"] = [
      { "id" => 15, "action" => "reused" },
      {
        "id" => 16,
        "action" => "skipped",
        "reason" => "skipped reserved, ambiguous or unresolved alias",
      },
    ]
    result = review
    expect(result.fetch("source_alias_collisions")).to contain_exactly(
      include(
        "source_path" => "/p/#{posts.id}",
        "canonical_key" => "harbor/t/#{posts.topic_id}/#{posts.post_number}",
        "resolution" => include("Keep the reviewed exact legacy alias"),
      ),
      include(
        "source_path" => "/tag/sail",
        "canonical_key" => "harbor/tag/8",
        "resolution" => include("Use the native mapping"),
      ),
    )
    expect(result.fetch("legacy_aliases").pluck("source_id")).to eq([15])
  end

  it "keeps an occupied destination key and withholds rules that make existing permalinks unreachable" do
    destination.fetch("content")["permalinks"] = [
      { "id" => "100", "url" => "harbor/u/#{member.username}" },
      { "id" => "101", "url" => "harbor/t/old-name/41" },
    ]
    result = review
    expect(result.fetch("blocked")).to contain_exactly(include("key" => "harbor/t/old-name/41"))
    settings["redirect_decisions"] = { "harbor/t/old-name/41" => "keep_destination" }
    result = review
    expect(result.fetch("blocked")).to be_empty
    expect(result.fetch("rows").pluck("key")).not_to include("harbor/u/#{member.username}")
    normalizer = Permalink::Normalizer.new(result.fetch("additions").join("|"))
    expect(normalizer.normalize("harbor/t/old-name/41")).to eq("harbor/t/old-name/41")
  end

  it "requires a decision before shipping a lookup shadowed by an earlier normalization" do
    SiteSetting.permalink_normalizations = '/\\Aharbor\\/t\\/old-name\\/(\\d+)\\/\\z/previous/\1'
    result = review
    expect(result.fetch("blocked")).to contain_exactly(include("key" => "harbor/t/41"))
    settings["redirect_decisions"] = { "harbor/t/41" => "skip" }
    resolved = review
    expect(resolved.fetch("blocked")).to be_empty
    expect(resolved.fetch("existing_rules")).to eq(SiteSetting.permalink_normalizations)
    expect(resolved.fetch("rows").pluck("key")).not_to include("harbor/t/41")
  end

  it "reviews public relative links using the final group name and retained publication decision" do
    group = { "id" => "20", "name" => "Sailors", "automatic" => "f", "visibility_level" => "0" }
    badge = { "id" => "21", "name" => "First Mate", "enabled" => "t", "listable" => "t" }
    page = { "id" => "22", "slug" => "guide", "public" => "t", "topic_id" => "41" }
    source["groups"] = [
      group,
      group.merge("id" => "23", "name" => "Officers", "visibility_level" => "3"),
    ]
    plan["groups"] = [
      { "source_group_id" => 20, "action" => "copy", "name" => "Crew" },
      { "source_group_id" => 23, "action" => "copy", "name" => "Officers" },
    ]
    source.fetch("content")["badges"] = [
      badge,
      badge.merge("id" => "24", "name" => "Private", "listable" => "f"),
    ]
    source.fetch("content")["published_pages"] = [page]
    destination.fetch("content")["settings"] = { "anonymous_publishing" => true }
    plan.fetch("content")["published_pages"] = [
      { "id" => 22, "action" => "copied", "values" => { "public" => true } },
    ]

    result = review
    public_rows =
      result
        .fetch("rows")
        .select { |row| %w[badge published_page group].include?(row.fetch("kind")) }
    expect(public_rows).to contain_exactly(
      include("kind" => "group", "expected_path" => "/g/Crew"),
      include("kind" => "published_page", "expected_path" => "/pub/guide"),
      include("kind" => "badge", "badge_name" => "First Mate"),
    )
    expect(described_class.preview(result).join("\n")).to include(
      "/g/Crew",
      "/pub/guide",
      "First Mate",
    )
  end

  it "uses existing alias decisions and records unsafe or skipped legacy paths outside the handoff" do
    source.fetch("content")["permalinks"] = [
      { "id" => "4", "url" => "old/wiki" },
      { "id" => "5", "url" => "old/%2E%2E/admin" },
      { "id" => "6", "url" => "old/feed" },
    ]
    plan.fetch("content")["permalinks"] = [
      { "id" => 4, "action" => "copied" },
      { "id" => 5, "action" => "copied" },
      { "id" => 6, "action" => "skipped", "reason" => "kept destination alias" },
    ]

    result = review
    expect(result.fetch("legacy_aliases")).to contain_exactly(
      include("source_path" => "/old/wiki", "key" => "old/wiki", "source_id" => 4),
    )
    expect(result.fetch("legacy_exceptions").pluck("source_id")).to eq([5, 6])
  end

  it "accepts exact public section decisions and rejects an off-site target" do
    settings["redirect_landings"] = { "/" => "/categories" }
    expect(review.fetch("landing_paths")).to eq("/" => "/categories")
    settings["redirect_landings"]["/"] = "//elsewhere.example"
    expect { review }.to raise_error(BulkImport::DiscourseMerge::Error, /Invalid or private/)
  end
end

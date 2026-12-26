# frozen_string_literal: true

require_relative "../../../../script/bulk_import/discourse_merger/redirect_transfer"

RSpec.describe BulkImport::DiscourseMerge::RedirectTransfer do
  let(:topic) { Fabricate(:topic) }
  let(:post) { Fabricate(:post, topic: topic, post_number: 8) }
  let(:candidates) do
    [
      { "key" => "archive/t/42", "kind" => "topic", "source_id" => 42 },
      { "key" => "archive/t/42/7", "kind" => "post", "source_id" => 9876 },
    ]
  end
  let(:plan) do
    {
      "policy" => {
        "namespace" => "archive",
        "source_host" => "old.example",
        "destination_host" => "review.example",
      },
      "redirects" => {
        "rows" => candidates,
        "existing_rules" => "",
        "additions" => [],
        "blocked" => [],
        "legacy_aliases" => [],
      },
    }
  end
  let(:transfer) do
    described_class.new(plan, { topics: { 42 => topic.id }, posts: { 9876 => post.id } }, {}, {})
  end

  it "installs and independently verifies the canonical reply lookup against the mapped post" do
    rows = transfer.install!
    expect(Permalink.where(post_id: post.id).count).to eq(1)
    expect(Permalink.find_by_url("/archive/t/42/7").target_url).to eq(post.relative_url)
    expect(transfer.verify_rows!(rows)).to eq(true)
    Permalink.find_by!(url: "archive/t/42/7").update!(topic_id: topic.id, post_id: nil)
    expect { transfer.verify_rows!(rows) }.to raise_error(
      BulkImport::DiscourseMerge::Error,
      %r{archive/t/42/7},
    )
  end

  it "keeps identical source post numbers in different topics distinct" do
    other_reply = Fabricate(:post)
    candidates << { "key" => "archive/t/99/7", "kind" => "post", "source_id" => 453 }
    isolated =
      described_class.new(
        plan,
        { topics: { 42 => topic.id }, posts: { 9876 => post.id, 453 => other_reply.id } },
        {},
        {},
      )
    isolated.install!
    expect(Permalink.find_by_url("/archive/t/42/7").post_id).to eq(post.id)
    expect(Permalink.find_by_url("/archive/t/99/7").post_id).to eq(other_reply.id)
  end

  it "withholds public media handoff for sites that require login" do
    plan.fetch("redirects")["public_media_forwarding"] = false
    expect(transfer.public_media(nil, {})).to be_empty
  end

  it "refuses to overwrite an alias or install a changed normalization baseline" do
    Permalink.create!(url: "archive/t/42/7", topic: topic)
    expect { transfer.install! }.to raise_error(BulkImport::DiscourseMerge::Error)
    expect(Permalink.exists?(url: "archive/t/42")).to be(false)
    SiteSetting.permalink_normalizations = "/foo/bar"
    expect { transfer.install! }.to raise_error(BulkImport::DiscourseMerge::Error, /normalization/i)
  end
end

# frozen_string_literal: true

require_relative "../../../../script/bulk_import/discourse_merger/reaction_likes"

RSpec.describe BulkImport::DiscourseMerge::ReactionLikes do
  let(:match) do
    {
      "reaction_id" => "34",
      "reaction_type" => "0",
      "reaction_value" => "+1",
      "counter" => "1",
      "post_id" => "22295",
      "topic_id" => "9197",
      "membership_id" => "1",
      "member_post_id" => "22295",
      "user_id" => "100",
      "active_likes" => "1",
      "like_id" => "99",
    }
  end
  let(:inactive) { { "reaction_id" => "35", "counter" => "0", "membership_id" => nil } }

  it "records a matched ordinary like and counts inactive rows separately" do
    expect(described_class.classify([match, inactive])).to eq(
      "inactive" => 1,
      "likes" => [
        {
          "reaction_id" => 34,
          "membership_id" => 1,
          "post_id" => 22_295,
          "topic_id" => 9_197,
          "user_id" => 100,
          "like_id" => 99,
        },
      ],
    )
  end

  it "refuses unsupported and inconsistent reactions" do
    {
      "a different emoji, even with a shadow like" => {
        "reaction_value" => "clap",
      },
      "an unknown reaction type" => {
        "reaction_type" => "1",
      },
      "a missing or deleted like" => {
        "active_likes" => "0",
        "like_id" => nil,
      },
      "duplicate likes" => {
        "active_likes" => "2",
      },
      "an orphaned membership" => {
        "reaction_id" => nil,
      },
      "a missing reacting user" => {
        "user_id" => nil,
      },
      "an inconsistent counter" => {
        "counter" => "2",
      },
      "a membership on a different post" => {
        "member_post_id" => "42",
      },
      "a missing or deleted topic or post" => {
        "topic_id" => nil,
      },
      "a phantom count without members" => {
        "membership_id" => nil,
      },
    }.each do |reason, fields|
      expect(described_class.classify([match.merge(fields), inactive])).to be_nil, reason
    end
  end

  it "refuses two plugin memberships backed by the same ordinary like" do
    expect(
      described_class.classify([match, match.merge("reaction_id" => "36", "membership_id" => "2")]),
    ).to be_nil
  end

  it "rejects ambiguous destination account matches before applying" do
    evidence = described_class.classify([match, inactive])
    source = {
      "importable_user_ids" => [100, 102],
      "account_matches" => [
        { "source_user_id" => 100, "destination_user_id" => 50 },
        { "source_user_id" => 102, "destination_user_id" => 50 },
      ],
    }
    expect { described_class.verify_scope!(evidence, source, [9197]) }.to raise_error(
      BulkImport::DiscourseMerge::Error,
      /ambiguous destination account match/,
    )
  end
end

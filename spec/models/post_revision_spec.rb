# frozen_string_literal: true

RSpec.describe PostRevision do
  it "can deserialize old YAML" do
    # Date objects are stored in core post_revisions prior
    # to https://github.com/discourse/discourse/commit/e7f251c105
    # and are also stored by some plugins

    pr = Fabricate(:post_revision)
    DB.exec("UPDATE post_revisions SET modifications = ?", <<~YAML)
      ---
      last_version_at:
      - 2013-12-12 21:40:13.225239000 Z
      - 2013-12-12 22:10:51.433689320 Z
    YAML
    pr.reload
    expect(pr.modifications).to eq(
      {
        "last_version_at" => [
          Time.parse("2013-12-12 21:40:13.225239000 Z"),
          Time.parse("2013-12-12 22:10:51.433689320 Z"),
        ],
      },
    )
  end

  it "can serialize and deserialize symbols" do
    # Plugins may store symbolized values in this column
    pr = Fabricate(:post_revision, modifications: { key: :value })
    pr.reload
    expect(pr.modifications).to eq({ key: :value })
  end

  it "can't be hidden and unlisted at the same time" do
    post_revision = Fabricate(:post_revision, hidden: true)

    expect { post_revision.unlist! }.to raise_error(ActiveRecord::CheckViolation)
  end

  it "relists an unlisted revision when hiding it" do
    post_revision = Fabricate(:post_revision, unlisted: true)

    post_revision.hide!

    expect(post_revision.reload).to have_attributes(hidden: true, unlisted: false)
  end

  describe ".latest_for" do
    fab!(:post)
    fab!(:listed_revision) { Fabricate(:post_revision, post:, number: 2) }
    fab!(:unlisted_revision) { Fabricate(:post_revision, post:, number: 3, unlisted: true) }

    it "returns the latest listed revision when skipping unlisted ones" do
      expect(described_class.latest_for(post, Guardian.new)).to eq(listed_revision)
    end

    it "returns the latest unlisted revision when no listed one is left" do
      listed_revision.unlist!

      expect(described_class.latest_for(post, Guardian.new)).to eq(unlisted_revision)
    end
  end

  describe "#modifies?" do
    it "matches string and symbol keys and returns false when absent or blank" do
      string_revision = Fabricate.build(:post_revision, modifications: { "raw" => %w[a b] })
      symbol_revision = Fabricate.build(:post_revision, modifications: { raw: %w[a b] })
      blank_revision = Fabricate.build(:post_revision, modifications: {})

      expect(string_revision.modifies?("raw")).to eq(true)
      expect(symbol_revision.modifies?("raw")).to eq(true)
      expect(string_revision.modifies?("title")).to eq(false)
      expect(blank_revision.modifies?("raw")).to eq(false)
    end
  end

  describe ".field_displaced_by_hidden?" do
    fab!(:post)

    it "returns true when a later hidden revision modifies the field across intervening visible edits" do
      Fabricate(:post_revision, post:, number: 2, modifications: { "raw" => %w[a secret] })
      Fabricate(:post_revision, post:, number: 3, modifications: { "title" => %w[t1 t2] })
      Fabricate(
        :post_revision,
        post:,
        number: 4,
        hidden: true,
        modifications: {
          "raw" => %w[secret clean],
        },
      )

      expect(
        described_class.field_displaced_by_hidden?(post_id: post.id, after_number: 2, field: "raw"),
      ).to eq(true)
    end

    it "returns false when an intervening visible revision modifies the field first" do
      Fabricate(:post_revision, post:, number: 2, modifications: { "raw" => %w[a b] })
      Fabricate(:post_revision, post:, number: 3, modifications: { "raw" => %w[b c] })
      Fabricate(
        :post_revision,
        post:,
        number: 4,
        hidden: true,
        modifications: {
          "raw" => %w[c clean],
        },
      )

      expect(
        described_class.field_displaced_by_hidden?(post_id: post.id, after_number: 2, field: "raw"),
      ).to eq(false)
    end

    it "returns false when later hidden revisions only modify unrelated fields" do
      Fabricate(:post_revision, post:, number: 2, modifications: { "raw" => %w[a b] })
      Fabricate(
        :post_revision,
        post:,
        number: 3,
        hidden: true,
        modifications: {
          "tags" => [[], ["staff"]],
        },
      )

      expect(
        described_class.field_displaced_by_hidden?(post_id: post.id, after_number: 2, field: "raw"),
      ).to eq(false)
    end

    it "fails closed when scanning exceeds HISTORY_WINDOW" do
      Fabricate(:post_revision, post:, number: 2, modifications: { "raw" => %w[a b] })
      Fabricate(:post_revision, post:, number: 3, modifications: { "title" => %w[t1 t2] })
      Fabricate(:post_revision, post:, number: 4, modifications: { "title" => %w[t2 t3] })
      Fabricate(:post_revision, post:, number: 5, modifications: { "raw" => %w[b c] })
      Fabricate(
        :post_revision,
        post:,
        number: 6,
        hidden: true,
        modifications: {
          "raw" => %w[c clean],
        },
      )

      stub_const(described_class, :HISTORY_WINDOW, 2) do
        expect(
          described_class.field_displaced_by_hidden?(
            post_id: post.id,
            after_number: 2,
            field: "raw",
          ),
        ).to eq(true)
      end
    end
  end
end

# frozen_string_literal: true

require_relative "../../../../script/bulk_import/discourse_merger/artifacts"
require_relative "../../../../script/bulk_import/discourse_merger/redirect_rules"

RSpec.describe BulkImport::DiscourseMerge::RedirectRules do
  let(:normalizer) { Permalink::Normalizer.new(described_class.entries("incoming").join("|")) }

  it "normalizes supported source paths to stable namespaced row keys" do
    {
      "t/42/" => "t/42",
      "t/stale/42/?u=alex" => "t/42",
      "t/stale/42/3/" => "t/42/3",
      "t/42/3?u=alex" => "t/42/3",
      "t/2024/42/3" => "t/42/3",
      "c/20/" => "c/20",
      "c/old-parent/old-child/20/" => "c/20",
      "tag/obsolete/14/" => "tag/14",
      "tag/14/" => "tag/14",
      "users/alex.smith/" => "u/alex.smith",
      "u/alex/" => "u/alex",
      "groups/veras-team/" => "g/veras-team",
      "g/veras-team/" => "g/veras-team",
      "badges/5/old-award/" => "badges/5",
      "pub/old-page/" => "pub/old-page",
    }.each do |source, key|
      expect(normalizer.normalize("incoming/#{source}")).to eq("incoming/#{key}")
      expect(normalizer.normalize("incoming/#{key}")).to eq("incoming/#{key}")
      expect(normalizer.normalize(source)).to eq(source)
    end
  end

  it "preserves unsupported paths, query parameters, feeds, and paths outside the source namespace" do
    %w[
      t/id_for/42
      t/external_id/42
      t/42/last/
      t/stale/42/last
      t/stale/42.rss
      t/42?u=
      t/42?filter=best
      t/42?u=alex&filter=best
      t/42?filter=best&u=alex
      p/901/alex
      p/901/77/
      p/901?u=alex
      tag/legacy/
      tag/asp.net/
      c/parent/20/l/latest/
      c/parent/20/l/top/7
      c/parent/20.rss
      tag/old/14/l/top
      tag/old/14.rss
      tag/legacy.rss/
      users/alex/activity
      users/alex.json
      groups/veras-team/members
      misc/path/?u=alex
    ].each do |source|
      path = "incoming/#{source}"
      expect(normalizer.normalize(path)).to eq(path)
    end

    expect(normalizer.normalize("other/incoming/t/old/42")).to eq("other/incoming/t/old/42")
  end
end

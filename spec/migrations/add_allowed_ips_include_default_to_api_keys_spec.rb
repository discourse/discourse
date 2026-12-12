# frozen_string_literal: true

require Rails.root.join("db/migrate/20261211184311_add_allowed_ips_include_default_to_api_keys.rb")

RSpec.describe AddAllowedIpsIncludeDefaultToApiKeys do
  def run(direction)
    migration = described_class.new
    migration.suppress_messages { migration.public_send(direction) }
  end

  def insert_key(allowed_ips)
    DB.query_single(<<~SQL, hash: SecureRandom.hex, ips: allowed_ips).first
      INSERT INTO api_keys (key_hash, truncated_key, allowed_ips, created_at, updated_at)
      VALUES (:hash, 'abcd', :ips::inet[], NOW(), NOW())
      RETURNING id
    SQL
  end

  def include_default(id)
    DB.query_single("SELECT allowed_ips_include_default FROM api_keys WHERE id = :id", id:).first
  end

  it "keeps legacy lists exclusive and lets unrestricted keys include the default" do
    run(:down)

    restricted = insert_key("{192.0.2.1,198.51.100.0/24}")
    unrestricted = insert_key(nil)
    empty = insert_key("{}")

    run(:up)

    expect(include_default(restricted)).to eq(false)
    expect(include_default(unrestricted)).to eq(true)
    expect(include_default(empty)).to eq(true)
  end
end

# encoding: utf-8
# frozen_string_literal: true

RSpec.describe ApiKey do
  fab!(:user)

  it { is_expected.to belong_to :user }
  it { is_expected.to belong_to :created_by }
  it { is_expected.to validate_length_of(:description).is_at_most(255) }
  it { is_expected.to define_enum_for(:scope_mode).with_values(%w[global read_only granular]) }

  it "validates at least one scope for granular mode" do
    api_key = ApiKey.new
    api_key.scope_mode = "granular"

    api_key.validate

    expect(api_key.errors).to contain_exactly("Api key scopes at least one must be selected")
  end

  it "validates read-only mode uses the global read scope" do
    api_key = ApiKey.new(scope_mode: "read_only")

    expect(api_key).not_to be_valid

    api_key.api_key_scopes = [ApiKeyScope.new(resource: "topics", action: "write")]
    expect(api_key).not_to be_valid

    api_key.api_key_scopes = [ApiKeyScope.new(resource: "global", action: "read")]
    expect(api_key).to be_valid
  end

  describe "scopes on keys for all users" do
    def private_messages_scope(allowed_parameters = {})
      ApiKeyScope.new(resource: "private_messages", action: "list", allowed_parameters:)
    end

    it "requires private message lists to be restricted to usernames" do
      api_key = ApiKey.new(scope_mode: "granular", api_key_scopes: [private_messages_scope])

      expect(api_key).not_to be_valid
      expect(api_key.errors.full_messages).to contain_exactly(
        I18n.t(
          "activerecord.errors.models.api_key.base.all_users_scope_requires_parameters",
          scope_name: "private_messages:list",
          parameters: "username",
        ),
      )

      api_key.api_key_scopes = [private_messages_scope("username" => [""])]
      expect(api_key).not_to be_valid

      api_key.api_key_scopes = [private_messages_scope("username" => ["bob"])]
      expect(api_key).to be_valid
    end

    it "does not require a username restriction for single-user keys" do
      api_key = ApiKey.new(user:, scope_mode: "granular", api_key_scopes: [private_messages_scope])

      expect(api_key).to be_valid
    end

    it "still allows existing unrestricted keys to be updated and revoked" do
      api_key = ApiKey.new(scope_mode: "granular", api_key_scopes: [private_messages_scope])
      api_key.save!(validate: false)

      expect {
        api_key.update!(description: "Legacy", revoked_at: Time.zone.now)
      }.not_to raise_error
    end
  end

  it "generates a key when saving" do
    api_key = ApiKey.new
    api_key.save!
    initial_key = api_key.key
    expect(initial_key.length).to eq(64)

    # Does not overwrite key when saving again
    api_key.description = "My description here"
    api_key.save!
    expect(api_key.reload.key).to eq(initial_key)
  end

  it "does not have the key when loading later from the database" do
    api_key = ApiKey.create!
    expect(api_key.key_available?).to eq(true)
    expect(api_key.key.length).to eq(64)

    api_key = ApiKey.find(api_key.id)
    expect(api_key.key_available?).to eq(false)
    expect { api_key.key }.to raise_error(ApiKey::KeyAccessError)
  end

  it "can lookup keys based on their hash" do
    key = ApiKey.create!.key
    expect(ApiKey.with_key(key).length).to eq(1)
  end

  it "can calculate the epoch correctly" do
    expect(ApiKey.last_used_epoch.to_datetime).to be_a(DateTime)

    SiteSetting.api_key_last_used_epoch = ""
    expect(ApiKey.last_used_epoch).to eq(nil)
  end

  it "can automatically revoke unused keys" do
    now = Time.now

    SiteSetting.api_key_last_used_epoch = now - 2.years
    SiteSetting.revoke_api_keys_unused_days = 180 # 6 months

    freeze_time now - 1.year
    never_used = Fabricate(:api_key)
    used_previously = Fabricate(:api_key)
    used_previously.update(last_used_at: Time.zone.now)
    used_recently = Fabricate(:api_key)

    freeze_time now - 3.months
    used_recently.update(last_used_at: Time.zone.now)

    freeze_time now
    ApiKey.revoke_unused_keys!

    [never_used, used_previously, used_recently].each(&:reload)
    expect(never_used.revoked_at).to_not eq(nil)
    expect(used_previously.revoked_at).to_not eq(nil)
    expect(used_recently.revoked_at).to eq(nil)

    # Restore them
    [never_used, used_previously, used_recently].each { |a| a.update(revoked_at: nil) }

    # Move the epoch to 1 month ago
    SiteSetting.api_key_last_used_epoch = now - 1.month
    ApiKey.revoke_unused_keys!

    [never_used, used_previously, used_recently].each(&:reload)
    expect(never_used.revoked_at).to eq(nil)
    expect(used_previously.revoked_at).to eq(nil)
    expect(used_recently.revoked_at).to eq(nil)
  end

  it "can automatically revoke keys by max life" do
    freeze_time

    SiteSetting.revoke_api_keys_maxlife_days = 2

    older_key = Fabricate(:api_key, created_at: 3.days.ago)
    newer_key = Fabricate(:api_key, created_at: 1.day.ago)
    revoked_key = Fabricate(:api_key, created_at: 3.days.ago, revoked_at: 1.day.ago)

    expect { ApiKey.revoke_max_life_keys! }.to change { older_key.reload.revoked_at }.from(nil).to(
      be_within_one_second_of Time.current
    ).and not_change { newer_key.reload.revoked_at }.and not_change {
                  revoked_key.reload.revoked_at
                }
  end

  describe "API Key scope mappings" do
    it "maps api_key permissions" do
      api_key_mappings = ApiKeyScope.scope_mappings[:topics]

      assert_responds_to(api_key_mappings.dig(:write, :actions))
      assert_responds_to(api_key_mappings.dig(:read, :actions))
      assert_responds_to(api_key_mappings.dig(:read_lists, :actions))
    end

    def assert_responds_to(mappings)
      mappings.each do |m|
        controller, method = m.split("#")
        controller_name = "#{controller.capitalize}Controller"
        expect(controller_name.constantize.method_defined?(method)).to eq(true)
      end
    end
  end

  describe "#request_allowed?" do
    let(:request) do
      ActionDispatch::TestRequest.create.tap do |request|
        request.path_parameters = { controller: "topics", action: "show", topic_id: "3" }
        request.remote_addr = "133.45.67.99"
      end
    end

    let(:env) { request.env }

    let(:key) { ApiKey.new(api_key_scopes: [scope]) }

    context "with regular scopes" do
      let(:scope) do
        ApiKeyScope.new(resource: "topics", action: "read", allowed_parameters: { topic_id: "3" })
      end

      it "allows the request if there are no allowed IPs" do
        key.allowed_ips = nil
        key.api_key_scopes = []
        expect(key.request_allowed?(env)).to eq(true)
      end

      it "rejects the request if the IP is not allowed" do
        key.allowed_ips = %w[115.65.76.87]
        expect(key.request_allowed?(env)).to eq(false)
      end

      it "allow the request if there are not allowed params" do
        scope.allowed_parameters = nil
        expect(key.request_allowed?(env)).to eq(true)
      end

      it "rejects the request when params are different" do
        request.path_parameters = { controller: "topics", action: "show", topic_id: "4" }
        expect(key.request_allowed?(env)).to eq(false)
      end

      it "accepts the request if one of the parameters match" do
        request.path_parameters = { controller: "topics", action: "show", topic_id: "4" }
        scope.allowed_parameters = { topic_id: %w[3 4] }
        expect(key.request_allowed?(env)).to eq(true)
      end

      it "rejects query parameters that try to satisfy a path restriction" do
        request.path_parameters = { controller: "topics", action: "show", topic_id: "4" }
        request.set_header("action_dispatch.request.query_parameters", { "topic_id" => "3" })

        expect(key.request_allowed?(env)).to eq(false)
      end

      it "allows separate scope rows to match alternate route selectors" do
        key.api_key_scopes = [
          scope,
          ApiKeyScope.new(
            resource: "topics",
            action: "read",
            allowed_parameters: {
              external_id: "external-3",
            },
          ),
        ]
        request.path_parameters = {
          controller: "topics",
          action: "show_by_external_id",
          external_id: "external-3",
        }

        expect(key.request_allowed?(env)).to eq(true)
      end

      it "rejects a row when a configured path selector is missing" do
        scope.allowed_parameters = { topic_id: "3", external_id: "external-3" }

        expect(key.request_allowed?(env)).to eq(false)
      end

      it "allow the request when the scope has an alias" do
        request.path_parameters = { controller: "topics", action: "show", id: "3" }
        expect(key.request_allowed?(env)).to eq(true)
      end

      it "rejects the request when the main parameter and the alias are both used" do
        request.path_parameters = { controller: "topics", action: "show", topic_id: "3", id: "3" }
        expect(key.request_allowed?(env)).to eq(false)
      end
    end

    context "with users:create scope" do
      let(:scope) { ApiKeyScope.new(resource: "users", action: "create") }

      let(:request) do
        ActionDispatch::TestRequest.create.tap do |request|
          request.path_parameters = { controller: "users", action: "create" }
          request.request_method = "POST"
        end
      end

      it "allows user creation requests" do
        expect(key.request_allowed?(env)).to eq(true)
      end

      it "rejects non-user creation requests" do
        request.path_parameters = { controller: "topics", action: "create" }
        expect(key.request_allowed?(env)).to eq(false)
      end

      it "always allows about#index" do
        request.path_parameters = { controller: "about", action: "index" }
        request.request_method = "GET"
        expect(key.request_allowed?(env)).to eq(true)
      end
    end

    context "with global:read scope" do
      let(:scope) { ApiKeyScope.new(resource: "global", action: "read") }

      it "allows only GET requests for global:read" do
        request.request_method = "GET"
        expect(key.request_allowed?(env)).to eq(true)

        request.request_method = "POST"
        expect(key.request_allowed?(env)).to eq(false)
      end
    end
  end

  describe "IP allowlist enforcement" do
    let(:request) do
      ActionDispatch::TestRequest.create.tap do |request|
        request.path_parameters = { controller: "about", action: "index" }
        request.remote_addr = "133.45.67.99"
      end
    end

    let(:env) { request.env }

    it "allows any IP when neither the key nor the site setting restricts requests" do
      SiteSetting.api_key_default_allowed_ips = ""
      key = ApiKey.new(allowed_ips: nil)
      expect(key.request_allowed?(env)).to eq(true)
    end

    it "applies the site-wide default to keys without their own allowed_ips" do
      SiteSetting.api_key_default_allowed_ips = "10.0.0.0/8"
      key = ApiKey.new(allowed_ips: nil)
      expect(key.request_allowed?(env)).to eq(false)

      SiteSetting.api_key_default_allowed_ips = "10.0.0.0/8|133.45.0.0/16"
      expect(key.request_allowed?(env)).to eq(true)
    end

    it "replaces the site-wide default with the key's own allowed_ips" do
      SiteSetting.api_key_default_allowed_ips = "133.45.0.0/16"
      key = ApiKey.new(allowed_ips: %w[133.45.67.99])
      expect(key.request_allowed?(env)).to eq(true)

      request.remote_addr = "133.45.67.100"
      expect(key.request_allowed?(env)).to eq(false)
    end

    it "allows a source only the key's own list permits, even when the default excludes it" do
      SiteSetting.api_key_default_allowed_ips = "10.0.0.0/8"
      key = ApiKey.new(allowed_ips: %w[133.45.67.99])
      expect(key.request_allowed?(env)).to eq(true)
    end

    it "accepts comma-separated defaults written around the setting UI" do
      allow(SiteSetting).to receive(:api_key_default_allowed_ips).and_return(
        "10.0.0.0/8, 133.45.0.0/16",
      )
      expect(ApiKey.default_allowed_ips).to eq(
        [IPAddr.new("10.0.0.0/8"), IPAddr.new("133.45.0.0/16")],
      )
      expect(ApiKey.new(allowed_ips: nil).request_allowed?(env)).to eq(true)
    end

    it "still denies when the invalid-default warning cannot reach Redis" do
      allow(SiteSetting).to receive(:api_key_default_allowed_ips).and_return("garbage")
      Discourse.redis.stubs(:set).raises(Redis::CannotConnectError)
      ApiKey.instance_variable_set(:@invalid_default_warned_at, nil)

      expect(ApiKey.new(allowed_ips: nil).request_allowed?(env)).to eq(false)
    end

    it "rejects unparseable entries when the site-wide default is saved" do
      expect { SiteSetting.api_key_default_allowed_ips = "garbage" }.to raise_error(
        Discourse::InvalidParameters,
      )
    end

    it "ignores unparseable entries when parsing the site-wide default" do
      allow(SiteSetting).to receive(:api_key_default_allowed_ips).and_return(
        "133.45.0.0/16|garbage",
      )
      expect(ApiKey.default_allowed_ips).to eq([IPAddr.new("133.45.0.0/16")])
      key = ApiKey.new(allowed_ips: nil)
      expect(key.request_allowed?(env)).to eq(true)
    end

    it "denies every key request when a configured default cannot parse at all" do
      allow(SiteSetting).to receive(:api_key_default_allowed_ips).and_return("garbage")
      key = ApiKey.new(allowed_ips: nil)
      expect(key.request_allowed?(env)).to eq(false)
    end

    it "treats a non-blank separator-only default as invalid and denies every key" do
      allow(SiteSetting).to receive(:api_key_default_allowed_ips).and_return("||")
      key = ApiKey.new(allowed_ips: nil)
      expect(key.request_allowed?(env)).to eq(false)
      expect(ApiKey.default_allowed_ips_invalid?).to eq(true)
    end

    it "matches IPv4 clients against stored IPv4-mapped entries" do
      key = ApiKey.new(allowed_ips: %w[::ffff:133.45.67.99])
      expect(key.request_allowed?(env)).to eq(true)
    end

    it "rejects unparseable client addresses while a policy is active" do
      request.remote_addr = "not-an-ip"
      key = ApiKey.new(allowed_ips: %w[133.45.67.99])
      expect(key.request_allowed?(env)).to eq(false)
    end

    it "matches IPv4-mapped IPv6 clients against IPv4 entries" do
      request.remote_addr = "::ffff:133.45.67.99"
      key = ApiKey.new(allowed_ips: %w[133.45.67.99])
      expect(key.request_allowed?(env)).to eq(true)
    end

    it "keeps legacy rows with uncastable stored entries revocable but denied" do
      key = Fabricate(:api_key)
      key.update_column(:allowed_ips, [nil])

      expect(key).to be_valid

      key = ApiKey.find(key.id)
      expect(key.request_allowed?(env)).to eq(false)
    end

    it "denies legacy rows that mix valid and uncastable entries, even from a listed IP" do
      key = Fabricate(:api_key)
      key.update_column(:allowed_ips, ["133.45.67.99", nil])

      key = ApiKey.find(key.id)
      expect(key.allowed_ips).to eq([IPAddr.new("133.45.67.99"), nil])
      expect(key.request_allowed?(env)).to eq(false)
    end

    it "does not resolve the client IP when no policy applies" do
      SiteSetting.api_key_default_allowed_ips = ""
      key = ApiKey.new(allowed_ips: nil)
      key.expects(:client_ip).never
      expect(key.request_allowed?(env)).to eq(true)
    end

    it "warns about an unparseable default once per throttle window" do
      allow(SiteSetting).to receive(:api_key_default_allowed_ips).and_return("garbage")
      ApiKey.instance_variable_set(:@invalid_default_warned_at, nil)
      key = ApiKey.new(allowed_ips: nil)

      logger = track_log_messages { 2.times { expect(key.request_allowed?(env)).to eq(false) } }

      warnings = logger.warnings.grep(/api_key_default_allowed_ips/)
      expect(warnings.size).to eq(1)
      expect(warnings.first).to include(RailsMultisite::ConnectionManagement.current_db)
    end
  end

  describe ".default_allowed_ips_invalid?" do
    it "is true only when a configured default has no parseable entries" do
      allow(SiteSetting).to receive(:api_key_default_allowed_ips).and_return("garbage")
      expect(ApiKey.default_allowed_ips_invalid?).to eq(true)

      allow(SiteSetting).to receive(:api_key_default_allowed_ips).and_return("1.2.3.4|garbage")
      expect(ApiKey.default_allowed_ips_invalid?).to eq(false)

      allow(SiteSetting).to receive(:api_key_default_allowed_ips).and_return("")
      expect(ApiKey.default_allowed_ips_invalid?).to eq(false)
    end
  end

  describe "allowed_ips validation" do
    it "accepts valid addresses and ranges" do
      key = ApiKey.new(allowed_ips: %w[1.2.3.4 159.153.0.0/16])
      expect(key).to be_valid
    end

    it "rejects entries that do not parse as IP addresses" do
      key = ApiKey.new(allowed_ips: %w[1.2.3.4 bogus])
      expect(key).not_to be_valid
      expect(key.errors[:allowed_ips]).to be_present
    end

    it "rejects more than the maximum number of entries" do
      ips = (1..(ApiKey::MAX_ALLOWED_IPS + 1)).map { |i| "10.0.#{i / 256}.#{i % 256}" }
      key = ApiKey.new(allowed_ips: ips)
      expect(key).not_to be_valid
      expect(key.errors[:allowed_ips]).to include(
        I18n.t(
          "activerecord.errors.models.api_key.attributes.allowed_ips.too_many",
          count: ApiKey::MAX_ALLOWED_IPS,
        ),
      )
      expect(ApiKey.new(allowed_ips: ips.first(ApiKey::MAX_ALLOWED_IPS))).to be_valid
    end

    it "rejects IPv6 zone ids, which cannot be stored as inet" do
      key = ApiKey.new(allowed_ips: %w[fe80::1%eth0])
      expect(key).not_to be_valid
      expect(key.errors[:allowed_ips]).to be_present
    end

    it "allows nil and empty allowlists" do
      expect(ApiKey.new(allowed_ips: nil)).to be_valid
      expect(ApiKey.new(allowed_ips: [])).to be_valid
    end
  end
end

# frozen_string_literal: true

RSpec.describe JoinLoader do
  fab!(:user)

  describe "#take with a relation" do
    it "loads nested belongs_to and has_one associations with inverses in one query" do
      loader = described_class.new(UserAuthToken, { user: %i[user_option user_stat] })
      token = UserAuthToken.generate!(user_id: user.id)

      queries =
        track_sql_queries do
          found = loader.take(UserAuthToken.where(id: token.id))
          expect(found).to eq(token)
          expect(found.acting_user).to eq(user)
          expect(found.acting_user.user_option.user_id).to eq(user.id)
          expect(found.acting_user.user_option.user).to equal(found.acting_user)
          expect(found.acting_user.user_stat.user_id).to eq(user.id)
          expect(found.acting_user.user_stat.user).to equal(found.acting_user)
        end

      expect(queries.size).to eq(1)
    end

    it "hydrates typed attributes and tracks in-place changes like Active Record" do
      freeze_time Time.current.change(usec: 0)
      member = Fabricate(:user, ip_address: "2001:db8::1234", date_of_birth: Date.new(1990, 2, 3))
      member.user_option.update!(
        theme_ids: [1, 2],
        understood_languages: %w[en fr],
        default_calendar: :google,
        push_notification_level: :chat_only,
      )
      token = UserAuthToken.generate!(user_id: member.id, client_ip: "192.0.2.1")
      loader = described_class.new(UserAuthToken, { user: :user_option })

      found = loader.take(UserAuthToken.where(id: token.id))
      loaded_options = found.acting_user.user_option
      expected_options = UserOption.find(member.id)

      [
        [found, UserAuthToken.find(token.id)],
        [found.acting_user, User.find(member.id)],
        [loaded_options, expected_options],
      ].each do |record, expected|
        expect(record.attributes).to eq(expected.attributes)
        expect(record.attributes.transform_values(&:class)).to eq(
          expected.attributes.transform_values(&:class),
        )
        expect(record).not_to be_changed
        expect(
          record.attributes.keys.select { |name| record.attribute_changed_in_place?(name) },
        ).to be_empty
      end

      loaded_options.theme_ids << 3
      expected_options.theme_ids << 3
      expect(loaded_options.attribute_changed_in_place?("theme_ids")).to be(true)
      expect(loaded_options.changes).to eq(expected_options.changes)

      loaded_options.save!
      expect(UserOption.find(member.id).theme_ids).to eq([1, 2, 3])
    end

    it "types extra columns selected by the relation like find_by_sql" do
      loader = described_class.new(User, :user_option)
      relation =
        User.where(id: user.id).select(
          "users.*, ARRAY[1, 2] AS extra_ids, '{\"a\": 1}'::jsonb AS extra_json, 3 AS extra_int",
        )

      found = loader.take(relation)

      expect(found.extra_ids).to eq([1, 2])
      expect(found.extra_json).to eq("a" => 1)
      expect(found.extra_int).to eq(3)
    end

    it "honours the relation's conditions, quoting, order, and annotations" do
      other = Fabricate(:user)
      loader = described_class.new(User, :user_option)

      expect(loader.take(User.where(username: "see :here 'quoted'"))).to be_nil
      expect(loader.take(User.where(id: [user.id, other.id]).order(id: :desc))).to eq(other)

      queries =
        track_sql_queries { loader.take(User.where(id: user.id).annotate("path:/latest */ x")) }
      expect(queries.first).to include("/* path:/latest * / x */")
    end

    it "returns nil without querying for null and contradictory relations" do
      loader = described_class.new(User, :user_option)

      queries =
        track_sql_queries do
          expect(loader.take(User.none)).to be_nil
          expect(loader.take(User.where(id: []))).to be_nil
        end
      expect(queries).to be_empty
    end

    it "honours skip_query_cache! and the relation's retry policy" do
      loader = described_class.new(User, :user_option, query_name: "JoinLoader Spec")
      payloads = []

      ActiveSupport::Notifications.subscribed(
        ->(*, payload) { payloads << payload if payload[:name] == "JoinLoader Spec" },
        "sql.active_record",
      ) do
        ActiveRecord::Base.cache do
          2.times { loader.take(User.where(id: user.id)) }
          2.times { loader.take(User.where(id: user.id).skip_query_cache!) }
        end
        loader.take(User.where("users.id = ?", user.id))
      end

      expect(payloads.map { |payload| payload[:cached].present? }).to eq(
        [false, true, false, false, false],
      )
      expect(
        payloads.reject { |payload| payload[:cached] }.map { |payload| payload[:allow_retry] },
      ).to eq([true, true, true, false])
    end

    it "marks missing associations as loaded nil without follow-up queries" do
      loader = described_class.new(UserAuthToken, { user: :user_option })
      token = UserAuthToken.generate!(user_id: user.id)
      UserOption.where(user_id: user.id).delete_all

      found = loader.take(UserAuthToken.where(id: token.id))
      expect(
        track_sql_queries do
          expect(found.acting_user).to eq(user)
          expect(found.acting_user.association(:user_option)).to be_loaded
          expect(found.acting_user.user_option).to be_nil
        end,
      ).to be_empty

      User.where(id: user.id).delete_all
      found = loader.take(UserAuthToken.where(id: token.id))
      expect(found.association(:user)).to be_loaded
      expect(track_sql_queries { expect(found.acting_user).to be_nil }).to be_empty
    end

    it "omits ignored columns of joined models" do
      ignored_columns = UserOption.ignored_columns
      loader = described_class.new(UserAuthToken, { user: :user_option })
      token = UserAuthToken.generate!(user_id: user.id)
      loader.take(UserAuthToken.where(id: token.id))

      UserOption.ignored_columns += ["timezone"]
      UserOption.reset_column_information

      options = loader.take(UserAuthToken.where(id: token.id)).acting_user.user_option
      expect(options.user_id).to eq(user.id)
      expect(options).not_to have_attribute(:timezone)
    ensure
      UserOption.ignored_columns = ignored_columns
      UserOption.reset_column_information
    end

    it "rejects relations it cannot load faithfully" do
      loader = described_class.new(User, :user_option)

      [
        [Post.all, /Expected a User ActiveRecord::Relation/],
        [User.includes(:user_stat), /instead of eager_load/],
        [User.eager_load(:user_stat), /instead of eager_load/],
        [User.preload(:user_stat), /instead of eager_load/],
        [User.lock, /not supported/],
        [User.readonly, /not supported/],
        [User.strict_loading, /not supported/],
        [User.limit(5), /not supported/],
      ].each do |relation, pattern|
        expect { loader.take(relation) }.to raise_error(ArgumentError, pattern)
      end
    end

    it "rejects unsupported associations" do
      polymorphic_has_one =
        Class.new(ActiveRecord::Base) do
          self.table_name = "posts"
          def self.name = "JoinLoaderPolymorphicHasOne"
          has_one :upload_reference, as: :target
        end
      sti_target =
        Class.new(ActiveRecord::Base) do
          self.table_name = "users"
          def self.name = "JoinLoaderStiTarget"
          has_one :reviewable_user, foreign_key: :target_id
        end

      user_with_tokens =
        Class.new(ActiveRecord::Base) do
          self.table_name = "users"
          def self.name = "JoinLoaderUserWithTokens"
          has_one :user_auth_token, foreign_key: :user_id
        end
      user_option_by_name =
        Class.new(ActiveRecord::Base) do
          self.table_name = "user_options"
          def self.name = "JoinLoaderUserOptionByName"
          belongs_to :named_user, class_name: "User", foreign_key: :timezone, primary_key: :name
        end
      method_scoped_target =
        Class.new(ActiveRecord::Base) do
          self.table_name = "users"
          def self.name = "JoinLoaderMethodScopedTarget"
          def self.default_scope = where(active: true)
        end
      method_scoped_parent =
        Class.new(ActiveRecord::Base) do
          self.table_name = "user_options"
          def self.name = "JoinLoaderMethodScopedParent"
          belongs_to :target, class_name: "JoinLoaderMethodScopedTarget", foreign_key: :user_id
        end

      cases = [
        [User, :does_not_exist, /Unknown association/],
        [User, :posts, /only supports belongs_to and has_one/],
        [User, :primary_email, /Scoped association/],
        [User, :master_user, /Through association/],
        [UploadReference, :target, /Polymorphic association/],
        [polymorphic_has_one, :upload_reference, /Polymorphic association/],
        [sti_target, :reviewable_user, /STI type condition/],
        [user_with_tokens, :user_auth_token, /needs a unique index on user_auth_tokens.user_id/],
        [user_option_by_name, :named_user, /belongs_to :named_user .* unique index on users.name/],
        [Topic, :topic_embed, /default scope/],
        [method_scoped_parent, :target, /default scope/],
      ]
      stub_const(Object, :JoinLoaderMethodScopedTarget, method_scoped_target) do
        cases.each do |model, assoc, pattern|
          expect { described_class.new(model, assoc).take(model.all) }.to raise_error(
            ArgumentError,
            pattern,
          )
        end
      end
    end

    context "when the relation has an offset" do
      subject(:record) { loader.take(users.offset(1)) }

      fab!(:newer_user, :user)

      let(:loader) { described_class.new(User, :user_option) }
      let(:users) { User.where(id: [user.id, newer_user.id]).order(id: :desc) }

      it "skips the records before the offset" do
        expect(record).to eq(user)
      end
    end
  end

  describe "#take with a compiled query" do
    def payloads_named(name)
      payloads = []
      ActiveSupport::Notifications.subscribed(
        ->(*, payload) { payloads << payload if payload[:name] == name },
        "sql.active_record",
      ) { yield }
      payloads
    end

    it "compiles the query once and binds each value to every use of its placeholder" do
      other = Fabricate(:user, active: false)
      compiles = 0
      loader =
        described_class.compile(User, :user_option, query_name: "JoinLoader Compiled") do |params|
          compiles += 1
          # Created in a different order from the one the SQL uses them in.
          active = params.bind
          name = params.bind
          User.where(username: name).or(User.where(username_lower: name)).where(active:)
        end

      payloads =
        payloads_named("JoinLoader Compiled") do
          expect(loader.take(true, user.username)).to eq(user)
          expect(loader.take(true, other.username_lower)).to be_nil
          found = loader.take(false, other.username_lower)
          expect(found).to eq(other)
          expect(
            track_sql_queries { expect(found.user_option.user_id).to eq(other.id) },
          ).to be_empty
        end

      expect(compiles).to eq(1)
      expect(payloads.map { |payload| payload[:allow_retry] }).to eq([true, true, true])
    end

    it "casts values like find_by and returns nil for out-of-range values without querying" do
      loader = described_class.compile(User, :user_option) { |params| User.where(id: params.bind) }

      expect(loader.take("#{user.id}-#{user.username}")).to eq(user)
      expect(loader.take(nil)).to be_nil
      expect(
        track_sql_queries { expect(loader.take("999999999999999999999")).to be_nil },
      ).to be_empty
    end

    it "builds the relation with real values instead of compiling under an active scope" do
      loader = described_class.compile(User, :user_option) { |params| User.where(id: params.bind) }

      expect(User.where(active: false).scoping { loader.take(user.id) }).to be_nil
      expect(loader.take(user.id)).to eq(user)
      expect(User.where(active: false).scoping { loader.take(user.id) }).to be_nil
    end

    it "builds the relation with real values for values that need other predicates" do
      loader = described_class.compile(User, :user_option) { |params| User.where(id: params.bind) }

      expect(loader.take([user.id])).to eq(user)
      expect(loader.take(user.id..user.id)).to eq(user)
      expect(loader.take(nil)).to be_nil
      expect { loader.take([user.id], user.id) }.to raise_error(ArgumentError, /More values/)
    end

    it "rejects values that would be frozen into the compiled statement" do
      loader =
        described_class.compile(User, :user_option) do |params|
          User.where(id: params.bind).where(active: true)
        end

      expect { loader.take(user.id) }.to raise_error(ArgumentError, /active would be compiled/)
    end

    it "drops root columns ignored after the statement was compiled" do
      ignored_columns = User.ignored_columns
      loader = described_class.compile(User, :user_option) { |params| User.where(id: params.bind) }
      loader.take(user.id)

      User.ignored_columns += ["title"]
      User.reset_column_information

      found = loader.take(user.id)
      expect(found).to eq(user)
      expect(found).not_to have_attribute(:title)
    ensure
      User.ignored_columns = ignored_columns
      User.reset_column_information
    end

    it "supports prepared statements" do
      loader =
        described_class.compile(User, :user_option, query_name: "JoinLoader Prepared") do |params|
          User.where(id: params.bind)
        end
      ActiveRecord::Base.lease_connection.stubs(:prepared_statements).returns(true)

      found = nil
      payloads = payloads_named("JoinLoader Prepared") { found = loader.take(user.id) }

      expect(found).to eq(user)
      expect(found.user_option.user_id).to eq(user.id)
      expect(payloads.map { |payload| [payload[:sql].include?("$1"), payload[:binds].size] }).to eq(
        [[true, 2]],
      )
    end

    it "rejects a block on .new, .compile without a block, a wrong number of values, and unused binds" do
      expect {
        described_class.new(User, :user_option) { |params| User.where(id: params.bind) }
      }.to raise_error(ArgumentError, /JoinLoader.compile/)
      expect { described_class.compile(User, :user_option) }.to raise_error(
        ArgumentError,
        /block is required/,
      )

      loader = described_class.compile(User, :user_option) { |params| User.where(id: params.bind) }
      unused =
        described_class.compile(User, :user_option) do |params|
          params.bind
          User.all
        end

      expect { loader.take(user.id, user.id) }.to raise_error(ArgumentError, /given 2, expected 1/)
      expect { unused.take(user.id) }.to raise_error(ArgumentError, /Every params.bind/)
    end

    context "when the query has an offset" do
      subject(:loader) do
        described_class.compile(User, :user_option) do |params|
          User.where(id: params.bind).offset(1)
        end
      end

      it "rejects the query" do
        expect { loader.take(user.id) }.to raise_error(ArgumentError, /offset is not supported/)
      end
    end

    context "when statements are not prepared" do
      subject(:payloads) { payloads_named("JoinLoader Unprepared") { loader.take(user.id) } }

      let(:loader) do
        described_class.compile(User, :user_option, query_name: "JoinLoader Unprepared") do |params|
          User.where(id: params.bind)
        end
      end
      let(:binds) { payloads.map { |payload| payload[:binds] } }
      let(:sql) { payloads.first[:sql] }

      before do
        allow(ActiveRecord::Base.lease_connection).to receive(:prepared_statements).and_return(
          false,
        )
      end

      it "sends one query without binds" do
        expect(binds).to eq([[]])
      end

      it "writes the value into the SQL" do
        expect(sql).to include(%Q("users"."id" = #{user.id}))
      end
    end
  end
end

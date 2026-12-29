# frozen_string_literal: true

RSpec.describe DiscourseSolved::AcceptedAnswerCache do
  fab!(:category)
  fab!(:other_category, :category)

  def setting_queries(&block)
    track_sql_queries(&block).select do |query|
      query.include?("discourse_solved_category_settings")
    end
  end

  def cache_clear_messages(&block)
    MessageBus
      .track_publish(DistributedCache::Manager::CHANNEL_NAME, &block)
      .select do |message|
        message.data[:hash_key] == "allowed_accepted" && message.data[:op] == :clear
      end
  end

  describe "lazy loading" do
    it "loads all settings in a single query and serves subsequent reads without SQL" do
      DiscourseSolved::CategorySetting.create!(
        category:,
        enable_accepted_answers: true,
        notify_on_staff_accept_solved: true,
        empty_box_on_unsolved: true,
        shared_issues_enabled: false,
        auto_close_hours: 48,
      )

      expect(
        setting_queries { expect(described_class.empty_box_on_unsolved?(nil)).to eq(false) },
      ).to be_empty
      expect(setting_queries { expect(described_class.allowed?(nil)).to eq(false) }).to be_empty
      expect(
        setting_queries { expect(described_class.shared_issues_enabled?(nil)).to eq(true) },
      ).to be_empty
      expect(
        setting_queries do
          expect(described_class.settings_for(nil)).to eq(described_class::DEFAULT_SETTINGS)
        end,
      ).to be_empty

      cold_queries =
        setting_queries { expect(described_class.empty_box_on_unsolved?(category.id)).to eq(true) }
      expect(cold_queries.size).to eq(1)

      warm_queries =
        setting_queries do
          settings = described_class.settings_for(category.id)
          expect(settings).to be_frozen
          expect(settings).to have_attributes(
            enable_accepted_answers: true,
            notify_on_staff_accept_solved: true,
            empty_box_on_unsolved: true,
            shared_issues_enabled: false,
            auto_close_hours: 48,
          )
          expect(described_class.settings_for(other_category.id)).to eq(
            described_class::DEFAULT_SETTINGS,
          )
          expect(described_class.empty_box_on_unsolved?(category.id)).to eq(true)
          expect(described_class.empty_box_on_unsolved?(other_category.id)).to eq(false)
          expect(described_class.allowed?(category.id)).to eq(true)
          expect(described_class.allowed?(other_category.id)).to eq(false)
          expect(described_class.shared_issues_enabled?(category.id)).to eq(false)
          expect(described_class.shared_issues_enabled?(other_category.id)).to eq(true)

          allowed_set = described_class.allowed
          expect(allowed_set).to be_frozen
          expect(allowed_set).to include(category.id)
          expect(described_class.allowed).to equal(allowed_set)
        end
      expect(warm_queries).to be_empty
    end

    it "clears only the local process cache without publishing MessageBus messages via clear_local_cache!" do
      DiscourseSolved::CategorySetting.create!(category:, enable_accepted_answers: true)
      expect(described_class.allowed?(category.id)).to eq(true)

      messages = cache_clear_messages { described_class.clear_local_cache! }
      expect(messages).to be_empty

      queries = setting_queries { expect(described_class.allowed?(category.id)).to eq(true) }
      expect(queries.size).to eq(1)
    end

    it "does not cache uncommitted rows when read cold inside a rolled-back transaction" do
      described_class.clear_local_cache!

      in_tx_value = nil
      ActiveRecord::Base.transaction(requires_new: true) do
        DiscourseSolved::CategorySetting.create!(category:, enable_accepted_answers: true)
        in_tx_value = described_class.allowed?(category.id)
        raise ActiveRecord::Rollback
      end

      expect(in_tx_value).to eq(true)
      expect(described_class.allowed?(category.id)).to eq(false)
    end
  end

  describe "invalidation" do
    it "invalidates on model create, update, destroy, and category destroy" do
      expect(described_class.allowed?(category.id)).to eq(false)
      expect(described_class.empty_box_on_unsolved?(category.id)).to eq(false)
      expect(described_class.shared_issues_enabled?(category.id)).to eq(true)
      expect(described_class.settings_for(category.id).auto_close_hours).to eq(0)

      setting =
        DiscourseSolved::CategorySetting.create!(
          category:,
          enable_accepted_answers: true,
          notify_on_staff_accept_solved: true,
          empty_box_on_unsolved: true,
          shared_issues_enabled: false,
          auto_close_hours: 24,
        )
      expect(described_class.allowed?(category.id)).to eq(true)
      expect(described_class.empty_box_on_unsolved?(category.id)).to eq(true)
      expect(described_class.shared_issues_enabled?(category.id)).to eq(false)
      expect(described_class.settings_for(category.id).notify_on_staff_accept_solved?).to eq(true)
      expect(described_class.settings_for(category.id).auto_close_hours).to eq(24)

      setting.update!(
        empty_box_on_unsolved: false,
        shared_issues_enabled: true,
        notify_on_staff_accept_solved: false,
        auto_close_hours: 72,
      )
      expect(described_class.empty_box_on_unsolved?(category.id)).to eq(false)
      expect(described_class.shared_issues_enabled?(category.id)).to eq(true)
      expect(described_class.settings_for(category.id).notify_on_staff_accept_solved?).to eq(false)
      expect(described_class.settings_for(category.id).auto_close_hours).to eq(72)

      setting.destroy!
      expect(described_class.allowed?(category.id)).to eq(false)
      expect(described_class.settings_for(category.id)).to eq(described_class::DEFAULT_SETTINGS)

      disposable_category = Fabricate(:category)
      disposable_category.enable_accepted_answers = true
      disposable_category.save!
      expect(described_class.allowed?(disposable_category.id)).to eq(true)

      disposable_category.destroy!
      expect(described_class.allowed?(disposable_category.id)).to eq(false)
    end

    it "clears admin dashboard availability caches when a category setting commits" do
      Discourse.cache.write(DiscourseSolved::ADMIN_DASHBOARD_KPI_ENABLED_CACHE_KEY, false)
      Discourse.cache.write(DiscourseSolved::AdminDashboardSupport::AVAILABILITY_CACHE_KEY, false)

      setting = DiscourseSolved::CategorySetting.create!(category:, enable_accepted_answers: true)

      expect(Discourse.cache.read(DiscourseSolved::ADMIN_DASHBOARD_KPI_ENABLED_CACHE_KEY)).to be_nil
      expect(
        Discourse.cache.read(DiscourseSolved::AdminDashboardSupport::AVAILABILITY_CACHE_KEY),
      ).to be_nil

      Discourse.cache.write(DiscourseSolved::ADMIN_DASHBOARD_KPI_ENABLED_CACHE_KEY, true)
      Discourse.cache.write(DiscourseSolved::AdminDashboardSupport::AVAILABILITY_CACHE_KEY, true)

      setting.destroy!

      expect(Discourse.cache.read(DiscourseSolved::ADMIN_DASHBOARD_KPI_ENABLED_CACHE_KEY)).to be_nil
      expect(
        Discourse.cache.read(DiscourseSolved::AdminDashboardSupport::AVAILABILITY_CACHE_KEY),
      ).to be_nil
    end

    it "invalidates after two saves in the same transaction changing different columns" do
      setting =
        DiscourseSolved::CategorySetting.create!(
          category:,
          enable_accepted_answers: false,
          auto_close_hours: 0,
        )
      expect(described_class.allowed?(category.id)).to eq(false)
      expect(described_class.settings_for(category.id).auto_close_hours).to eq(0)

      messages =
        cache_clear_messages do
          ActiveRecord::Base.transaction(requires_new: true) do
            setting.update!(enable_accepted_answers: true, empty_box_on_unsolved: true)
            setting.update!(auto_close_hours: 48, notify_on_staff_accept_solved: true)
          end
        end

      expect(messages).not_to be_empty
      expect(described_class.settings_for(category.id)).to have_attributes(
        enable_accepted_answers: true,
        empty_box_on_unsolved: true,
        auto_close_hours: 48,
        notify_on_staff_accept_solved: true,
      )
    end

    it "invalidates only after commit and ignores rolled-back transactions" do
      expect(described_class.empty_box_on_unsolved?(category.id)).to eq(false)

      rollback_messages =
        cache_clear_messages do
          ActiveRecord::Base.transaction(requires_new: true) do
            category.empty_box_on_unsolved = true
            category.save!
            raise ActiveRecord::Rollback
          end
        end

      expect(rollback_messages).to be_empty
      expect(
        setting_queries do
          expect(described_class.empty_box_on_unsolved?(category.id)).to eq(false)
        end,
      ).to be_empty

      in_tx_queries = nil
      in_tx_value = nil
      commit_messages =
        cache_clear_messages do
          ActiveRecord::Base.transaction(requires_new: true) do
            category.reload
            category.empty_box_on_unsolved = true
            category.save!

            in_tx_queries =
              setting_queries { in_tx_value = described_class.empty_box_on_unsolved?(category.id) }
          end
        end

      expect(in_tx_queries).to be_empty
      expect(in_tx_value).to eq(false)
      expect(commit_messages).not_to be_empty
      expect(described_class.empty_box_on_unsolved?(category.id)).to eq(true)
    end

    it "invalidates across solved_enabled toggles and edits made while disabled" do
      category.empty_box_on_unsolved = true
      category.save!
      expect(described_class.empty_box_on_unsolved?(category.id)).to eq(true)

      disable_messages = cache_clear_messages { SiteSetting.solved_enabled = false }
      expect(disable_messages).not_to be_empty

      category.empty_box_on_unsolved = false
      category.save!

      enable_messages = cache_clear_messages { SiteSetting.solved_enabled = true }
      expect(enable_messages).not_to be_empty
      expect(described_class.empty_box_on_unsolved?(category.id)).to eq(false)
    end

    it "invalidates after a backup restore completes" do
      expect(described_class.empty_box_on_unsolved?(category.id)).to eq(false)

      DB.exec(<<~SQL, category_id: category.id)
          INSERT INTO discourse_solved_category_settings (
            category_id, enable_accepted_answers, notify_on_staff_accept_solved,
            empty_box_on_unsolved, shared_issues_enabled, auto_close_hours,
            created_at, updated_at
          )
          VALUES (:category_id, TRUE, FALSE, TRUE, TRUE, 0, NOW(), NOW())
        SQL

      expect(described_class.empty_box_on_unsolved?(category.id)).to eq(false)

      DiscourseEvent.trigger(:restore_complete)

      expect(described_class.empty_box_on_unsolved?(category.id)).to eq(true)
    end

    it "does not invalidate when unrelated category attributes change" do
      DiscourseSolved::CategorySetting.create!(category:, auto_close_hours: 12)
      expect(described_class.settings_for(category.id).auto_close_hours).to eq(12)

      messages = cache_clear_messages { category.update!(name: "Renamed Category") }

      expect(messages).to be_empty
      expect(
        setting_queries do
          expect(described_class.settings_for(category.id).auto_close_hours).to eq(12)
        end,
      ).to be_empty
    end
  end
end

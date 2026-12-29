# frozen_string_literal: true

RSpec.describe DiscourseUpdates do
  def stub_whats_new_upcoming_changes!(changes)
    UpcomingChanges.stubs(:whats_new_upcoming_changes).returns(changes)
  end

  def stub_data(latest, missing, updated_at)
    DiscourseUpdates.latest_version = latest
    DiscourseUpdates.missing_versions_count = missing
    DiscourseUpdates.updated_at = updated_at
  end

  subject(:version) { DiscourseUpdates.check_version }

  let(:permanent_upcoming_changes) do
    [
      {
        setting: :enable_upload_debug_mode,
        humanized_name: "Enable upload debug mode",
        description: "Debug uploads.",
        upcoming_change: {
          learn_more_url: "https://meta.discourse.org/t/-/1234",
          image: {
            url: "#{Discourse.base_url}/images/upcoming_changes/enable_upload_debug_mode.png",
          },
        },
      },
    ]
  end

  context "when version check was done at the current installed version" do
    before { DiscourseUpdates.last_installed_version = Discourse::VERSION::STRING }

    context "when a good version check request happened recently" do
      context "when server is up-to-date" do
        let(:time) { 12.hours.ago }

        before { stub_data(Discourse::VERSION::STRING, 0, time) }

        it "returns all the version fields" do
          expect(version.latest_version).to eq(Discourse::VERSION::STRING)
          expect(version.missing_versions_count).to eq(0)
          expect(version.installed_version).to eq(Discourse::VERSION::STRING)
          expect(version.stale_data).to eq(false)
        end

        it "returns the timestamp of the last version check" do
          expect(version.updated_at).to be_within_one_second_of(time)
        end
      end

      context "when server is not up-to-date" do
        let(:time) { 12.hours.ago }

        before { stub_data("0.9.0", 2, time) }

        it "returns all the version fields" do
          expect(version.latest_version).to eq("0.9.0")
          expect(version.missing_versions_count).to eq(2)
          expect(version.installed_version).to eq(Discourse::VERSION::STRING)
        end

        it "returns the timestamp of the last version check" do
          expect(version.updated_at).to be_within_one_second_of(time)
        end
      end
    end

    context "when a version check has never been performed" do
      before { stub_data(nil, nil, nil) }

      it "returns the installed version" do
        expect(version.installed_version).to eq(Discourse::VERSION::STRING)
      end

      it "indicates that version check has not been performed" do
        expect(version.updated_at).to eq(nil)
        expect(version.stale_data).to eq(true)
      end

      it "does not return latest version info" do
        expect(version.latest_version).to eq(nil)
        expect(version.missing_versions_count).to eq(nil)
      end

      it "queues a version check" do
        expect_enqueued_with(job: :call_discourse_hub) { version }
      end
    end

    # These cases should never happen anymore, but keep the specs to be sure
    # they're handled in a sane way.
    context "with old version check data" do
      shared_examples "queue version check and report that version is ok" do
        it "queues a version check" do
          expect_enqueued_with(job: :call_discourse_hub) { version }
        end

        it "reports 0 missing versions" do
          expect(version.missing_versions_count).to eq(0)
        end

        it "reports that a version check will be run soon" do
          expect(version.version_check_pending).to eq(true)
        end
      end

      context "when installed is latest" do
        before { stub_data(Discourse::VERSION::STRING, 1, 8.hours.ago) }

        include_examples "queue version check and report that version is ok"
      end

      context "when installed does not match latest version, but missing_versions_count is 0" do
        before { stub_data("0.10.10.123", 0, 8.hours.ago) }

        include_examples "queue version check and report that version is ok"
      end
    end
  end

  context "when version check was done at a different installed version" do
    before { DiscourseUpdates.last_installed_version = "0.9.1" }

    shared_examples "when last_installed_version is old" do
      it "queues a version check" do
        expect_enqueued_with(job: :call_discourse_hub) { version }
      end

      it "reports 0 missing versions" do
        expect(version.missing_versions_count).to eq(0)
      end

      it "reports that a version check will be run soon" do
        expect(version.version_check_pending).to eq(true)
      end
    end

    context "when missing_versions_count is 0" do
      before { stub_data("0.9.7", 0, 8.hours.ago) }

      include_examples "when last_installed_version is old"
    end

    context "when missing_versions_count is not 0" do
      before { stub_data("0.9.7", 1, 8.hours.ago) }

      include_examples "when last_installed_version is old"
    end
  end

  describe "new features" do
    fab!(:admin)
    fab!(:admin2, :admin)
    let!(:last_item_date) { 5.minutes.ago }
    let!(:sample_features) do
      [
        {
          "emoji" => "🤾",
          "title" => "Super Fruits",
          "description" => "Taste explosion!",
          "created_at" => 40.minutes.ago,
        },
        {
          "emoji" => "🙈",
          "title" => "Fancy Legumes",
          "description" => "Magic legumes!",
          "created_at" => 15.minutes.ago,
        },
        {
          "emoji" => "🤾",
          "title" => "Quality Veggies",
          "description" => "Green goodness!",
          "created_at" => last_item_date,
        },
      ]
    end

    before(:each) do
      stub_whats_new_upcoming_changes!([])

      Discourse.redis.del "new_features_last_seen_user_#{admin.id}"
      Discourse.redis.del "new_features_last_seen_user_#{admin2.id}"
      DiscourseUpdates.update_new_features(MultiJson.dump(sample_features))
    end

    after { DiscourseUpdates.clean_state }

    it "returns all items on the first run" do
      result = DiscourseUpdates.new_features

      expect(result.length).to eq(3)
      expect(result[2]["title"]).to eq("Super Fruits")
    end

    it "correctly marks unseen items by user" do
      DiscourseUpdates.stubs(:new_features_last_seen).with(admin.id).returns(10.minutes.ago)
      DiscourseUpdates.stubs(:new_features_last_seen).with(admin2.id).returns(30.minutes.ago)

      expect(DiscourseUpdates.has_unseen_features?(admin.id)).to eq(true)
      expect(DiscourseUpdates.has_unseen_features?(admin2.id)).to eq(true)
    end

    it "can mark features as seen for a given user" do
      expect(DiscourseUpdates.has_unseen_features?(admin.id)).to be_truthy

      DiscourseUpdates.mark_new_features_as_seen(admin.id)
      expect(DiscourseUpdates.has_unseen_features?(admin.id)).to eq(false)

      # doesn't affect another user
      expect(DiscourseUpdates.has_unseen_features?(admin2.id)).to eq(true)
    end

    it "correctly sees newly added features as unseen" do
      DiscourseUpdates.mark_new_features_as_seen(admin.id)
      expect(DiscourseUpdates.has_unseen_features?(admin.id)).to eq(false)
      expect(DiscourseUpdates.new_features_last_seen(admin.id)).to be_within(1.second).of(
        last_item_date,
      )

      updated_features = [
        { "emoji" => "🤾", "title" => "Brand New Item", "created_at" => 2.minutes.ago },
      ]
      updated_features += sample_features

      DiscourseUpdates.update_new_features(MultiJson.dump(updated_features))
      expect(DiscourseUpdates.has_unseen_features?(admin.id)).to eq(true)
    end

    it "filters out entries that raise while validating feed metadata" do
      malformed_features = [
        { "emoji" => "🤾", "title" => "Bells", "created_at" => 2.days.ago },
        {
          "emoji" => "🙈",
          "title" => "Broken plugin row",
          "created_at" => 1.day.ago,
          "discourse_version" => "blah",
        },
      ]

      Discourse.redis.set("new_features", MultiJson.dump(malformed_features))
      Discourse
        .expects(:has_needed_version?)
        .with(Discourse::VERSION::STRING, "blah")
        .once
        .raises(StandardError)

      result = DiscourseUpdates.new_features
      expect(result.map { |item| item["title"] }).to eq(["Bells"])
    end

    it "correctly shows features by Discourse version" do
      features_with_versions = [
        { "emoji" => "🤾", "title" => "Bells", "created_at" => 2.days.ago },
        {
          "emoji" => "🙈",
          "title" => "Whistles",
          "created_at" => 120.minutes.ago,
          :discourse_version => "2.6.0.beta1",
        },
        {
          "emoji" => "🙈",
          "title" => "Confetti",
          "created_at" => 15.minutes.ago,
          :discourse_version => "2.7.0.beta2",
        },
        {
          "emoji" => "🤾",
          "title" => "Not shown yet",
          "created_at" => 10.minutes.ago,
          :discourse_version => "2.7.0.beta5",
        },
        {
          "emoji" => "🤾",
          "title" => "Not shown yet (beta < stable)",
          "created_at" => 10.minutes.ago,
          :discourse_version => "2.7.0",
        },
        {
          "emoji" => "🤾",
          "title" => "Ignore invalid version",
          "created_at" => 10.minutes.ago,
          :discourse_version => "invalid-version",
        },
      ]

      Discourse.redis.set("new_features", MultiJson.dump(features_with_versions))
      DiscourseUpdates.last_installed_version = "2.7.0.beta2"
      result = DiscourseUpdates.new_features

      expect(result.length).to eq(3)
      expect(result[0]["title"]).to eq("Confetti")
      expect(result[1]["title"]).to eq("Whistles")
      expect(result[2]["title"]).to eq("Bells")
    end

    it "correctly shows features by commit hash" do
      features_with_versions = [
        { "emoji" => "🤾", "title" => "Bells", "created_at" => 2.days.ago },
        {
          "emoji" => "🙈",
          "title" => "Whistles",
          "created_at" => 120.minutes.ago,
          "discourse_version" => "208cc7b0dd4bcd134297ce076e7263d2898740e9",
        },
        {
          "emoji" => "🙈",
          "title" => "Confetti",
          "created_at" => 15.minutes.ago,
          "discourse_version" => "05a7fc954a620800ee99ecdbabcfd41572706674",
        },
      ]

      GitUtils.stubs(:has_commit?).with("208cc7b0dd4bcd134297ce076e7263d2898740e9").returns(true)
      GitUtils.stubs(:has_commit?).with("05a7fc954a620800ee99ecdbabcfd41572706674").returns(false)

      Discourse.redis.set("new_features", MultiJson.dump(features_with_versions))
      result = DiscourseUpdates.new_features

      expect(result.length).to eq(2)
      expect(result[0]["title"]).to eq("Whistles")
      expect(result[1]["title"]).to eq("Bells")
    end

    it "correctly shows features when related plugins are installed" do
      Discourse.stubs(:plugins_by_name).returns({ "discourse-ai" => true })

      features_with_versions = [
        {
          "emoji" => "🤾",
          "title" => "Bells",
          "created_at" => 2.days.ago,
          "plugin_name" => "discourse-ai",
        },
        { "emoji" => "🙈", "title" => "Whistles", "created_at" => 3.days.ago, "plugin_name" => "" },
        {
          "emoji" => "🙈",
          "title" => "Confetti",
          "created_at" => 4.days.ago,
          "plugin_name" => "uninstalled-plugin",
        },
      ]

      Discourse.redis.set("new_features", MultiJson.dump(features_with_versions))
      DiscourseUpdates.last_installed_version = "2.7.0.beta2"
      result = DiscourseUpdates.new_features

      expect(result.length).to eq(2)
      expect(result[0]["title"]).to eq("Bells")
      expect(result[1]["title"]).to eq("Whistles")
    end

    it "correctly refetches features if force_refresh is used" do
      DiscourseUpdates.expects(:update_new_features).once
      result = DiscourseUpdates.new_features
      expect(result.length).to eq(3)
      result = DiscourseUpdates.new_features(force_refresh: true)
      expect(result.length).to eq(3)
    end

    context "when the only unseen item is an injected permanent upcoming change" do
      before do
        Discourse.redis.del("new_features_last_seen_user_#{admin.id}")
        Discourse.redis.set("new_features", MultiJson.dump([]))

        stub_whats_new_upcoming_changes!(permanent_upcoming_changes)
        UpcomingChangeEvent.create!(
          event_type: :status_changed,
          upcoming_change_name: "enable_upload_debug_mode",
          event_data: {
            new_value: "permanent",
          },
        )

        UpcomingChanges.stubs(:image_exists?).returns(true)
        UpcomingChanges.stubs(:image_data).returns(
          {
            url: "#{Discourse.base_url}/images/upcoming_changes/enable_upload_debug_mode.png",
            width: 244,
            height: 66,
          },
        )

        DiscourseUpdates.refresh_latest_new_feature_created_at!
      end

      it "marks the injected item as seen" do
        freeze_time
        expect(DiscourseUpdates.has_unseen_features?(admin.id)).to eq(true)
        DiscourseUpdates.mark_new_features_as_seen(admin.id)
        expect(DiscourseUpdates.has_unseen_features?(admin.id)).to eq(false)
      end
    end

    it "keeps the cached features when the endpoint does not return 200" do
      stub_request(:get, DiscourseUpdates.new_features_full_endpoint_url).to_return(
        status: 302,
        body: "<html>Moved</html>",
      )

      expect { DiscourseUpdates.update_new_features }.to raise_error(FinalDestination::HTTPError)
      expect(DiscourseUpdates.new_features.map { |f| f["title"] }).to include("Super Fruits")
    end
  end

  describe ".latest_new_feature_created_at" do
    let!(:newest_date) { 5.minutes.ago }
    let!(:sample_features) do
      [
        { "emoji" => "🤾", "title" => "Old Feature", "created_at" => 40.minutes.ago },
        { "emoji" => "🙈", "title" => "Middle Feature", "created_at" => 15.minutes.ago },
        { "emoji" => "🤾", "title" => "Newest Feature", "created_at" => newest_date },
      ]
    end

    before { stub_whats_new_upcoming_changes!([]) }

    after { DiscourseUpdates.clean_state }

    it "returns the timestamp derived when the feed was stored" do
      DiscourseUpdates.update_new_features(MultiJson.dump(sample_features))

      expect(DiscourseUpdates.latest_new_feature_created_at).to be_within(1.second).of(newest_date)
    end

    it "never derives the timestamp itself" do
      Discourse.redis.set("new_features", MultiJson.dump(sample_features))
      GitUtils.expects(:has_commit?).never
      DiscourseUpdates.expects(:merge_new_features_with_upcoming_changes).never

      expect(DiscourseUpdates.latest_new_feature_created_at).to be_nil
    end

    it "returns the cached value even when the stored feed is unreadable" do
      DiscourseUpdates.update_new_features(MultiJson.dump(sample_features))

      Discourse.redis.set("new_features", "invalid json")
      expect(DiscourseUpdates.latest_new_feature_created_at).to be_within(1.second).of(newest_date)
    end

    it "returns nil when no features exist" do
      DiscourseUpdates.update_new_features(MultiJson.dump([]))

      expect(DiscourseUpdates.latest_new_feature_created_at).to be_nil
    end

    it "is refreshed by update_new_features" do
      DiscourseUpdates.update_new_features(MultiJson.dump(sample_features))

      new_date = 1.minute.ago
      new_features = [{ "emoji" => "🤾", "title" => "Brand New", "created_at" => new_date }]
      DiscourseUpdates.update_new_features(MultiJson.dump(new_features))

      expect(DiscourseUpdates.latest_new_feature_created_at).to be_within(1.second).of(new_date)
    end

    it "is cleared when the refreshed feed has no features left" do
      DiscourseUpdates.update_new_features(MultiJson.dump(sample_features))
      expect(Discourse.redis.get("latest_new_feature_created_at")).to be_present

      DiscourseUpdates.update_new_features(MultiJson.dump([]))
      expect(Discourse.redis.get("latest_new_feature_created_at")).to be_nil
    end

    it "is invalidated by clean_state" do
      DiscourseUpdates.update_new_features(MultiJson.dump(sample_features))
      expect(Discourse.redis.get("latest_new_feature_created_at")).to be_present

      DiscourseUpdates.clean_state
      expect(Discourse.redis.get("latest_new_feature_created_at")).to be_nil
    end
  end

  describe "has_unseen_features?" do
    fab!(:admin)
    let!(:feature_date) { 5.minutes.ago }
    let!(:sample_features) do
      [{ "emoji" => "🤾", "title" => "A Feature", "created_at" => feature_date }]
    end

    before do
      stub_whats_new_upcoming_changes!([])
      DiscourseUpdates.clean_state
    end

    after { DiscourseUpdates.clean_state }

    it "uses the cached timestamp instead of recomputing" do
      DiscourseUpdates.update_new_features(MultiJson.dump(sample_features))

      Discourse.redis.set("new_features", "invalid json")
      expect(DiscourseUpdates.has_unseen_features?(admin.id)).to eq(true)
    end

    it "returns false when the latest feature timestamp equals last_seen" do
      DiscourseUpdates.update_new_features(MultiJson.dump(sample_features))

      freeze_time do
        Discourse.redis.set("new_features_last_seen_user_#{admin.id}", feature_date.iso8601)
        expect(DiscourseUpdates.has_unseen_features?(admin.id)).to eq(false)
      end
    end

    it "keeps an authored entry read when its change became Permanent before What's New listed Beta" do
      freeze_time
      authored_at = 1.week.ago
      DiscourseUpdates.update_new_features(
        [
          {
            title: "Upload debugging",
            created_at: authored_at.iso8601,
            upcoming_change_setting_name: "enable_upload_debug_mode",
          },
        ].to_json,
      )
      UpcomingChangeEvent.create!(
        event_type: :status_changed,
        upcoming_change_name: "enable_upload_debug_mode",
        event_data: {
          previous_value: "experimental",
          new_value: "beta",
        },
        created_at: 5.days.ago,
      )
      UpcomingChangeEvent.create!(
        event_type: :status_changed,
        upcoming_change_name: "enable_upload_debug_mode",
        event_data: {
          previous_value: "beta",
          new_value: "permanent",
        },
        created_at: 3.days.ago,
      )
      stub_whats_new_upcoming_changes!([{ setting: :enable_upload_debug_mode }])
      UpcomingChanges.clear_caches!
      Discourse.redis.set("new_features_last_seen_user_#{admin.id}", authored_at.iso8601)
      DiscourseUpdates.refresh_latest_new_feature_created_at!

      expect(DiscourseUpdates.has_unseen_features?(admin.id)).to eq(false)
    end

    it "marks an older authored entry as unseen when its upcoming change reaches Beta" do
      freeze_time
      authored_feature = {
        title: "Upload debugging",
        created_at: 1.day.ago.iso8601,
        upcoming_change_setting_name: "enable_upload_debug_mode",
      }
      DiscourseUpdates.update_new_features(MultiJson.dump(sample_features + [authored_feature]))
      DiscourseUpdates.mark_new_features_as_seen(admin.id)
      expect(DiscourseUpdates.has_unseen_features?(admin.id)).to eq(false)

      beta_at = Time.current
      UpcomingChangeEvent.create!(
        event_type: :status_changed,
        upcoming_change_name: "enable_upload_debug_mode",
        event_data: {
          previous_value: "experimental",
          new_value: "beta",
          whats_new_at: beta_at.iso8601(6),
        },
        created_at: beta_at,
      )
      stub_whats_new_upcoming_changes!([{ setting: :enable_upload_debug_mode }])
      UpcomingChanges.clear_caches!
      DiscourseUpdates.refresh_latest_new_feature_created_at!

      expect(DiscourseUpdates.has_unseen_features?(admin.id)).to eq(true)
      entries =
        DiscourseUpdates.merge_new_features_with_upcoming_changes(
          DiscourseUpdates.new_features.map(&:symbolize_keys),
        )
      expect(entries.last).to eq(authored_feature)

      DiscourseUpdates.mark_new_features_as_seen(admin.id, entries:)

      expect(DiscourseUpdates.new_features_last_seen(admin.id).to_i).to eq(beta_at.to_i)
      expect(DiscourseUpdates.has_unseen_features?(admin.id)).to eq(false)
    end

    it "preserves an unread generated entry for a change that became Permanent under the old feed rules" do
      freeze_time
      beta_at = 1.day.ago
      permanent_at = 1.minute.ago
      UpcomingChangeEvent.create!(
        event_type: :status_changed,
        upcoming_change_name: "enable_upload_debug_mode",
        event_data: {
          new_value: "beta",
        },
        created_at: beta_at,
      )
      DiscourseUpdates.update_new_features(sample_features.to_json)
      DiscourseUpdates.mark_new_features_as_seen(admin.id)

      UpcomingChangeEvent.create!(
        event_type: :status_changed,
        upcoming_change_name: "enable_upload_debug_mode",
        event_data: {
          previous_value: "beta",
          new_value: "permanent",
        },
        created_at: permanent_at,
      )
      stub_whats_new_upcoming_changes!(permanent_upcoming_changes)
      UpcomingChanges.clear_caches!
      DiscourseUpdates.refresh_latest_new_feature_created_at!

      expect(DiscourseUpdates.latest_new_feature_created_at.to_i).to eq(permanent_at.to_i)
      expect(DiscourseUpdates.has_unseen_features?(admin.id)).to eq(true)

      DiscourseUpdates.mark_new_features_as_seen(admin.id)

      expect(DiscourseUpdates.has_unseen_features?(admin.id)).to eq(false)
    end

    it "queues a refresh, instead of deriving inline, when the timestamp is missing" do
      Discourse.redis.set("new_features", MultiJson.dump(sample_features))
      GitUtils.expects(:has_commit?).never

      expect(DiscourseUpdates.has_unseen_features?(admin.id)).to eq(false)
      expect(Jobs::RefreshLatestNewFeature.jobs.size).to eq(1)
    end

    it "only queues one refresh per throttle window" do
      3.times { DiscourseUpdates.has_unseen_features?(admin.id) }

      expect(Jobs::RefreshLatestNewFeature.jobs.size).to eq(1)
    end
  end

  describe ".merge_new_features_with_upcoming_changes" do
    def feature_for_uc_setting(features)
      features.find { |f| f[:upcoming_change_setting_name].to_s == "enable_upload_debug_mode" }
    end

    before do
      UpcomingChanges.stubs(:image_exists?).returns(true)
      UpcomingChanges.stubs(:image_data).returns(
        {
          url: "#{Discourse.base_url}/images/upcoming_changes/enable_upload_debug_mode.png",
          width: 244,
          height: 66,
          file_path: file_from_fixtures("logo.png", "images").path,
        },
      )
    end

    context "when there are no eligible upcoming changes" do
      before { stub_whats_new_upcoming_changes!([]) }

      it "keeps an unrelated feed item" do
        feature = { title: "Feed item", description: "From meta", created_at: 1.hour.ago.to_s }

        result = described_class.merge_new_features_with_upcoming_changes([feature])
        expect(result).to eq([feature])
      end
    end

    context "when the feed already includes a feature for an upcoming change" do
      before { stub_whats_new_upcoming_changes!(permanent_upcoming_changes) }

      let(:upcoming_change_setting_name) { "enable_upload_debug_mode" }
      let(:feed_feature) do
        {
          title: "Official feed title",
          description: "Marketing copy from the new features feed",
          link: "https://meta.discourse.org/t/feed-release-note",
          screenshot_url: "https://meta.discourse.org/feed-screenshot.png",
          created_at: 1.week.ago.to_s,
          updated_at: 1.week.ago.to_s,
          released_at: 1.week.ago.to_s,
          upcoming_change_setting_name: upcoming_change_setting_name,
        }
      end

      it "waits for the first eligible status to be recorded before showing an authored entry" do
        record_status_change("experimental")

        expect(described_class.merge_new_features_with_upcoming_changes([feed_feature])).to be_empty

        record_status_change("beta")
        UpcomingChanges.clear_caches!

        expect(described_class.merge_new_features_with_upcoming_changes([feed_feature])).to eq(
          [feed_feature],
        )
      end

      context "when the upcoming change is permanent" do
        it "keeps the feed row and does not inject a duplicate from the UC" do
          record_status_change("permanent")
          new_features = [feed_feature.deep_dup]
          result = described_class.merge_new_features_with_upcoming_changes(new_features)

          expect(result).to eq([feed_feature])
        end
      end

      def record_status_change(new_value, was_conditionally_displayed: nil)
        UpcomingChangeEvent.create!(
          event_type: :status_changed,
          upcoming_change_name: upcoming_change_setting_name,
          event_data: {
            "previous_value" => "stable",
            "new_value" => new_value,
            "was_conditionally_displayed" => was_conditionally_displayed,
            "whats_new_at" =>
              UpcomingChanges::WHATS_NEW_STATUSES.include?(new_value.to_sym) ? Time.current : nil,
          }.compact,
        )
      end

      context "when the upcoming change setting has been removed" do
        let(:upcoming_change_setting_name) { "enable_removed_feature" }

        it "keeps the feed item when the change was permanent and displayed on this site" do
          record_status_change("permanent", was_conditionally_displayed: true)

          result = described_class.merge_new_features_with_upcoming_changes([feed_feature.deep_dup])
          expect(result.map { |r| r[:upcoming_change_setting_name] }).to include(
            "enable_removed_feature",
          )
        end

        it "keeps the feed item when the permanent status predates display tracking" do
          record_status_change("permanent")

          result = described_class.merge_new_features_with_upcoming_changes([feed_feature.deep_dup])
          expect(result.map { |r| r[:upcoming_change_setting_name] }).to include(
            "enable_removed_feature",
          )
        end

        it "excludes the feed item when the change was hidden on this site" do
          record_status_change("permanent", was_conditionally_displayed: false)

          result = described_class.merge_new_features_with_upcoming_changes([feed_feature.deep_dup])
          expect(result.map { |r| r[:upcoming_change_setting_name] }).not_to include(
            "enable_removed_feature",
          )
        end

        it "keeps the feed item when no upcoming changes are currently permanent" do
          stub_whats_new_upcoming_changes!([])
          record_status_change("permanent", was_conditionally_displayed: true)

          result = described_class.merge_new_features_with_upcoming_changes([feed_feature.deep_dup])
          expect(result.map { |r| r[:upcoming_change_setting_name] }).to include(
            "enable_removed_feature",
          )
        end

        it "excludes the feed item when the change was not permanent on this site" do
          record_status_change("beta")

          result = described_class.merge_new_features_with_upcoming_changes([feed_feature.deep_dup])
          expect(result.map { |r| r[:upcoming_change_setting_name] }).not_to include(
            "enable_removed_feature",
          )
        end

        it "excludes the feed item when this site never recorded the change" do
          result = described_class.merge_new_features_with_upcoming_changes([feed_feature.deep_dup])
          expect(result.map { |r| r[:upcoming_change_setting_name] }).not_to include(
            "enable_removed_feature",
          )
        end
      end

      context "when the upcoming change is permanent but hidden on this site" do
        # Conditionally hidden changes are left out of the permanent list even
        # though the setting still exists.
        before { stub_whats_new_upcoming_changes!([]) }

        it "excludes the feed item even though this site recorded it as permanent" do
          record_status_change("permanent")

          result = described_class.merge_new_features_with_upcoming_changes([feed_feature.deep_dup])
          expect(result.map { |r| r[:upcoming_change_setting_name] }).not_to include(
            "enable_upload_debug_mode",
          )
        end
      end

      it "uses the status_changed event time when the UC became permanent" do
        freeze_time
        event_time = 3.days.ago
        UpcomingChangeEvent.create!(
          event_type: :status_changed,
          upcoming_change_name: "enable_upload_debug_mode",
          event_data: {
            "previous_value" => "stable",
            "new_value" => "permanent",
          },
          created_at: event_time,
        )

        result = described_class.merge_new_features_with_upcoming_changes([])
        feature = feature_for_uc_setting(result)

        expect(feature[:created_at]).to eq_time(event_time)
        expect(feature[:updated_at]).to eq_time(event_time)
        expect(feature[:released_at]).to eq_time(event_time)
      end

      it "keeps a generated entry dated from Beta after the change becomes Permanent" do
        freeze_time
        beta_at = 5.days.ago
        UpcomingChangeEvent.create!(
          event_type: :status_changed,
          upcoming_change_name: "enable_upload_debug_mode",
          event_data: {
            "previous_value" => "experimental",
            "new_value" => "beta",
            "whats_new_at" => beta_at.iso8601(6),
          },
          created_at: beta_at,
        )
        UpcomingChangeEvent.create!(
          event_type: :status_changed,
          upcoming_change_name: "enable_upload_debug_mode",
          event_data: {
            "previous_value" => "beta",
            "new_value" => "permanent",
            "whats_new_at" => beta_at.iso8601(6),
          },
          created_at: 1.day.ago,
        )

        result = described_class.merge_new_features_with_upcoming_changes([])

        expect(feature_for_uc_setting(result)[:created_at]).to eq_time(beta_at)
      end

      it "waits for the Permanent transition to be recorded before generating a notification entry" do
        UpcomingChanges.stubs(:permanent_upcoming_changes).returns(permanent_upcoming_changes)
        UpcomingChangeEvent.create!(
          event_type: :status_changed,
          upcoming_change_name: "enable_upload_debug_mode",
          event_data: {
            "previous_value" => "experimental",
            "new_value" => "beta",
            "whats_new_at" => 1.week.ago.iso8601(6),
          },
          created_at: 1.week.ago,
        )

        result = described_class.merge_new_features_with_upcoming_changes([], permanent_only: true)

        expect(result).to be_empty
      end

      it "dates a generated entry from the Permanent transition when an earlier Beta predates What's New listing it" do
        freeze_time
        UpcomingChangeEvent.create!(
          event_type: :status_changed,
          upcoming_change_name: "enable_upload_debug_mode",
          event_data: {
            "previous_value" => "experimental",
            "new_value" => "beta",
          },
          created_at: 5.days.ago,
        )
        mock_upcoming_change_metadata(enable_upload_debug_mode: { status: :permanent })
        UpcomingChanges::Action::TrackStatusChanges.call(
          all_admins: [],
          added_changes: [],
          removed_changes: [],
        )

        result = described_class.merge_new_features_with_upcoming_changes([])

        expect(feature_for_uc_setting(result)[:created_at]).to eq_time(Time.current)
      end

      it "waits for an eligible status before generating an entry" do
        freeze_time do
          UpcomingChangeEvent.create!(
            event_type: :status_changed,
            upcoming_change_name: "enable_upload_debug_mode",
            event_data: {
              "previous_value" => nil,
              "new_value" => "experimental",
            },
            created_at: 1.day.ago,
          )

          result = described_class.merge_new_features_with_upcoming_changes([])

          expect(result).to be_empty
        end
      end
    end
  end

  describe "#get_last_viewed_feature_date" do
    fab!(:user)

    it "returns an ActiveSupport::TimeWithZone object" do
      time = Time.zone.parse("2022-12-13T21:33:59Z")
      DiscourseUpdates.bump_last_viewed_feature_date(user.id, time)
      expect(DiscourseUpdates.get_last_viewed_feature_date(user.id)).to eq(time)
    end
  end

  describe "commits ahead" do
    before { DiscourseUpdates.last_installed_version = Discourse::VERSION::STRING }

    it "rewrites the git describe suffix into a ' +N' installed_describe" do
      Discourse.stubs(:full_version).returns("v#{Discourse::VERSION::STRING}-444-gabc1234")
      expect(version.installed_describe).to eq("v#{Discourse::VERSION::STRING} +444")
    end

    it "leaves installed_describe without a suffix when the build sits on a tag" do
      Discourse.stubs(:full_version).returns("v#{Discourse::VERSION::STRING}")
      expect(version.installed_describe).to eq("v#{Discourse::VERSION::STRING}")
    end

    it "exposes the latest pretty version and sha from the version check" do
      stub_data(Discourse::VERSION::STRING, 0, 12.hours.ago)
      DiscourseUpdates.latest_pretty_version = "#{Discourse::VERSION::STRING} +444"
      DiscourseUpdates.latest_sha = "abc1234def5678"

      expect(version.latest_pretty_version).to eq("#{Discourse::VERSION::STRING} +444")
      expect(version.latest_sha).to eq("abc1234def5678")
    end
  end
end

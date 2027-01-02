# frozen_string_literal: true

RSpec.describe MemberOnboarding::UpdateChecklist do
  describe described_class::Contract, type: :model do
    subject(:contract) { described_class.new(revision: "abc", items:) }

    let(:item) do
      {
        title: "Introduce yourself",
        description: "Say hello to the community.",
        link_type: "topic",
        url: "/t/welcome/123",
        button_text: "Say hello",
      }
    end
    let(:items) { [item] }

    it { is_expected.to validate_presence_of(:revision) }

    it "accepts an empty checklist and well-formed items" do
      expect(described_class.new(revision: "abc", items: [])).to be_valid
      expect(contract).to be_valid
    end

    it "rejects a missing items list" do
      expect(described_class.new(revision: "abc", items: nil)).to be_invalid
    end

    it "requires nonblank titles and button text within their limits" do
      [
        item.merge(title: " "),
        item.merge(title: "a" * 121),
        item.merge(button_text: " "),
        item.merge(button_text: "a" * 81),
        item.merge(description: "a" * 1001),
      ].each do |invalid_item|
        expect(described_class.new(revision: "abc", items: [invalid_item])).to be_invalid
      end
    end

    it "rejects duplicate ids and oversized checklists" do
      expect(
        described_class.new(revision: "abc", items: [item.merge(id: 1), item.merge(id: 1)]),
      ).to be_invalid
      expect(
        described_class.new(
          revision: "abc",
          items: Array.new(MemberOnboarding::Item::MAX_ITEMS + 1) { item },
        ),
      ).to be_invalid
    end

    it "rejects unsupported destinations and unsafe URLs" do
      [
        item.merge(link_type: "unknown"),
        item.merge(url: "/u/admin"),
        item.merge(link_type: "custom", url: "javascript:alert(1)"),
        item.merge(link_type: "custom", url: "//example.com"),
        item.merge(link_type: "custom", url: "/\\example.com"),
      ].each do |invalid_item|
        expect(described_class.new(revision: "abc", items: [invalid_item])).to be_invalid
      end
    end

    it "accepts each supported link destination" do
      {
        "custom" => "https://example.com/welcome",
        "category" => "/c/general/1",
        "topic" => "/t/welcome/123",
        "profile" => "",
        "notifications" => "",
        "account" => "",
      }.each do |link_type, url|
        expect(
          described_class.new(revision: "abc", items: [item.merge(link_type:, url:)]),
        ).to be_valid
      end
    end
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:acting_user, :admin)

    let(:custom_item) do
      {
        title: "Introduce yourself",
        description: "Say hello to the community.",
        link_type: "topic",
        url: "/t/welcome/123",
        button_text: "Say hello",
      }
    end
    let(:items) { [custom_item] }
    let(:revision) { MemberOnboarding::Checklist.load.revision }
    let(:params) { { items:, revision: } }
    let(:dependencies) { { guardian: acting_user.guardian } }
    let(:seeds) { MemberOnboarding::Item.where.not(seed_key: nil).index_by(&:seed_key) }

    def item_json(item)
      MemberOnboarding::ItemSerializer.new(item, root: false).as_json
    end

    before { SiteSetting.enable_member_onboarding = true }

    context "when the feature is disabled" do
      before { SiteSetting.enable_member_onboarding = false }

      it { is_expected.to fail_a_policy(:member_onboarding_enabled) }

      it "does not change the checklist" do
        expect { result }.not_to change { MemberOnboarding::Checklist.load.revision }
      end
    end

    context "when the actor is not an administrator" do
      fab!(:acting_user, :moderator)

      it { is_expected.to fail_a_policy(:can_configure_checklist) }

      it "does not change the checklist" do
        expect { result }.not_to change { MemberOnboarding::Checklist.load.revision }
      end
    end

    context "when the contract is invalid" do
      let(:items) { nil }

      it { is_expected.to fail_a_contract }
    end

    context "when the revision is stale" do
      let(:revision) { "stale" }

      it { is_expected.to fail_a_policy(:revision_matches) }

      it "keeps the saved checklist" do
        expect { result }.not_to change { MemberOnboarding::Checklist.load.revision }
      end
    end

    context "when the revision is missing" do
      let(:params) { { items: } }

      it { is_expected.to fail_a_contract }
    end

    context "when an item id is not part of the checklist" do
      let(:items) { [custom_item.merge(id: 0)] }

      it { is_expected.to fail_a_policy(:items_exist) }
    end

    context "when the configuration is valid" do
      let(:items) { [custom_item.merge(title: " Welcome ", link_type: "profile", url: "")] }

      it "saves normalized items in the given order" do
        expect(result).to run_successfully
        expect(result.checklist.items.map { |item| item_json(item) }).to eq(
          [
            {
              id: MemberOnboarding::Item.find_by!(title: "Welcome").id,
              title: "Welcome",
              description: "Say hello to the community.",
              link_type: "profile",
              url: "/my/preferences/profile",
              button_text: "Say hello",
            },
          ],
        )
      end

      it "returns the removed seeds to the suggestions" do
        expect(result.checklist.suggestions.map(&:seed_key)).to eq(
          %w[profile_picture profile guidelines notifications],
        )
      end

      it "returns a new revision" do
        expect { result }.to change { MemberOnboarding::Checklist.load.revision }
        expect(result.checklist.revision).to eq(MemberOnboarding::Checklist.load.revision)
      end
    end

    context "when reordering and removing existing items" do
      let(:items) do
        [
          item_json(seeds["guidelines"]).stringify_keys,
          custom_item,
          item_json(seeds["profile"]).stringify_keys,
        ]
      end

      it "orders the checklist and deletes removed custom items on the next save" do
        expect(result).to run_successfully
        custom = MemberOnboarding::Item.find_by!(title: "Introduce yourself")
        expect(result.checklist.items).to eq([seeds["guidelines"], custom, seeds["profile"]])

        described_class.call(
          params: {
            items: [],
            revision: result.checklist.revision,
          },
          **dependencies,
        )

        expect(MemberOnboarding::Item.exists?(custom.id)).to eq(false)
        expect(MemberOnboarding::Item.exists?(seeds["guidelines"].id)).to eq(true)
      end
    end

    context "when editing a seeded item" do
      let(:seed) { seeds["profile_picture"] }
      let(:items) { [item_json(seed).stringify_keys.merge("title" => "Choose your avatar")] }

      it "stores only the overridden fields and stops listing the seed as unmodified" do
        expect(result).to run_successfully
        expect(seed.reload).to have_attributes(
          title: "Choose your avatar",
          description: nil,
          button_text: nil,
          link_type: nil,
          url: nil,
        )
        expect(result.checklist.unmodified_seed_ids).not_to include(seed.id)
      end

      it "keeps the edits when the seed is removed and restored" do
        result
        removed =
          described_class.call(
            params: {
              items: [],
              revision: MemberOnboarding::Checklist.load.revision,
            },
            **dependencies,
          )
        expect(removed.checklist.suggestions.map(&:id)).to include(seed.id)
        expect(seed.reload).to have_attributes(position: nil, title: "Choose your avatar")

        restored =
          described_class.call(
            params: {
              items: [item_json(seed).stringify_keys],
              revision: removed.checklist.revision,
            },
            **dependencies,
          )

        expect(restored.checklist.items.first.resolved("title")).to eq("Choose your avatar")
      end
    end

    context "when a seeded item is saved with its default values" do
      let(:seed) { seeds["profile"] }
      let(:items) { [item_json(seed).stringify_keys] }

      it "keeps the seed unmodified" do
        expect(result).to run_successfully
        expect(result.checklist.unmodified_seed_ids).to include(seed.id)
      end
    end
  end
end
